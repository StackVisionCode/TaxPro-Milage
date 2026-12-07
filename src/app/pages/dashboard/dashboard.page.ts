/**
 * TaxOffix - Página de Dashboard
 * =====================================
 * Inicio "portal + millas" (lo mismo que `PantallaInicio` en la app de iPhone):
 * - Oficina, notificaciones y saludo
 * - Carrusel de tarjetas de vidrio: "Tus solicitudes" y "Millas"
 * - Acciones rápidas
 * - "Siguiente paso", tarjetas de millas del mes y próxima cita, "Tu oficina"
 * - Millas: tracking activo, gráfico de 7 días, recorridos recientes y resumen anual
 */

import {
  Component,
  OnInit,
  OnDestroy,
  inject,
  ViewChild,
  ElementRef,
  ChangeDetectionStrategy,
  signal,
} from '@angular/core';
import { CommonModule, CurrencyPipe, DecimalPipe } from '@angular/common';
import { Router, RouterLink } from '@angular/router';
import {
  ActionSheetController,
  IonContent,
  IonRefresher,
  IonRefresherContent,
  IonIcon,
  IonSkeletonText,
  ToastController,
} from '@ionic/angular';
import { addIcons } from 'ionicons';
import {
  carOutline,
  timeOutline,
  cashOutline,
  trendingUpOutline,
  navigateOutline,
  chevronForwardOutline,
  calendarOutline,
  speedometerOutline,
  searchOutline,
  notificationsOutline,
  arrowUpOutline,
  add,
  ellipseOutline,
  optionsOutline,
  ellipsisVertical,
  alertCircleOutline,
  callOutline,
  chatbubbleOutline,
  checkmarkOutline,
  clipboardOutline,
  cloudUploadOutline,
  documentTextOutline,
  navigate,
  pause,
  play,
  refreshOutline,
  videocamOutline,
} from 'ionicons/icons';
import { Chart, registerables } from 'chart.js';
import { Subscription } from 'rxjs';

import { CustomerAuthService } from '../../services/customer-auth.service';
import { TripService } from '../../services/trip.service';
import { GpsTrackingService } from '../../services/gps-tracking.service';
import {
  UserStatistics,
  Trip,
  DailyMileage,
  TripProfileData,
  IIRSConfiguration,
  TrackingState,
} from '../../models/interfaces';
import { ICustomerProfile } from '../../models/customer-login.interface';
import { CustomerTokenService } from '../../services/customer-token.service';
import { TrackingApiService } from '../../services/tracking-api.service';
import { Preferences } from '@capacitor/preferences';
import { AvatarService } from '../../services/avatar.service';
import { CommunicationApiService } from '../../communication/communication-api.service';
import { MobileSessionService } from '../../communication/mobile-session.service';
import { PortalSummaryService } from '../../portal/summary/portal-summary.service';
import { NextStep } from '../../portal/summary/portal-summary.logic';
import { InfinityLoaderComponent } from '../../shared/infinity-loader.component';
import { AppAccessBannerComponent } from '../../components/app-access-banner/app-access-banner.component';

/** A quién se le escribe o se le llama desde "Tu oficina". */
interface OfficePerson {
  id: string;
  name: string;
  /** Es el preparador asignado (si no, alguien del equipo o de la oficina). */
  primary: boolean;
  /** URL local de su foto; null = iniciales. */
  photo: string | null;
}

/** Una pareja etiqueta/valor del pie de una tarjeta de vidrio. */
interface CardPair {
  label: string;
  value: string;
}

// Registrar componentes de Chart.js
Chart.register(...registerables);

@Component({
  selector: 'app-dashboard',
  standalone: true,
  imports: [
    CommonModule,
    RouterLink,
    InfinityLoaderComponent,
    AppAccessBannerComponent,
    CurrencyPipe,
    DecimalPipe,
    IonContent,
    IonRefresher,
    IonRefresherContent,
    IonIcon,
    IonSkeletonText,
  ],
  templateUrl: './dashboard.page.html',
  changeDetection: ChangeDetectionStrategy.Eager,
  styleUrl: './dashboard.page.scss',
})
export class DashboardPage implements OnInit, OnDestroy {
  @ViewChild('chartCanvas') chartCanvas!: ElementRef<HTMLCanvasElement>;

  private authService = inject(CustomerAuthService);
  private customerTokenService: CustomerTokenService =
    inject(CustomerTokenService);
  private vehicleService: TrackingApiService = inject(TrackingApiService);
  private tripService = inject(TripService);
  private trackingService = inject(GpsTrackingService);
  private router = inject(Router);
  private communication = inject(CommunicationApiService);
  private calls = inject(MobileSessionService);
  private avatars = inject(AvatarService);
  private actionSheets = inject(ActionSheetController);
  private toasts = inject(ToastController);
  /** Contadores del portal (solicitudes, mensajes, notificaciones, calendario, disponibilidad). */
  readonly portal = inject(PortalSummaryService);

  private subscriptions: Subscription[] = [];
  private chart: Chart | null = null;
  monthlyDeduction: number | null = null;
  user: ICustomerProfile | null = null;
  statistics: UserStatistics | null = null;
  recentTrips: Trip[] = [];
  dailyMileage: DailyMileage[] = [];
  isLoading = true;
  isTrackingActive = false;
  /** Recorrido en curso (tiempo, velocidad y distancia reales del tracking). */
  tracking: TrackingState | null = null;
  /** La última carga de millas falló: se avisa y se ofrece reintentar. */
  loadError = false;
  retrying = false;
  readonly currentYear = new Date().getFullYear();

  /** El preparador asignado (o, si no hay, la primera persona de la oficina); null = no se muestra. */
  readonly office = signal<OfficePerson | null>(null);
  private officeLoad: Promise<void> | null = null;
  /** Se está abriendo el chat con la oficina. */
  readonly openingChat = signal(false);

  constructor() {
    addIcons({
      carOutline,
      timeOutline,
      cashOutline,
      trendingUpOutline,
      navigateOutline,
      chevronForwardOutline,
      calendarOutline,
      speedometerOutline,
      searchOutline,
      notificationsOutline,
      arrowUpOutline,
      add,
      ellipseOutline,
      optionsOutline,
      ellipsisVertical,
      alertCircleOutline,
      callOutline,
      chatbubbleOutline,
      checkmarkOutline,
      clipboardOutline,
      cloudUploadOutline,
      documentTextOutline,
      navigate,
      pause,
      play,
      refreshOutline,
      videocamOutline,
    });
  }

  ngOnInit(): void {
    const decodedToken = this.customerTokenService.decodeToken();

    if (!decodedToken) {
      throw new Error('No se pudo decodificar el token JWT');
    }

    const customerId = decodedToken.nameid;
    const companyId = decodedToken.companyId;

    if (!customerId || !companyId) {
      throw new Error('CustomerId o CompanyId no encontrado en el token');
    }

    const data = { customerId, companyId };

    this.loadIRSConfiguration(data);
    this.setupSubscriptions();
    this.loadUserProfile();
    this.loadData();
    this.loadPortal();
  }

  private loadIRSConfiguration(payload: TripProfileData) {
    this.tripService.getIRSConfiguration(payload).subscribe({
      next: (response: IIRSConfiguration) => {
        Preferences.set({
          key: 'irsConfiguration',
          value: JSON.stringify(response),
        });
        console.log('IRS Configuration:', response);
      },
      error: (error) => {
        console.error('Error al obtener la configuración IRS:', error);
      },
    });
  }

  /**
   * Carga el perfil del usuario si no está disponible
   */
  private loadUserProfile(): void {
    // Si no hay usuario cargado, intentar cargarlo
    if (!this.authService.getCurrentCustomer()) {
      this.authService.loadCustomerProfile().subscribe({
        next: (customer) => {
          console.log('Perfil cargado en dashboard:', customer?.firstName);
        },
        error: (err) => {
          console.error('Error cargando perfil en dashboard:', err);
        },
      });
    }
  }

  // ngAfterViewInit(): void {
  //   // Esperar un momento para que el canvas esté listo
  //   setTimeout(() => {
  //     this.createChart();
  //   }, 500);
  // }

  ngOnDestroy(): void {
    this.subscriptions.forEach((sub) => sub.unsubscribe());
    if (this.chart) {
      this.chart.destroy();
    }
  }

  private setupSubscriptions(): void {
    // Suscribirse al usuario actual
    this.subscriptions.push(
      this.authService.currentCustomer$.subscribe(
        (customer: ICustomerProfile | null) => {
          this.user = customer;
        }
      )
    );

    // Suscribirse al estado del tracking
    this.subscriptions.push(
      this.trackingService.trackingState$.subscribe((state) => {
        this.isTrackingActive = state.isTracking;
        this.tracking = state;
      })
    );

    // Suscribirse a las estadísticas
    this.subscriptions.push(
      this.tripService.statistics$.subscribe((stats) => {
        this.statistics = stats;
      })
    );
  }

  async loadData(): Promise<void> {
    this.isLoading = true;

    try {
      const decodedToken = this.customerTokenService.decodeToken();

      if (!decodedToken) {
        throw new Error('No se pudo decodificar el token JWT');
      }

      const customerId = decodedToken.nameid;
      const companyId = decodedToken.companyId;

      if (!customerId || !companyId) {
        throw new Error('CustomerId o CompanyId no encontrado en el token');
      }

      const data = { customerId, companyId };

      this.vehicleService.getProfileVehicle(data).subscribe({
        next: (vehicle) => {
          if (vehicle && vehicle.id) {
          }
          const tripProfileData: TripProfileData = {
            customerId: data.customerId,
            companyId: data.companyId,
          };

          this.getStaticSevenDaysMileage(tripProfileData);

          console.log(
            'Cargando estadísticas de millas para los últimos 7 días con:',
            tripProfileData
          );
          console.log('Vehículo perfil cargado:', vehicle);
        },
        error: (error) => {
          console.error('Error cargando vehículo perfil:', error);
        },
      });

      await this.tripService
        .getTrips({
          page: 1,
          limit: 10,
          sortBy: 'date',
          sortOrder: 'desc',
        })
        .toPromise();

      // Cargar estadísticas
      await this.tripService.getStatistics().toPromise();

      // Obtener recorridos recientes del cache (ya poblado)
      this.recentTrips = this.tripService.getRecentTrips();
      this.monthlyDeduction = await this.getMonthlyDeduction();

      // Actualizar gráfico si existe
      if (this.chart) {
        this.updateChart();
      }
      this.loadError = false;
    } catch (error) {
      console.error('Error cargando datos:', error);
      this.loadError = true;
    } finally {
      this.isLoading = false;
    }
  }

  getStaticSevenDaysMileage(tripProfileData: TripProfileData) {
    this.tripService.getMileSevenDays(tripProfileData).subscribe({
      next: (dailyData: DailyMileage[]) => {
        this.dailyMileage = dailyData;
        console.log(
          'Datos de millas diarias para los últimos 7 días:',
          this.dailyMileage
        );
        this.updateChart();
      },
      error: (error) => {
        console.error('Error cargando estadísticas:', error);
      },
    });
  }

  async handleRefresh(event: any): Promise<void> {
    await Promise.all([this.loadData(), this.portal.refresh(), this.loadOffice()]);
    event.target.complete();
  }

  async retry(): Promise<void> {
    if (this.retrying) return;
    this.retrying = true;
    try {
      await Promise.all([this.loadData(), this.portal.refresh()]);
    } finally {
      this.retrying = false;
    }
  }

  // ===========================================
  // PORTAL (solicitudes, mensajes, calendario, oficina)
  // ===========================================

  /** Contadores del portal y "Tu oficina". Nada de esto lanza ni bloquea las millas. */
  private loadPortal(): void {
    void this.portal.refresh();
    void this.loadOffice();
  }

  /** El preparador asignado de "Mi oficina"; si no hay, la primera persona disponible. */
  private loadOffice(): Promise<void> {
    this.officeLoad ??= this.fetchOffice().finally(() => (this.officeLoad = null));
    return this.officeLoad;
  }

  private async fetchOffice(): Promise<void> {
    try {
      const contacts = await this.communication.myOffice();
      const person =
        contacts.find((c) => c.relation === 'preparer' || c.isPrimaryPreparer) ?? contacts[0];
      if (!person) {
        this.office.set(null);
        return;
      }
      const primary = person.relation === 'preparer' || person.isPrimaryPreparer;
      const name = person.displayName.trim();
      const known = this.office();
      this.office.set({
        id: person.userId,
        name,
        primary,
        photo: known?.id === person.userId ? known.photo : null,
      });
      const photo = await this.avatars.load(person.avatarFileId);
      if (this.office()?.id === person.userId) {
        this.office.update((o) => (o ? { ...o, photo } : o));
      }
    } catch {
      // Sin chat o sin conexión: se conserva lo último conocido (o no se muestra el bloque).
    }
  }

  /** Solicitudes está disponible para esta cuenta: manda la tarjeta "Tus solicitudes" y "Siguiente paso". */
  get hasRequests(): boolean {
    return this.portal.isAvailable('requests');
  }

  get hasMessages(): boolean {
    return this.portal.isAvailable('messages');
  }

  get hasCalendar(): boolean {
    return this.portal.isAvailable('calendar');
  }

  /** Todavía no llegó la primera respuesta de solicitudes. */
  get requestsLoading(): boolean {
    return this.portal.requestsState() === 'loading';
  }

  get officeName(): string {
    return (this.user?.tenant?.name ?? '').trim();
  }

  get initials(): string {
    const letters =
      (this.user?.firstName ?? '').trim().charAt(0) + (this.user?.lastName ?? '').trim().charAt(0);
    return letters || 'U';
  }

  /** "Buenos días, Ana" (sin nombre, solo el saludo). */
  get greeting(): string {
    const name = (this.user?.firstName ?? '').trim();
    return name ? `${this.getGreeting()}, ${name}` : this.getGreeting();
  }

  /** "Viernes 20 nov" */
  get dateLine(): string {
    const text = new Date()
      .toLocaleDateString('es-ES', { weekday: 'long', day: 'numeric', month: 'short' })
      .replace(/[.,]/g, '')
      .replace(/\s+de\s+/g, ' ');
    return text.charAt(0).toUpperCase() + text.slice(1);
  }

  /** Mes corto en minúsculas, para "Millas en nov". */
  get monthShort(): string {
    return new Date().toLocaleDateString('es-ES', { month: 'short' }).replace(/\./g, '');
  }

  /** "Por enviar · 2 documentos"; si solo quedan formularios, "Por completar · 1 formulario". */
  get pendingPair(): CardPair {
    const { pendingDocuments, pendingForms } = this.portal.counts();
    if (pendingDocuments === 0 && pendingForms > 0) {
      return {
        label: 'Por completar',
        value: `${pendingForms} ${pendingForms === 1 ? 'formulario' : 'formularios'}`,
      };
    }
    return {
      label: 'Por enviar',
      value: `${pendingDocuments} ${pendingDocuments === 1 ? 'documento' : 'documentos'}`,
    };
  }

  /** "Mensajes · 3 nuevos"; sin chat en la cuenta, lo que la oficina está revisando. */
  get messagesPair(): CardPair {
    if (!this.hasMessages) {
      return { label: 'En revisión', value: String(this.portal.progress().inReview) };
    }
    const unread = this.portal.unreadMessages();
    return {
      label: 'Mensajes',
      value: unread === 0 ? 'Sin nuevos' : `${unread} ${unread === 1 ? 'nuevo' : 'nuevos'}`,
    };
  }

  /** Insignia de "Siguiente paso": vencimiento, "No aceptado" o "Al día". */
  get stepBadge(): { text: string; tone: 'rose' | 'butter' | 'mint' } | null {
    const step = this.portal.nextStep();
    if (!step) {
      return this.portal.requestsState() === 'ready' ? { text: 'Al día', tone: 'mint' } : null;
    }
    const due = this.portal.nextStepDue();
    if (due) {
      if (due.overdue) return { text: due.label, tone: 'rose' };
      return { text: due.days <= 1 ? due.label : `Vence ${due.date}`, tone: 'butter' };
    }
    return step.kind === 'rejected' ? { text: 'No aceptado', tone: 'rose' } : null;
  }

  /** El paso abre el elemento exacto: el formulario, o la solicitud de documento. */
  stepLink(step: NextStep): string[] {
    return step.kind === 'form'
      ? ['/portal/requests', 'forms', step.id]
      : ['/portal/requests', step.id];
  }

  stepIcon(step: NextStep): string {
    if (step.kind === 'upload') return 'cloud-upload-outline';
    return step.kind === 'form' ? 'document-text-outline' : 'alert-circle-outline';
  }

  /** Acción corta a la derecha de la fila del paso. */
  stepShortAction(step: NextStep): string {
    if (step.kind === 'form') return 'Abrir';
    return step.kind === 'upload' && this.portal.can('upload') ? 'Subir' : 'Ver';
  }

  /** Texto del botón principal: sin permiso de subida no se ofrece subir (Solicitudes explica por qué). */
  stepButton(step: NextStep): string {
    if (step.kind === 'upload' && !this.portal.can('upload')) return 'Ver solicitud';
    return step.actionTitle;
  }

  /** Icono de la tarjeta de la próxima cita: videollamada, vencimiento o cita presencial. */
  get eventIcon(): string {
    const next = this.portal.nextEvent();
    if (!next) return 'calendar-outline';
    if (next.kind === 'due') return 'time-outline';
    return next.virtual ? 'videocam-outline' : 'calendar-outline';
  }

  get canCallOffice(): boolean {
    return (
      this.portal.isAvailable('calls') &&
      (this.portal.can('callAudio') || this.portal.can('callVideo'))
    );
  }

  go(path: string, queryParams?: Record<string, string>): void {
    void this.router.navigate([path], queryParams ? { queryParams } : undefined);
  }

  /** El "+" del inicio: lo que la cuenta puede empezar desde aquí. */
  async openQuickActions(): Promise<void> {
    const buttons: { text: string; role?: string; handler?: () => void }[] = [
      { text: 'Iniciar recorrido', handler: () => this.go('/tabs/tracking') },
    ];
    if (this.portal.isAvailable('documents')) {
      buttons.push({ text: 'Enviar documentos', handler: () => this.go('/portal/documents') });
    }
    if (this.hasCalendar) {
      buttons.push({ text: 'Reservar una cita', handler: () => this.go('/portal/calendar') });
    }
    if (this.hasMessages) {
      buttons.push({ text: 'Escribir a mi oficina', handler: () => void this.messageOffice() });
    }
    buttons.push({ text: 'Cancelar', role: 'cancel' });
    const sheet = await this.actionSheets.create({ header: 'Acciones rápidas', buttons });
    await sheet.present();
  }

  /**
   * Abre el chat con el preparador: la conversación directa que ya existe o una nueva si la
   * cuenta puede iniciarla. Si no se puede, deja la lista de conversaciones.
   */
  async messageOffice(): Promise<void> {
    const person = this.office();
    if (!person || this.openingChat()) {
      this.go('/communication');
      return;
    }
    this.openingChat.set(true);
    let conversationId: string | null = null;
    try {
      const page = await this.communication.conversations();
      conversationId =
        (page?.items ?? []).find(
          (c) => c.kind === 'Direct' && c.participants?.some((p) => p.userId === person.id)
        )?.id ?? null;
      if (!conversationId && this.portal.can('startChat')) {
        conversationId = (await this.communication.startDirect(person.id)).conversationId;
      }
    } catch {
      conversationId = null;
    } finally {
      this.openingChat.set(false);
    }
    this.go('/communication', conversationId ? { conversationId } : undefined);
  }

  /** Misma entrada que "Llamar a mi oficina": elige audio o video y marca. */
  async callOffice(): Promise<void> {
    const person = this.office();
    if (!person) return;
    const name = person.name || 'Tu oficina';
    const buttons: { text: string; icon?: string; role?: string; handler?: () => void }[] = [];
    if (this.portal.can('callAudio')) {
      buttons.push({
        text: 'Llamada de audio',
        icon: 'call-outline',
        handler: () => void this.dial(person.id, name, 'Audio'),
      });
    }
    if (this.portal.can('callVideo')) {
      buttons.push({
        text: 'Videollamada',
        icon: 'videocam-outline',
        handler: () => void this.dial(person.id, name, 'Video'),
      });
    }
    if (buttons.length === 0) return;
    buttons.push({ text: 'Cancelar', role: 'cancel' });
    const sheet = await this.actionSheets.create({ header: `Llamar a ${name}`, buttons });
    await sheet.present();
  }

  private async dial(userId: string, name: string, kind: 'Audio' | 'Video'): Promise<void> {
    try {
      await this.calls.dial(userId, name, kind);
    } catch (error) {
      const message =
        error instanceof Error && error.message ? error.message : 'No se pudo iniciar la llamada.';
      const toast = await this.toasts.create({ message, duration: 3000, position: 'top' });
      await toast.present();
    }
  }

  /**
   * Crea el gráfico de millas diarias
   */
  private createChart(): void {
    if (!this.chartCanvas?.nativeElement) return;

    const ctx = this.chartCanvas.nativeElement.getContext('2d');
    if (!ctx) return;

    const labels = this.dailyMileage.map((d) => this.formatDayLabel(d.day));
    const data = this.dailyMileage.map((d) => d.miles);

    this.chart = new Chart(ctx, {
      type: 'bar',
      data: {
        labels,
        datasets: [
          {
            label: 'Millas',
            data,
            backgroundColor: '#1466ff',
            hoverBackgroundColor: '#125ae0',
            borderWidth: 0,
            borderRadius: 8,
            borderSkipped: false,
            barThickness: 20,
          },
        ],
      },
      options: {
        responsive: true,
        maintainAspectRatio: false,
        plugins: {
          legend: {
            display: false,
          },
          tooltip: {
            backgroundColor: '#111318',
            titleColor: '#fff',
            bodyColor: '#fff',
            cornerRadius: 12,
            padding: 10,
            displayColors: false,
            callbacks: {
              label: (context) => {
                const y = context?.parsed?.y;
                if (typeof y === 'number') {
                  return `${y.toFixed(1)} millas`;
                }
                return '';
              },
            },
          },
        },
        scales: {
          x: {
            grid: {
              display: false,
            },
            border: {
              display: false,
            },
            ticks: {
              color: '#6b7280',
              font: {
                size: 11,
              },
            },
          },
          y: {
            beginAtZero: true,
            grid: {
              color: '#eceef2',
            },
            border: {
              display: false,
            },
            ticks: {
              color: '#6b7280',
              maxTicksLimit: 5,
              font: {
                size: 11,
              },
            },
          },
        },
      },
    });
  }

  private updateChart(): void {
    if (!this.chart) {
      this.createChart();
      return;
    }

    const labels = this.dailyMileage.map((d) => this.formatDayLabel(d.day));
    const data = this.dailyMileage.map((d) => d.miles);

    this.chart.data.labels = labels;
    this.chart.data.datasets[0].data = data;
    this.chart.update();
  }

  // ===========================================
  // UTILIDADES DE FORMATO
  // ===========================================

  getGreeting(): string {
    const hour = new Date().getHours();
    if (hour < 12) return 'Buenos días';
    if (hour < 18) return 'Buenas tardes';
    return 'Buenas noches';
  }

  async ionViewWillEnter() {
    // Al volver a la pestaña se refrescan las cifras del portal y el estimado del mes
    void this.portal.refresh();
    if (!this.office()) void this.loadOffice();
    this.monthlyDeduction = await this.getMonthlyDeduction();
  }

  async getMonthlyDeduction(): Promise<number|null> {
    try { return await this.tripService.monthlyEstimate(); } catch { return null; }
  }

  formatDate(dateStr: string): string {
    const date = new Date(dateStr);
    return date.toLocaleDateString('es-ES', {
      weekday: 'short',
      day: 'numeric',
      month: 'short',
    });
  }

  // formatDayLabel(dateStr: string): string {
  //   const date = new Date(dateStr);
  //   return date.toLocaleDateString('es-ES', { weekday: 'short' });
  // }

  formatDayLabel(dateStr: string): string {
    // Parse date manually to avoid UTC conversion
    const [year, month, day] = dateStr.split('-').map(Number);
    // Create Date in local timezone (month is 0-indexed)
    const date = new Date(year, month - 1, day);
    return date.toLocaleDateString('en-US', { weekday: 'short' });
  }

  formatDuration(seconds: number): string {
    const hours = Math.floor(seconds / 3600);
    const minutes = Math.floor((seconds % 3600) / 60);

    if (hours > 0) {
      return `${hours}h ${minutes}m`;
    }
    return `${minutes} min`;
  }

  getPurposeLabel(purpose: string): string {
    const labels: Record<string, string> = {
      business: 'Negocio',
      medical: 'Médico',
      moving: 'Mudanza',
      personal: 'Personal',
    };
    return labels[purpose] || purpose;
  }

  getPurposeColor(purpose: string): string {
    const colors: Record<string, string> = {
      business: 'primary',
      medical: 'danger',
      charity: 'success',
      moving: 'warning',
      personal: 'medium',
    };
    return colors[purpose] || 'medium';
  }
}
