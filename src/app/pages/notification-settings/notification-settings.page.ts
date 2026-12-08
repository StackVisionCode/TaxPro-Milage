import { ChangeDetectionStrategy, Component, OnInit, computed, inject, signal } from '@angular/core';
import { RouterLink } from '@angular/router';
import { AlertController, IonContent, IonIcon, IonToggle, ToastController } from '@ionic/angular';
import { addIcons } from 'ionicons';
import { alertCircleOutline, arrowBackOutline, chatbubbleOutline, notificationsOutline } from 'ionicons/icons';
import { InfinityLoaderComponent } from '../../shared/infinity-loader.component';
import {
  ClientPreferenceCategory,
  ClientPreferenceChannel,
  NotificationPreference,
  NotificationPreferencesService,
} from '../../services/notification-preferences.service';
import { AppLang, NoticeTextKey, noticeText } from './notification-settings.texts';

/** Bloques que ve el cliente; cada uno muestra los canales que la API devuelva. */
const GROUPS: readonly { category: ClientPreferenceCategory; titleKey: NoticeTextKey; hintKey: NoticeTextKey }[] = [
  { category: 'OfficeUpdates', titleKey: 'officeTitle', hintKey: 'officeHint' },
  { category: 'Promotions', titleKey: 'promotionsTitle', hintKey: 'promotionsHint' },
];
const CHANNELS: readonly ClientPreferenceChannel[] = ['Push', 'InApp'];

/**
 * Ajustes → Notificaciones: Push e In-App de «avisos de tu oficina» y «promociones», con la misma API
 * que el portal. Encender el Push de promociones pide consentimiento y el permiso de Android 13.
 */
@Component({
  selector: 'app-notification-settings',
  standalone: true,
  imports: [RouterLink, IonContent, IonIcon, IonToggle, InfinityLoaderComponent],
  templateUrl: './notification-settings.page.html',
  styleUrl: './notification-settings.page.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class NotificationSettingsPage implements OnInit {
  private api = inject(NotificationPreferencesService);
  private alerts = inject(AlertController);
  private toasts = inject(ToastController);

  readonly lang = signal<AppLang>('es');
  readonly rows = signal<NotificationPreference[]>([]);
  readonly state = signal<'loading' | 'ready' | 'error'>('loading');
  readonly blocked = signal(false);

  readonly groups = computed(() =>
    GROUPS.map((group) => ({
      ...group,
      cells: CHANNELS.map((channel) =>
        this.rows().find((r) => r.category === group.category && r.channel === channel && r.available !== false)
      ).filter((cell): cell is NotificationPreference => !!cell),
    })).filter((group) => group.cells.length > 0)
  );

  constructor() {
    addIcons({ alertCircleOutline, arrowBackOutline, chatbubbleOutline, notificationsOutline });
  }

  async ngOnInit(): Promise<void> {
    this.lang.set(await this.api.language());
    await this.load();
  }

  async load(): Promise<void> {
    this.state.set('loading');
    try {
      this.rows.set(await this.api.list());
      this.state.set('ready');
    } catch {
      this.state.set('error');
    }
  }

  t(key: NoticeTextKey): string {
    return noticeText(key, this.lang());
  }

  channelLabel(channel: string): string {
    return this.t(channel === 'Push' ? 'push' : 'inApp');
  }

  /** El toggle de Ionic cambia solo; si no se guarda, `event` permite devolverlo a su estado. */
  async toggle(cell: NotificationPreference, event?: Event): Promise<void> {
    if (cell.locked) return;
    const enabled = !cell.enabled;
    if (enabled && cell.category === 'Promotions' && cell.channel === 'Push') {
      this.resetToggle(event, false);
      await this.askConsent();
      return;
    }
    await this.save(cell, enabled);
  }

  private async askConsent(): Promise<void> {
    this.blocked.set(false);
    const alert = await this.alerts.create({
      header: this.t('consentTitle'),
      message: this.t('consentBody'),
      buttons: [
        { text: this.t('notNow'), role: 'cancel' },
        { text: this.t('allow'), handler: () => this.allowPromotions() },
      ],
    });
    await alert.present();
  }

  private async allowPromotions(): Promise<void> {
    if (!(await this.api.ensurePushPermission())) {
      this.blocked.set(true);
      return;
    }
    const cell = this.rows().find((r) => r.category === 'Promotions' && r.channel === 'Push');
    if (cell) await this.save(cell, true);
  }

  private async save(cell: NotificationPreference, enabled: boolean): Promise<void> {
    this.patch(cell, enabled);
    try {
      await this.api.set(cell.category as ClientPreferenceCategory, cell.channel as ClientPreferenceChannel, enabled);
    } catch {
      this.patch(cell, !enabled);
      const toast = await this.toasts.create({ message: this.t('saveFailed'), duration: 2500, position: 'bottom' });
      await toast.present();
    }
  }

  private patch(cell: NotificationPreference, enabled: boolean): void {
    this.rows.update((rows) =>
      rows.map((r) => (r.category === cell.category && r.channel === cell.channel ? { ...r, enabled } : r))
    );
  }

  private resetToggle(event: Event | undefined, checked: boolean): void {
    const target = event?.target as { checked?: boolean } | null | undefined;
    if (target) target.checked = checked;
  }
}
