import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { Capacitor } from '@capacitor/core';
import { Preferences } from '@capacitor/preferences';
import { PushNotifications } from '@capacitor/push-notifications';
import { firstValueFrom } from 'rxjs';
import { environment } from '../../environments/environment';
import { AppLang, resolveLang } from '../pages/notification-settings/notification-settings.texts';

/** Categorías que el cliente controla (enum `NotificationCategory` de Notification). */
export type ClientPreferenceCategory = 'OfficeUpdates' | 'Promotions';
export type ClientPreferenceChannel = 'Push' | 'InApp';

export interface NotificationPreference {
  category: string;
  channel: string;
  enabled: boolean;
  locked: boolean;
  available?: boolean;
}

/** `GET/PUT /notifications/preferences` (la misma API que el portal) y el permiso de Android. */
@Injectable({ providedIn: 'root' })
export class NotificationPreferencesService {
  private http = inject(HttpClient);
  private url = environment.apiUrl + '/notifications/preferences';

  list(): Promise<NotificationPreference[]> {
    return firstValueFrom(this.http.get<NotificationPreference[]>(this.url));
  }

  set(category: ClientPreferenceCategory, channel: ClientPreferenceChannel, enabled: boolean): Promise<void> {
    return firstValueFrom(this.http.put<void>(this.url, { category, channel, enabled }));
  }

  /** Android 13+: pide POST_NOTIFICATIONS solo tras la acción del usuario. En web no aplica. */
  async ensurePushPermission(): Promise<boolean> {
    if (!Capacitor.isNativePlatform()) return true;
    const current = await PushNotifications.checkPermissions();
    if (current.receive === 'granted') return true;
    const asked = await PushNotifications.requestPermissions();
    return asked.receive === 'granted';
  }

  /** Idioma elegido en la app; si no hay, español como el resto de las pantallas. */
  async language(): Promise<AppLang> {
    const saved = await Preferences.get({ key: 'language' });
    return resolveLang(saved.value || 'es');
  }
}
