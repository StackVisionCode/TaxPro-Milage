import { TripService } from '../../services/trip.service';
import { formatRate } from '../../services/trip-deduction';
import { VehicleInput } from '../../models/interfaces';
/**
 * TaxOffix - Página de Perfil MEJORADA
 * ==========================================
 * Incluye:
 * - Foto de perfil editable
 * - Gestión de vehículos (matrícula, foto, millaje)
 * - Configuración de auto-stop
 * - Ajustes de tracking
 */

import {
  Component,
  OnInit,
  inject,
  ChangeDetectionStrategy,
} from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import {
  IonContent,
  IonToggle,
  IonIcon,
  IonSelect,
  IonSelectOption,
  IonSkeletonText,
  AlertController,
  ToastController,
  ActionSheetController,
  LoadingController,
} from '@ionic/angular';
import { addIcons } from 'ionicons';
import {
  personOutline,
  carOutline,
  settingsOutline,
  logOutOutline,
  cameraOutline,
  createOutline,
  trashOutline,
  addOutline,
  speedometerOutline,
  timeOutline,
  locationOutline,
  shieldCheckmarkOutline,
  fingerPrintOutline,
  informationCircleOutline,
  briefcaseOutline,
  imageOutline,
  chevronForwardOutline,
  checkmarkOutline,
  closeOutline,
  alertCircleOutline,
} from 'ionicons/icons';
import { Camera, CameraResultType, CameraSource } from '@capacitor/camera';
import { Network } from '@capacitor/network';
import { Preferences } from '@capacitor/preferences';
import { HttpEventType } from '@angular/common/http';
import { firstValueFrom } from 'rxjs';

import { CustomerAuthService } from '../../services/customer-auth.service';
import { GpsTrackingService } from '../../services/gps-tracking.service';
import { Vehicle, VehiclePhotoUploadResult } from '../../models/interfaces';
import { ICustomerProfile } from '../../models/customer-login.interface';
import { environment } from '../../../environments/environment';
import { Router, RouterLink } from '@angular/router';
import { CustomerTokenService } from '../../services/customer-token.service';
import { TrackingApiService } from '../../services/tracking-api.service';
import { AvatarService } from '../../services/avatar.service';
import { InfinityLoaderComponent } from '../../shared/infinity-loader.component';
import { ApiProblem, readProblem } from '../../services/api-problem';
import { VehiclePhotoCacheService } from '../../services/vehicle-photo-cache.service';
import {
  VehiclePhotoLocalError,
  VehiclePhotoPickerService,
  VehiclePhotoSource,
} from '../../services/vehicle-photo-picker.service';
import { AppMessageKey, setAppLanguage, t } from '../../i18n/app-messages';
import { vehiclePhotoErrorMessage, vehiclePhotoFailureMessage } from '../../i18n/vehicle-photo-messages';

type VehiclePhotoPhase = 'uploading' | 'verifying' | 'inReview' | 'failed';

/** Estado local de la foto en la tarjeta mientras se sube, verifica o falla. */
interface VehiclePhotoUi {
  phase: VehiclePhotoPhase;
  progress: number;
  preview: string | null;
  message: string | null;
  // Imagen elegida, en memoria, para reintentar sin reabrir la cámara.
  retry: File | null;
}

const POLL_DELAYS_MS = [3000, 6000, 12000, 24000];
const AUTO_RETRY_DELAY_MS = 5000;

// Sin red o servidor caído: se ofrece reintentar con la misma imagen.
function isRetryable(problem: ApiProblem | null): boolean {
  return !problem || problem.status === 0 || problem.status >= 500;
}

@Component({
  selector: 'app-profile',
  standalone: true,
  imports: [
    CommonModule,
    FormsModule,
    RouterLink,
    IonContent,
    IonToggle,
    IonIcon,
    IonSelect,
    IonSelectOption,
    IonSkeletonText,
    InfinityLoaderComponent,
  ],
  templateUrl: './profile.page.html',
  changeDetection: ChangeDetectionStrategy.Eager,
  styleUrl: './profile.page.scss',
})
export class ProfilePage implements OnInit {
  private authService = inject(CustomerAuthService);
  private avatars = inject(AvatarService);
  private gpsService = inject(GpsTrackingService);
  private alertController = inject(AlertController);
  private toastController = inject(ToastController);
  private actionSheetController = inject(ActionSheetController);
  private loadingController = inject(LoadingController);
  private router = inject(Router);
  private customerTokenService: CustomerTokenService =
    inject(CustomerTokenService);
  private vehicleService: TrackingApiService = inject(TrackingApiService);
  private photoCache = inject(VehiclePhotoCacheService);
  private photoPicker = inject(VehiclePhotoPickerService);

  user: ICustomerProfile | null = null;
  profilePhoto: string | null = null;
  defaultAvatar =
    'data:image/svg+xml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9IjAgMCAxMDAgMTAwIj48Y2lyY2xlIGN4PSI1MCIgY3k9IjUwIiByPSI1MCIgZmlsbD0iIzFhMzY1ZCIvPjxjaXJjbGUgY3g9IjUwIiBjeT0iMzUiIHI9IjE4IiBmaWxsPSJ3aGl0ZSIvPjxwYXRoIGQ9Ik0yMCA4NWMwLTIwIDEzLTMwIDMwLTMwczMwIDEwIDMwIDMwIiBmaWxsPSJ3aGl0ZSIvPjwvc3ZnPg==';

  vehicles: Vehicle[] = [];
  readonly maxVehicles = 10;
  // Foto vigente por vehículo, estado local de la subida y carga desde la caché.
  vehiclePhotos: Record<string, string> = {};
  photoUi: Record<string, VehiclePhotoUi> = {};
  photoLoading: Record<string, boolean> = {};
  // Se apaga si el backend responde 403 (sin permiso o sin módulo).
  canManagePhotos = true;
  readonly reducedMotion =
    typeof window !== 'undefined' && !!window.matchMedia?.('(prefers-reduced-motion: reduce)').matches;

  get vehicleLimitReached(): boolean {
    return this.vehicles.length >= this.maxVehicles;
  }

  tr(key: AppMessageKey, params: Record<string, string | number> = {}): string {
    return t(key, params);
  }

  autoStopMinutes: number = 5;
  drivingDetectionEnabled: boolean = true;
  defaultPurpose: string = 'business';
  biometricEnabled: boolean = false;
  biometricAvailable: boolean = false;
  biometricType: string = 'huella digital';

  mileageRateText = '—';
  private tripsApi=inject(TripService);
  appVersion = environment.app.version;

  constructor() {
    addIcons({
      personOutline,
      carOutline,
      settingsOutline,
      logOutOutline,
      cameraOutline,
      createOutline,
      trashOutline,
      addOutline,
      speedometerOutline,
      timeOutline,
      locationOutline,
      shieldCheckmarkOutline,
      fingerPrintOutline,
      informationCircleOutline,
      briefcaseOutline,
      imageOutline,
      chevronForwardOutline,
      checkmarkOutline,
      closeOutline,
      alertCircleOutline,
    });
  }

  async ngOnInit() {
    this.tripsApi.getMileageConfiguration().subscribe({next:c=>{this.mileageRateText=c.mileageRate==null?'No publicada':`${formatRate(c.mileageRate)}/milla`;},error:()=>{this.mileageRateText='—';}});
    await this.loadUserData();
    await this.loadBiometricAvailability();
    await this.loadSettings();
    await this.loadVehicles();
  }

  async ionViewWillEnter() {
    await this.refreshAvatar();
    await this.loadVehicles();
  }
  private async refreshAvatar() {
    try {
      const contact = await firstValueFrom(this.authService.getMyCustomerContact());
      this.profilePhoto = await this.avatars.load(contact.avatarFileId);
    } catch { /* Keep the default avatar when the profile cannot be loaded. */ }
  }
  async loadUserData() {
    this.authService.currentCustomer$.subscribe(
      (customer: ICustomerProfile | null) => {
        this.user = customer;
      }
    );

    await this.refreshAvatar();
  }

  async loadSettings() {
    try {
      // El idioma elegido en Ajustes (español por defecto), no el del teléfono: el resto de la pantalla está en español.
      setAppLanguage((await Preferences.get({ key: 'language' })).value || 'es');

      const autoStop = await Preferences.get({ key: 'autoStopMinutes' });
      if (autoStop.value) {
        this.autoStopMinutes = parseInt(autoStop.value, 10);
      }

      const drivingDetection = await Preferences.get({
        key: 'drivingDetectionEnabled',
      });
      this.drivingDetectionEnabled = drivingDetection.value !== 'false';

      const purpose = await Preferences.get({ key: 'defaultPurpose' });
      if (purpose.value) {
        this.defaultPurpose = purpose.value;
      }

      // Cargar estado real del biométrico desde el servicio
      this.biometricEnabled = await this.authService.isBiometricLoginEnabled();
    } catch (error) {
      console.error('Error cargando configuración:', error);
    }
  }

  async loadVehicles() {
    this.vehicles = [];
    this.vehicleService.getVehicles().subscribe({
      next: vehicles => {
        this.vehicles = vehicles;
        // La caché por fileId evita pedir una URL firmada en cada entrada.
        for (const vehicle of vehicles) void this.loadVehiclePhoto(vehicle);
      },
      error: () => this.showToast('Error loading vehicles', 'danger'),
    });
  }

  private persistVehicle(vehicle: Vehicle): void {
    if (!vehicle.id) return;
    this.vehicleService.updateVehicle(vehicle.id, vehicle).subscribe({
      next: () => { this.loadVehicles(); this.showToast('Vehicle updated'); },
      error: () => { this.loadVehicles(); this.showToast('Error updating vehicle', 'danger'); },
    });
  }

  // ===========================================
  // FOTO DE PERFIL
  // ===========================================

  async changeProfilePhoto() {
    const actionSheet = await this.actionSheetController.create({
      header: 'Cambiar Foto de Perfil',
      buttons: [
        {
          text: 'Tomar Foto',
          icon: 'camera-outline',
          handler: () => this.takePhoto('profile'),
        },
        {
          text: 'Elegir de Galería',
          icon: 'image-outline',
          handler: () => this.pickFromGallery('profile'),
        },
        {
          text: 'Cancelar',
          icon: 'close-outline',
          role: 'cancel',
        },
      ],
    });
    await actionSheet.present();
  }

  async takePhoto(type: 'profile') {
    try {
      const image = await Camera.getPhoto({
        quality: 80,
        allowEditing: true,
        resultType: CameraResultType.Base64,
        source: CameraSource.Camera,
      });


      if (type === 'profile') {
        await this.uploadProfilePhoto(image.base64String);
      }
    } catch (error) {
      console.error('Error tomando foto:', error);
    }
  }

  async pickFromGallery(type: 'profile') {
    try {
      const image = await Camera.getPhoto({
        quality: 80,
        allowEditing: true,
        resultType: CameraResultType.Base64,
        source: CameraSource.Photos,
      });


      if (type === 'profile') {
        await this.uploadProfilePhoto(image.base64String);
      }
    } catch (error) {
      console.error('Error seleccionando foto:', error);
    }
  }

  private async uploadProfilePhoto(base64: string | undefined): Promise<void> {
    if (!base64) {
      await this.showToast('No se pudo leer la foto seleccionada', 'danger');
      return;
    }

    const loading = await this.loadingController.create({
      message: 'Subiendo y verificando la foto...',
      spinner: 'crescent',
    });
    await loading.present();

    try {
      const file = this.base64ToFile(base64, 'profile.jpg');
      const { fileId } = await firstValueFrom(
        this.authService.uploadMyCustomerAvatar(file)
      );

      const result = await this.waitForAvatarApproval(fileId);
      if (result === 'approved') {
        this.profilePhoto = await this.avatars.load(fileId);
        await Preferences.remove({ key: 'profilePhoto' });
        await this.showToast('Foto de perfil actualizada');
      } else if (result === 'pending') {
        await this.showToast(
          'La foto está en revisión y aparecerá cuando sea aprobada',
          'medium'
        );
      } else {
        await this.showToast(
          'La foto no fue aprobada. Elige otra imagen.',
          'warning'
        );
      }
    } catch (error) {
      console.error('Error subiendo foto de perfil:', error);
      await this.showToast('No se pudo subir la foto de perfil', 'danger');
    } finally {
      await loading.dismiss();
    }
  }

  private base64ToFile(base64: string, fileName: string): File {
    const bytes = Uint8Array.from(atob(base64), (character) =>
      character.charCodeAt(0)
    );
    return new File([bytes], fileName, { type: 'image/jpeg' });
  }

  private async waitForAvatarApproval(
    fileId: string
  ): Promise<'approved' | 'pending' | 'rejected'> {
    for (let attempt = 0; attempt < 10; attempt++) {
      await new Promise((resolve) => setTimeout(resolve, 2500));

      let contact;
      try {
        contact = await firstValueFrom(this.authService.getMyCustomerContact());
      } catch {
        continue;
      }

      if (contact.avatarFileId === fileId) return 'approved';
      if (
        contact.avatarModerationFileId === fileId &&
        contact.avatarModerationStatus === 'blocked'
      ) {
        return 'rejected';
      }
      if (
        contact.avatarModerationFileId === fileId &&
        contact.avatarModerationStatus === 'under_review'
      ) {
        continue;
      }
      if (
        contact.avatarUploadStatus === 'failed' ||
        contact.pendingAvatarFileId !== fileId
      ) {
        return 'rejected';
      }
    }

    return 'pending';
  }

  // ===========================================
  // VEHÍCULOS
  // ===========================================

  async addVehicle() {
    if (this.vehicleLimitReached) {
      await this.showToast(t('vehicle.limitReached', { max: this.maxVehicles }), 'warning');
      return;
    }
    const alert = await this.alertController.create({
      header: 'Agregar Vehículo',
      message: 'Todos los campos son opcionales excepto la matrícula',
      inputs: [
        { name: 'plate', type: 'text', placeholder: 'Matrícula/Placa *' },
        { name: 'make', type: 'text', placeholder: 'Marca (ej: Toyota)' },
        { name: 'model', type: 'text', placeholder: 'Modelo (ej: Camry)' },
        { name: 'year', type: 'number', placeholder: 'Año (ej: 2020)' },
        {
          name: 'currentMileage',
          type: 'number',
          placeholder: 'Millaje actual',
        },
      ],
      buttons: [
        { text: 'Cancelar', role: 'cancel' },
        {
          text: 'Agregar',
          handler: (data) => {
            if (!data.plate || data.plate.trim() === '') {
              this.showToast('La matrícula es requerida', 'warning');
              return false;
            }

            const newVehicle: VehicleInput = {
              plate: data.plate.trim().toUpperCase(),
              make: data.make?.trim() || environment.make,
              model: data.model?.trim() || environment.model,
              year: data.year ? parseInt(data.year, 10) : environment.year,
              color: data.color?.trim() || environment.color,
              currentMileage: data.currentMileage
                ? parseInt(data.currentMileage, 10)
                : 0,
              isDefault: this.vehicles.length === 0,
            };

            return this.vehicleService
              .createVehicleProfile(newVehicle)
              .subscribe({
                next: async (response: Vehicle) => {
                  if (response) {
                    this.showToast(
                      'The vehicle profile was created successfully'
                    );
                    this.loadVehicles();
                    return true;
                  }

                  this.showToast('The vehicle cannot be created');
                  return false;
                },
                error: (error) => {
                  const problem = readProblem(error);
                  this.showToast(
                    problem?.code === 'Vehicle.LimitReached'
                      ? vehiclePhotoErrorMessage(problem)
                      : 'Error adding vehicle',
                    'danger'
                  );
                  return false;
                },
              });
          },
        },
      ],
    });
    await alert.present();
  }

  async editVehicle(vehicle: Vehicle) {
    const alert = await this.alertController.create({
      header: 'Editar Vehículo',
      inputs: [
        {
          name: 'plate',
          type: 'text',
          placeholder: 'Matrícula/Placa',
          value: vehicle.plate,
        },
        {
          name: 'make',
          type: 'text',
          placeholder: 'Marca',
          value: vehicle.make || '',
        },
        {
          name: 'model',
          type: 'text',
          placeholder: 'Modelo',
          value: vehicle.model || '',
        },
        {
          name: 'year',
          type: 'number',
          placeholder: 'Año',
          value: vehicle.year?.toString() || '',
        },
        {
          name: 'currentMileage',
          type: 'number',
          placeholder: 'Millaje actual',
          value: vehicle.currentMileage?.toString() || '0',
        },
      ],
      buttons: [
        { text: 'Cancelar', role: 'cancel' },
        {
          text: 'Guardar',
          handler: (data) => {
            if (!data.plate || data.plate.trim() === '') {
              this.showToast('La matrícula es requerida', 'warning');
              return false;
            }

            vehicle.plate = data.plate.trim().toUpperCase();
            vehicle.make = data.make?.trim() || undefined;
            vehicle.model = data.model?.trim() || undefined;
            vehicle.year = data.year ? parseInt(data.year, 10) : undefined;
            vehicle.currentMileage = data.currentMileage
              ? parseInt(data.currentMileage, 10)
              : 0;
            vehicle.updatedAt = new Date().toISOString();

            this.persistVehicle(vehicle);
            return true;
          },
        },
      ],
    });
    await alert.present();
  }

  async deleteVehicle(vehicle: Vehicle) {
    const alert = await this.alertController.create({
      header: 'Eliminar Vehículo',
      message: `¿Estás seguro de eliminar el vehículo ${vehicle.plate}?`,
      buttons: [
        { text: 'Cancelar', role: 'cancel' },
        {
          text: 'Eliminar',
          role: 'destructive',
          handler: () => {
            if (!vehicle.id) return;
            this.vehicleService.deleteVehicle(vehicle.id).subscribe({
              next: () => { this.loadVehicles(); this.showToast('Vehicle deleted'); },
              error: () => this.showToast('Error deleting vehicle', 'danger'),
            });
          },
        },
      ],
    });
    await alert.present();
  }

  async setDefaultVehicle(vehicle: Vehicle) {
    this.persistVehicle({ ...vehicle, isDefault: true });
  }

  // ===========================================
  // FOTO DEL VEHÍCULO (POST/GET/DELETE /mobile/vehicles/{id}/photo)
  // ===========================================

  async changeVehiclePhoto(vehicle: Vehicle) {
    if (!this.canManagePhotos || !vehicle.id) return;
    if (!(await this.isOnline())) {
      await this.showToast(t('vehiclePhoto.error.offline'), 'warning');
      return;
    }
    const buttons: { text: string; role?: string; handler?: () => void }[] = [
      { text: t('vehiclePhoto.sheet.take'), handler: () => void this.startVehiclePhoto(vehicle, 'camera') },
      { text: t('vehiclePhoto.sheet.choose'), handler: () => void this.startVehiclePhoto(vehicle, 'gallery') },
    ];
    if (vehicle.vehiclePhoto?.fileId)
      buttons.push({
        text: t('vehiclePhoto.sheet.remove'),
        role: 'destructive',
        handler: () => void this.removeVehiclePhoto(vehicle),
      });
    buttons.push({ text: t('vehiclePhoto.sheet.cancel'), role: 'cancel' });
    const sheet = await this.actionSheetController.create({ header: t('vehiclePhoto.sheet.title'), buttons });
    await sheet.present();
  }

  async startVehiclePhoto(vehicle: Vehicle, source: VehiclePhotoSource): Promise<void> {
    let file: File | null;
    try {
      file = await this.photoPicker.pick(source);
    } catch (error) {
      const problem =
        error instanceof VehiclePhotoLocalError
          ? { status: 400, code: error.code, reason: '', params: error.params }
          : null;
      await this.showToast(vehiclePhotoErrorMessage(problem), 'danger');
      return;
    }
    if (file) await this.uploadVehiclePhoto(vehicle, file);
  }

  /** Sube la foto con progreso en la tarjeta; un reintento automático si se cae la red. */
  async uploadVehiclePhoto(vehicle: Vehicle, file: File, automaticRetry = true): Promise<void> {
    const id = vehicle.id;
    if (!id) return;
    const previous = this.photoUi[id];
    const preview = previous?.retry === file && previous.preview ? previous.preview : URL.createObjectURL(file);
    if (previous?.preview && previous.preview !== preview) URL.revokeObjectURL(previous.preview);
    const ui: VehiclePhotoUi = { phase: 'uploading', progress: 0, preview, message: null, retry: null };
    this.photoUi[id] = ui;

    let result: VehiclePhotoUploadResult;
    try {
      result = await this.sendVehiclePhoto(id, file, ui);
    } catch (error) {
      if (this.photoUi[id] !== ui) return;
      const problem = readProblem(error);
      if (isRetryable(problem)) {
        if (automaticRetry) {
          await this.wait(AUTO_RETRY_DELAY_MS);
          if (this.photoUi[id] === ui) await this.uploadVehiclePhoto(vehicle, file, false);
          return;
        }
        this.photoUi[id] = { ...ui, phase: 'failed', message: vehiclePhotoErrorMessage(problem), retry: file };
        return;
      }
      // El servidor rechazó la imagen: la tarjeta vuelve a su estado anterior.
      this.clearPhotoUi(id);
      if (problem?.status === 403) this.canManagePhotos = false;
      await this.showToast(vehiclePhotoErrorMessage(problem), 'danger');
      return;
    }
    if (this.photoUi[id] !== ui) return;
    ui.phase = result.status === 'in_review' ? 'inReview' : 'verifying';
    if (ui.phase === 'verifying') await this.pollVehiclePhoto(id, ui);
  }

  async retryVehiclePhoto(vehicle: Vehicle): Promise<void> {
    const file = vehicle.id ? this.photoUi[vehicle.id]?.retry : null;
    if (file) await this.uploadVehiclePhoto(vehicle, file, false);
  }

  async removeVehiclePhoto(vehicle: Vehicle): Promise<void> {
    const alert = await this.alertController.create({
      header: t('vehiclePhoto.remove.title'),
      message: t('vehiclePhoto.remove.body'),
      buttons: [
        { text: t('vehiclePhoto.sheet.cancel'), role: 'cancel' },
        { text: t('vehiclePhoto.remove.confirm'), role: 'destructive', handler: () => this.deleteVehiclePhoto(vehicle) },
      ],
    });
    await alert.present();
  }

  photoPhase(vehicle: Vehicle): VehiclePhotoPhase | null {
    return (vehicle.id && this.photoUi[vehicle.id]?.phase) || null;
  }

  /** Lo que se ve en el recuadro: la vista previa al subir; si no, la vigente; si no hay, la vista previa. */
  photoSrc(vehicle: Vehicle): string | null {
    if (!vehicle.id) return null;
    const ui = this.photoUi[vehicle.id];
    const current = this.vehiclePhotos[vehicle.id] ?? null;
    if (ui?.phase === 'uploading') return ui.preview ?? current;
    if (current) return current;
    return ui && ui.phase !== 'failed' ? ui.preview : null;
  }

  photoDimmed(vehicle: Vehicle): boolean {
    const ui = vehicle.id ? this.photoUi[vehicle.id] : undefined;
    return !!ui?.preview && ui.phase !== 'failed' && this.photoSrc(vehicle) === ui.preview;
  }

  photoStatusText(vehicle: Vehicle): string | null {
    const ui = vehicle.id ? this.photoUi[vehicle.id] : undefined;
    switch (ui?.phase) {
      case 'uploading':
        return t('vehiclePhoto.state.uploading');
      case 'verifying':
        return t('vehiclePhoto.state.verifying');
      case 'inReview':
        return t('vehiclePhoto.state.inReview');
      case 'failed':
        return ui.message;
      default:
        return null;
    }
  }

  photoProgress(vehicle: Vehicle): number {
    return (vehicle.id && this.photoUi[vehicle.id]?.progress) || 0;
  }

  canRetryPhoto(vehicle: Vehicle): boolean {
    return !!vehicle.id && !!this.photoUi[vehicle.id]?.retry;
  }

  photoLabel(vehicle: Vehicle): string {
    const hasPhoto = !!this.photoSrc(vehicle) || !!vehicle.vehiclePhoto?.fileId;
    return t(hasPhoto ? 'vehiclePhoto.a11y.change' : 'vehiclePhoto.a11y.add', { plate: vehicle.plate });
  }

  photoAlt(vehicle: Vehicle): string {
    return t('vehiclePhoto.a11y.image', { plate: vehicle.plate });
  }

  // Imagen no disponible: se vuelve al icono sin mostrar error.
  photoUnavailable(vehicle: Vehicle): void {
    if (vehicle.id && this.photoSrc(vehicle) === this.vehiclePhotos[vehicle.id]) delete this.vehiclePhotos[vehicle.id];
  }

  protected wait(ms: number): Promise<void> {
    return new Promise((resolve) => setTimeout(resolve, ms));
  }

  protected async isOnline(): Promise<boolean> {
    try {
      return (await Network.getStatus()).connected;
    } catch {
      return true;
    }
  }

  private sendVehiclePhoto(id: string, file: File, ui: VehiclePhotoUi): Promise<VehiclePhotoUploadResult> {
    return new Promise((resolve, reject) => {
      this.vehicleService.uploadVehiclePhoto(id, file).subscribe({
        next: (event) => {
          if (event.type === HttpEventType.UploadProgress && event.total)
            ui.progress = Math.round((100 * event.loaded) / event.total);
          else if (event.type === HttpEventType.Response)
            resolve(event.body ?? { fileId: '', status: 'processing' });
        },
        error: reject,
      });
    });
  }

  // Tras el 202: como mucho 4 consultas (3, 6, 12 y 24 s) hasta ready o failed.
  private async pollVehiclePhoto(id: string, ui: VehiclePhotoUi): Promise<void> {
    for (const delay of POLL_DELAYS_MS) {
      await this.wait(delay);
      if (this.photoUi[id] !== ui) return;
      let fresh: Vehicle;
      try {
        fresh = await firstValueFrom(this.vehicleService.getVehicle(id));
      } catch {
        continue;
      }
      if (this.photoUi[id] !== ui) return;
      const target = this.vehicles.find((item) => item.id === id) ?? fresh;
      target.vehiclePhoto = fresh.vehiclePhoto ?? null;
      const status = target.vehiclePhoto?.status;
      if (status === 'ready') {
        this.clearPhotoUi(id);
        await this.loadVehiclePhoto(target);
        await this.showToast(t('vehiclePhoto.success.updated'));
        return;
      }
      if (status === 'failed') {
        this.clearPhotoUi(id);
        this.syncPhotoState(target);
        return;
      }
      if (status === 'in_review') {
        // La revisa una persona: se vuelve a consultar al entrar de nuevo a la pantalla.
        ui.phase = 'inReview';
        return;
      }
    }
  }

  private async deleteVehiclePhoto(vehicle: Vehicle): Promise<void> {
    const id = vehicle.id;
    if (!id) return;
    try {
      await firstValueFrom(this.vehicleService.removeVehiclePhoto(id), { defaultValue: undefined });
    } catch (error) {
      await this.showToast(vehiclePhotoErrorMessage(readProblem(error)), 'danger');
      return;
    }
    delete this.vehiclePhotos[id];
    this.clearPhotoUi(id);
    const target = this.vehicles.find((item) => item.id === id) ?? vehicle;
    target.vehiclePhoto = { fileId: null, status: 'none', failureCode: null, updatedAt: new Date().toISOString() };
    await this.showToast(t('vehiclePhoto.success.removed'));
  }

  /** Lee la foto por `fileId` desde la caché; la heredada solo si no hay foto nueva. */
  private async loadVehiclePhoto(vehicle: Vehicle): Promise<void> {
    const id = vehicle.id;
    if (!id) return;
    this.syncPhotoState(vehicle);
    const state = vehicle.vehiclePhoto;
    if (!state) {
      if (!vehicle.photo) return void delete this.vehiclePhotos[id];
      const legacy = await this.vehicleService.vehiclePhotoUrl(vehicle.photo).catch(() => null);
      if (legacy && this.vehicles.some((item) => item.id === id && item.photo === vehicle.photo))
        this.vehiclePhotos[id] = legacy;
      return;
    }
    const fileId = state.fileId;
    if (!fileId) return void delete this.vehiclePhotos[id];
    this.photoLoading[id] = !this.vehiclePhotos[id];
    const url = await this.photoCache.url(id, fileId);
    this.photoLoading[id] = false;
    const current = this.vehicles.find((item) => item.id === id) ?? vehicle;
    if (current.vehiclePhoto?.fileId !== fileId) return;
    if (url) this.vehiclePhotos[id] = url;
    else delete this.vehiclePhotos[id];
  }

  // Estado que viene del servidor; no pisa una subida en curso de esta sesión.
  private syncPhotoState(vehicle: Vehicle): void {
    const id = vehicle.id;
    if (!id || this.photoUi[id]?.phase === 'uploading') return;
    const local = this.photoUi[id];
    const state = vehicle.vehiclePhoto;
    if (state?.status === 'processing' || state?.status === 'in_review') {
      const phase = state.status === 'processing' ? 'verifying' : 'inReview';
      this.photoUi[id] = { phase, progress: 100, preview: local?.preview ?? null, message: null, retry: null };
    } else if (state?.status === 'failed') {
      if (local?.preview) URL.revokeObjectURL(local.preview);
      this.photoUi[id] = {
        phase: 'failed',
        progress: 0,
        preview: null,
        message: vehiclePhotoFailureMessage(state.failureCode),
        retry: null,
      };
    } else if (local?.phase !== 'failed' || !local.retry) {
      this.clearPhotoUi(id);
    }
  }

  private clearPhotoUi(id: string): void {
    const preview = this.photoUi[id]?.preview;
    if (preview) URL.revokeObjectURL(preview);
    delete this.photoUi[id];
  }

  // ===========================================
  // CONFIGURACIÓN
  // ===========================================

  async loadBiometricAvailability() {
    const biometryType = await this.authService.checkBiometricAvailability();
    if (biometryType) {
      this.biometricAvailable = true;
      const { BiometryType } = await import('@capgo/capacitor-native-biometric');
      this.biometricType = biometryType === BiometryType.FACE_ID ? 'Face ID' : 'huella digital';
    }
  }

  async saveAutoStopSetting() {
    await Preferences.set({
      key: 'autoStopMinutes',
      value: this.autoStopMinutes.toString(),
    });
    this.gpsService.setAutoStopMinutes(this.autoStopMinutes);

    if (this.autoStopMinutes === 0) {
      this.showToast('Auto-stop desactivado (solo manual)');
    } else {
      this.showToast(`Auto-stop: ${this.autoStopMinutes} minutos`);
    }
  }

  async saveDrivingDetectionSetting() {
    await Preferences.set({
      key: 'drivingDetectionEnabled',
      value: this.drivingDetectionEnabled.toString(),
    });

    if (this.drivingDetectionEnabled) {
      this.gpsService.startDrivingDetection();
      this.showToast('Detección de conducción activada');
    } else {
      this.gpsService.stopDrivingDetection();
      this.showToast('Detección de conducción desactivada');
    }
  }

  async saveDefaultPurpose() {
    await Preferences.set({
      key: 'defaultPurpose',
      value: this.defaultPurpose,
    });
  }

  async toggleBiometric() {
    if (this.biometricEnabled) {
      // Activar: verificar identidad primero
      try {
        const { NativeBiometric } = await import(
          '@capgo/capacitor-native-biometric'
        );
        await NativeBiometric.verifyIdentity({
          reason: `Confirma tu ${this.biometricType} para activar el login rápido`,
          title: 'Verificar identidad',
          subtitle: `Usa tu ${this.biometricType}`,
          description:
            'Necesitamos verificar tu identidad para activar esta función',
        });

        // Verificación exitosa → guardar credenciales
        await this.authService.setBiometricLoginEnabled(true);
        this.showToast(`Login con ${this.biometricType} activado`);
      } catch (error) {
        console.error('Error activando biometría:', error);
        this.biometricEnabled = false; // Revertir
        this.showToast('No se pudo verificar tu identidad', 'danger');
      }
    } else {
      // Desactivar: no requiere verificación
      try {
        await this.authService.setBiometricLoginEnabled(false);
        this.showToast(`Login con ${this.biometricType} desactivado`);
      } catch (error) {
        console.error('Error desactivando biometría:', error);
        this.biometricEnabled = true; // Revertir
        this.showToast('Error al desactivar login biométrico', 'danger');
      }
    }
  }

  // ===========================================
  // UTILIDADES
  // ===========================================

  async logout() {
    const currentCustomer = this.authService.currentCustomerSubject.value;
    const customerName = currentCustomer
      ? `${currentCustomer.firstName} ${currentCustomer.lastName}`.trim()
      : this.customerTokenService.getCustomerDisplayNameFromToken();

    const alert = await this.alertController.create({
      header: 'Cerrar Sesión',
      message: '¿Estás seguro de que deseas cerrar sesión?',
      buttons: [
        { text: 'Cancelar', role: 'cancel' },
        {
          text: 'Cerrar Sesión',
          role: 'destructive',
          handler: () =>
            this.authService.logout().subscribe({
              next: async (item: boolean) => {
                if (item) {
                  await this.router.navigate(['/login'], { replaceUrl: true });
                }
              },
              error: async (error) => {
                console.error('Error cerrando sesión:', error);
                await this.showToast('Error cerrando sesión', 'danger');
              },
              complete: () => {
                this.customerTokenService.removeTokens();
                this.authService.currentCustomerSubject.next(null);

                const keysToRemove = Object.keys(localStorage).filter(
                  (key) =>
                    key.startsWith('customer_') ||
                    key.includes('chat_') ||
                    key.includes('webrtc_') ||
                    key.includes('TokenCloud')
                );
                keysToRemove.forEach((key) => localStorage.removeItem(key));
              },
            }),
        },
      ],
    });
    await alert.present();
  }

  private async showToast(message: string, color: string = 'success') {
    const toast = await this.toastController.create({
      message,
      duration: 2000,
      position: 'bottom',
      color,
    });
    await toast.present();
  }
}
