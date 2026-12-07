/** Catálogo mínimo en/es de la app (APP-021): acceso, cola, sesión, login y foto del vehículo. */
export type AppLanguage = 'en' | 'es';

const en = {
  'access.notIncludedTitle': 'Mobile app not available',
  'access.notIncludedUsePortal':
    "Your tax office doesn't offer the mobile app right now. You can keep using the client web portal.",
  'access.notIncludedContact':
    "Your tax office doesn't offer the mobile app right now. Contact your tax office if you need help.",
  'access.openPortal': 'Open client portal',
  'access.officePaused': "Your tax office's services are paused right now. Contact your tax office.",
  'access.officePausedShort': 'Services paused',
  'access.notInAppShort': 'Not available in the app',
  'access.graceBanner':
    'Your tax office is ending mobile app access on {{ date }}. You can still sync trips you already recorded.',
  'access.graceShort': 'Mobile app access ends on {{ date }}',
  'access.newTripBlocked':
    "You can't start new trips in the app. Trips you already recorded will sync until {{ date }}.",
  'access.ended': 'Mobile app access ended for your tax office. Trips saved on this phone are kept.',
  'sync.pending.one': "{{ count }} trip is saved on this phone and hasn't synced.",
  'sync.pending.other': "{{ count }} trips are saved on this phone and haven't synced.",
  'sync.export': 'Export trips',
  'sync.exportEmpty': 'There are no pending trips to export.',
  'sync.exportFailed': "We couldn't export your trips. Try again.",
  'export.date': 'Date',
  'export.vehicle': 'Vehicle',
  'export.purpose': 'Purpose',
  'export.miles': 'Miles',
  'export.notes': 'Notes',
  'mileage.unavailable': "Mileage tracking isn't available for your tax office.",
  'session.noConnection': "No connection. We'll try again when you're back online.",
  'session.quickSignInOff':
    'Quick sign-in was turned off because your session ended. Sign in with your password to turn it back on.',
  'session.forgotHint': "Reset it on your office's client portal.",
  'session.signedOut': 'You were signed out. Sign in again to continue.',
  'session.passwordChanged': 'Your password was changed. Sign in with your new password.',
  'session.mfaReset': 'Your two-step verification was reset. Sign in again to continue.',
  'session.expired': 'For your security, sessions in the app last up to 90 days. Sign in again to continue.',
  'session.expiresSoon': "For your security, you'll need to sign in again on {{ date }}.",
  'login.mfaSetupRequired':
    'Your tax office requires two-step verification. Turn it on in the web portal, then sign in here again.',
  'login.noConnection': "Can't reach the server. Check your internet connection.",
  'login.lockedOut.one': 'Too many attempts. Try again in {{ count }} minute.',
  'login.lockedOut.other': 'Too many attempts. Try again in {{ count }} minutes.',
  'login.invalid': 'Incorrect email or password.',
  'login.mfaInvalid': 'The code is incorrect or expired.',
  'login.handoffInvalid': 'Your sign-in expired. Enter your email and password again.',
  'login.takeoverInvalid': 'The confirmation expired. Sign in again.',
  'vehiclePhoto.sheet.title': 'Vehicle photo',
  'vehiclePhoto.sheet.take': 'Take photo',
  'vehiclePhoto.sheet.choose': 'Choose from gallery',
  'vehiclePhoto.sheet.remove': 'Remove photo',
  'vehiclePhoto.sheet.cancel': 'Cancel',
  'vehiclePhoto.state.uploading': 'Uploading photo…',
  'vehiclePhoto.state.verifying': 'Verifying photo…',
  'vehiclePhoto.state.inReview': 'Photo under review.',
  'vehiclePhoto.action.retry': 'Retry',
  'vehiclePhoto.a11y.change': 'Change photo of vehicle {{ plate }}',
  'vehiclePhoto.a11y.add': 'Add a photo to vehicle {{ plate }}',
  'vehiclePhoto.a11y.image': 'Photo of vehicle {{ plate }}',
  'vehiclePhoto.error.empty': 'Choose a photo to upload.',
  'vehiclePhoto.error.tooLarge': 'This photo is too large. The maximum size is {{ maxMb }} MB.',
  'vehiclePhoto.error.unsupportedFormat': "This file type isn't supported. Use a JPEG, PNG or WebP image.",
  'vehiclePhoto.error.animated': "Animated images aren't supported.",
  'vehiclePhoto.error.tooManyPixels': 'This image is too big to process. Choose a smaller one.',
  'vehiclePhoto.error.tooSmall': 'This image is too small. Use one at least {{ minSide }} pixels wide.',
  'vehiclePhoto.error.corrupt': "This image is damaged and can't be opened.",
  'vehiclePhoto.error.storageUnavailable': "We couldn't save the photo right now. Try again.",
  'vehiclePhoto.error.notFound': 'This vehicle has no photo.',
  'vehiclePhoto.error.externalUrl': "Web addresses can't be used as a vehicle photo.",
  'vehiclePhoto.error.tooManyAttempts': 'Too many attempts. Try again in a minute.',
  'vehiclePhoto.error.offline': "You're offline. Connect to change the photo.",
  'vehiclePhoto.error.interrupted': 'The upload was interrupted. Check your connection and retry.',
  'vehiclePhoto.error.forbidden': "You can't change this vehicle's photo.",
  'vehiclePhoto.error.generic': "We couldn't save the photo. Try again.",
  'vehiclePhoto.failure.infected': "This photo didn't pass the security check. Choose another one.",
  'vehiclePhoto.failure.blocked': "This photo isn't allowed. Choose another one.",
  'vehiclePhoto.failure.rejected': "We couldn't process this photo. Try again.",
  'vehiclePhoto.failure.storageFull': "The photo couldn't be saved. Contact your tax office.",
  'vehiclePhoto.failure.timedOut': 'Verifying the photo took too long. Try again.',
  'vehiclePhoto.success.updated': 'Vehicle photo updated.',
  'vehiclePhoto.success.removed': 'Vehicle photo removed.',
  'vehiclePhoto.remove.title': "Remove this vehicle's photo?",
  'vehiclePhoto.remove.body': 'The vehicle and its trips stay as they are.',
  'vehiclePhoto.remove.confirm': 'Remove',
  'vehicle.limitReached': "You've reached the limit of {{ max }} vehicles.",
  'vehicle.notFound': 'Vehicle was not found.',
};

export type AppMessageKey = keyof typeof en;

// Mismo tipo que en: una clave que falte o sobre no compila.
const es: Record<AppMessageKey, string> = {
  'access.notIncludedTitle': 'App móvil no disponible',
  'access.notIncludedUsePortal':
    'Tu oficina no ofrece la app móvil en este momento. Puedes seguir usando el portal web del cliente.',
  'access.notIncludedContact':
    'Tu oficina no ofrece la app móvil en este momento. Comunícate con tu oficina si necesitas ayuda.',
  'access.openPortal': 'Abrir el portal del cliente',
  'access.officePaused': 'Los servicios de tu oficina están en pausa en este momento. Comunícate con tu oficina.',
  'access.officePausedShort': 'Servicios en pausa',
  'access.notInAppShort': 'No disponible en la app',
  'access.graceBanner':
    'Tu oficina dejará de ofrecer la app móvil el {{ date }}. Todavía puedes sincronizar los viajes que ya registraste.',
  'access.graceShort': 'El acceso a la app termina el {{ date }}',
  'access.newTripBlocked':
    'Ya no puedes iniciar viajes nuevos en la app. Los viajes que ya registraste se sincronizarán hasta el {{ date }}.',
  'access.ended': 'Tu oficina dejó de ofrecer la app móvil. Los viajes guardados en este teléfono se conservan.',
  'sync.pending.one': '{{ count }} viaje está guardado en este teléfono y no se ha sincronizado.',
  'sync.pending.other': '{{ count }} viajes están guardados en este teléfono y no se han sincronizado.',
  'sync.export': 'Exportar viajes',
  'sync.exportEmpty': 'No hay viajes pendientes para exportar.',
  'sync.exportFailed': 'No pudimos exportar tus viajes. Inténtalo de nuevo.',
  'export.date': 'Fecha',
  'export.vehicle': 'Vehículo',
  'export.purpose': 'Propósito',
  'export.miles': 'Millas',
  'export.notes': 'Notas',
  'mileage.unavailable': 'El registro de millas no está disponible para tu oficina.',
  'session.noConnection': 'Sin conexión. Lo intentaremos de nuevo cuando vuelvas a estar en línea.',
  'session.quickSignInOff':
    'El inicio rápido se desactivó porque tu sesión terminó. Inicia sesión con tu contraseña para volver a activarlo.',
  'session.forgotHint': 'Restablécela en el portal del cliente de tu oficina.',
  'session.signedOut': 'Se cerró tu sesión. Inicia sesión de nuevo para continuar.',
  'session.passwordChanged': 'Se cambió tu contraseña. Inicia sesión con tu nueva contraseña.',
  'session.mfaReset': 'Se restableció tu verificación en dos pasos. Inicia sesión de nuevo para continuar.',
  'session.expired': 'Por tu seguridad, la sesión en la app dura hasta 90 días. Inicia sesión de nuevo para continuar.',
  'session.expiresSoon': 'Por tu seguridad, tendrás que iniciar sesión de nuevo el {{ date }}.',
  'login.mfaSetupRequired':
    'Tu oficina exige verificación en dos pasos. Actívala desde el portal web y vuelve a iniciar sesión aquí.',
  'login.noConnection': 'No hay conexión con el servidor. Revisa tu internet.',
  'login.lockedOut.one': 'Demasiados intentos. Intenta de nuevo en {{ count }} minuto.',
  'login.lockedOut.other': 'Demasiados intentos. Intenta de nuevo en {{ count }} minutos.',
  'login.invalid': 'Correo o contraseña incorrectos.',
  'login.mfaInvalid': 'El código es incorrecto o venció.',
  'login.handoffInvalid': 'El inicio de sesión venció. Vuelve a ingresar tu correo y contraseña.',
  'login.takeoverInvalid': 'La confirmación venció. Vuelve a iniciar sesión.',
  'vehiclePhoto.sheet.title': 'Foto del vehículo',
  'vehiclePhoto.sheet.take': 'Tomar foto',
  'vehiclePhoto.sheet.choose': 'Elegir de la galería',
  'vehiclePhoto.sheet.remove': 'Quitar foto',
  'vehiclePhoto.sheet.cancel': 'Cancelar',
  'vehiclePhoto.state.uploading': 'Subiendo foto…',
  'vehiclePhoto.state.verifying': 'Verificando foto…',
  'vehiclePhoto.state.inReview': 'Foto en revisión.',
  'vehiclePhoto.action.retry': 'Reintentar',
  'vehiclePhoto.a11y.change': 'Cambiar la foto del vehículo {{ plate }}',
  'vehiclePhoto.a11y.add': 'Agregar una foto al vehículo {{ plate }}',
  'vehiclePhoto.a11y.image': 'Foto del vehículo {{ plate }}',
  'vehiclePhoto.error.empty': 'Elige una foto para subir.',
  'vehiclePhoto.error.tooLarge': 'Esta foto es demasiado grande. El tamaño máximo es {{ maxMb }} MB.',
  'vehiclePhoto.error.unsupportedFormat': 'Este tipo de archivo no es compatible. Usa una imagen JPEG, PNG o WebP.',
  'vehiclePhoto.error.animated': 'No se admiten imágenes animadas.',
  'vehiclePhoto.error.tooManyPixels': 'Esta imagen es demasiado grande para procesarla. Elige una más pequeña.',
  'vehiclePhoto.error.tooSmall': 'Esta imagen es demasiado pequeña. Usa una de al menos {{ minSide }} píxeles de ancho.',
  'vehiclePhoto.error.corrupt': 'Esta imagen está dañada y no se puede abrir.',
  'vehiclePhoto.error.storageUnavailable': 'No pudimos guardar la foto en este momento. Inténtalo de nuevo.',
  'vehiclePhoto.error.notFound': 'Este vehículo no tiene foto.',
  'vehiclePhoto.error.externalUrl': 'No se puede usar una dirección web como foto del vehículo.',
  'vehiclePhoto.error.tooManyAttempts': 'Demasiados intentos. Inténtalo de nuevo en un minuto.',
  'vehiclePhoto.error.offline': 'No tienes conexión. Conéctate para cambiar la foto.',
  'vehiclePhoto.error.interrupted': 'La subida se interrumpió. Revisa tu conexión y vuelve a intentarlo.',
  'vehiclePhoto.error.forbidden': 'No puedes cambiar la foto de este vehículo.',
  'vehiclePhoto.error.generic': 'No pudimos guardar la foto. Inténtalo de nuevo.',
  'vehiclePhoto.failure.infected': 'Esta foto no pasó la revisión de seguridad. Elige otra.',
  'vehiclePhoto.failure.blocked': 'Esta foto no está permitida. Elige otra.',
  'vehiclePhoto.failure.rejected': 'No pudimos procesar esta foto. Inténtalo de nuevo.',
  'vehiclePhoto.failure.storageFull': 'No se pudo guardar la foto. Comunícate con tu oficina de impuestos.',
  'vehiclePhoto.failure.timedOut': 'La verificación de la foto tardó demasiado. Inténtalo de nuevo.',
  'vehiclePhoto.success.updated': 'Foto del vehículo actualizada.',
  'vehiclePhoto.success.removed': 'Foto del vehículo eliminada.',
  'vehiclePhoto.remove.title': '¿Quitar la foto de este vehículo?',
  'vehiclePhoto.remove.body': 'El vehículo y sus viajes no cambian.',
  'vehiclePhoto.remove.confirm': 'Quitar',
  'vehicle.limitReached': 'Llegaste al límite de {{ max }} vehículos.',
  'vehicle.notFound': 'No se encontró el vehículo.',
};

export const APP_MESSAGES: Record<AppLanguage, Record<AppMessageKey, string>> = { en, es };

type PluralBase = {
  [K in AppMessageKey]: K extends `${infer B}.one` ? B : never;
}[AppMessageKey];

let current: AppLanguage = resolveAppLanguage(null, typeof navigator === 'undefined' ? null : navigator.language);

/** Idioma del perfil si es en/es; si no, el del dispositivo; por defecto inglés. */
export function resolveAppLanguage(profile?: string | null, device?: string | null): AppLanguage {
  return supported(profile) ?? supported(device) ?? 'en';
}

export function appLanguage(): AppLanguage {
  return current;
}

/** Cambia el idioma activo; un valor no soportado cae al del dispositivo. */
export function setAppLanguage(language: string | null | undefined): AppLanguage {
  current = resolveAppLanguage(language, typeof navigator === 'undefined' ? null : navigator.language);
  return current;
}

export function t(key: AppMessageKey, params: Record<string, string | number> = {}): string {
  return APP_MESSAGES[current][key].replace(/\{\{\s*(\w+)\s*\}\}/g, (match, name: string) =>
    name in params ? String(params[name]) : match
  );
}

export function tCount(base: PluralBase, count: number): string {
  return t(`${base}.${count === 1 ? 'one' : 'other'}` as AppMessageKey, { count });
}

/** Fecha larga en el idioma activo (p. ej. "December 30, 2026"). */
export function formatAppDate(iso: string): string {
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return iso;
  return date.toLocaleDateString(current === 'es' ? 'es-US' : 'en-US', {
    year: 'numeric',
    month: 'long',
    day: 'numeric',
  });
}

function supported(language: string | null | undefined): AppLanguage | null {
  const prefix = language?.trim().toLowerCase().slice(0, 2);
  return prefix === 'en' || prefix === 'es' ? prefix : null;
}
