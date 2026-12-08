/**
 * Textos en/es de los ajustes de avisos. Mapa mínimo sin librería de i18n: el idioma sale del ajuste
 * guardado en la app o, si no hay, español.
 */
export type AppLang = 'en' | 'es';

const EN = {
  menuItem: 'Notifications',
  title: 'Notifications',
  back: 'Back',
  intro: 'Choose how your tax office can reach you.',
  loading: 'Loading your settings',
  loadFailed: "We couldn't load your notification settings.",
  retry: 'Try again',
  saveFailed: "We couldn't save that change. Try again.",
  officeTitle: 'Updates from your tax office',
  officeHint: 'Reminders and news about your documents, requests and appointments.',
  promotionsTitle: 'Promotions and offers',
  promotionsHint: 'Offers and announcements from your tax office. Off until you turn them on.',
  push: 'Notifications on this device',
  inApp: 'In-app messages',
  blocked: 'Notifications are blocked in your phone settings.',
  consentTitle: 'Get promotions from your tax office?',
  consentBody:
    "We'll send offers and announcements from your tax office to this device. You can turn this off anytime in Settings.",
  allow: 'Allow',
  notNow: 'Not now',
};

export type NoticeTextKey = keyof typeof EN;

const ES: Readonly<Record<NoticeTextKey, string>> = {
  menuItem: 'Notificaciones',
  title: 'Notificaciones',
  back: 'Atrás',
  intro: 'Elige cómo puede contactarte tu oficina de impuestos.',
  loading: 'Cargando tus ajustes',
  loadFailed: 'No pudimos cargar tus ajustes de notificaciones.',
  retry: 'Intentar de nuevo',
  saveFailed: 'No pudimos guardar ese cambio. Inténtalo de nuevo.',
  officeTitle: 'Avisos de tu oficina de impuestos',
  officeHint: 'Recordatorios y novedades sobre tus documentos, solicitudes y citas.',
  promotionsTitle: 'Promociones y ofertas',
  promotionsHint: 'Ofertas y anuncios de tu oficina de impuestos. Apagado hasta que lo actives.',
  push: 'Notificaciones en este dispositivo',
  inApp: 'Mensajes en la app',
  blocked: 'Las notificaciones están bloqueadas en los ajustes de tu teléfono.',
  consentTitle: '¿Quieres recibir promociones de tu oficina de impuestos?',
  consentBody:
    'Te enviaremos ofertas y anuncios de tu oficina de impuestos a este dispositivo. Puedes desactivarlo cuando quieras en Ajustes.',
  allow: 'Permitir',
  notNow: 'Ahora no',
};

const TEXTS: Readonly<Record<AppLang, Readonly<Record<NoticeTextKey, string>>>> = { en: EN, es: ES };

/** `es`, `es-US`, `es-MX`… → español; cualquier otro → inglés. */
export function resolveLang(value: string | null | undefined): AppLang {
  return (value ?? '').trim().toLowerCase().startsWith('es') ? 'es' : 'en';
}

export function noticeText(key: NoticeTextKey, lang: AppLang): string {
  return TEXTS[lang][key];
}
