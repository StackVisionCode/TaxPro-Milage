import { ApiProblem } from '../services/api-problem';
import { VehiclePhotoFailureCode } from '../models/interfaces';
import { AppMessageKey, t } from './app-messages';

const MB = 1024 * 1024;

// Texto por `code` del backend (regla I16); nunca se muestra el `message` del servidor.
const ERROR_KEYS: Record<string, AppMessageKey> = {
  'Vehicle.Photo.Empty': 'vehiclePhoto.error.empty',
  'Vehicle.Photo.TooLarge': 'vehiclePhoto.error.tooLarge',
  'Vehicle.Photo.UnsupportedFormat': 'vehiclePhoto.error.unsupportedFormat',
  'Vehicle.Photo.Animated': 'vehiclePhoto.error.animated',
  'Vehicle.Photo.TooManyPixels': 'vehiclePhoto.error.tooManyPixels',
  'Vehicle.Photo.TooSmall': 'vehiclePhoto.error.tooSmall',
  'Vehicle.Photo.Corrupt': 'vehiclePhoto.error.corrupt',
  'Vehicle.Photo.StorageUnavailable': 'vehiclePhoto.error.storageUnavailable',
  'Vehicle.Photo.NotFound': 'vehiclePhoto.error.notFound',
  'Vehicle.Photo.ExternalUrlNotAllowed': 'vehiclePhoto.error.externalUrl',
  'Vehicle.LimitReached': 'vehicle.limitReached',
  'Vehicle.NotFound': 'vehicle.notFound',
};

const FAILURE_KEYS: Record<VehiclePhotoFailureCode, AppMessageKey> = {
  infected: 'vehiclePhoto.failure.infected',
  blocked: 'vehiclePhoto.failure.blocked',
  rejected: 'vehiclePhoto.failure.rejected',
  storage_full: 'vehiclePhoto.failure.storageFull',
  timed_out: 'vehiclePhoto.failure.timedOut',
};

/** Mensaje para un error al subir o quitar la foto, o al crear un vehículo. */
export function vehiclePhotoErrorMessage(problem: ApiProblem | null): string {
  const key = problem ? ERROR_KEYS[problem.code] : undefined;
  if (problem && key) return t(key, messageParams(problem.params));
  // El Gateway corta el archivo grande sin `code`.
  if (problem?.status === 413) return t('vehiclePhoto.error.tooLarge', messageParams(problem.params));
  if (problem?.status === 429) return t('vehiclePhoto.error.tooManyAttempts');
  if (problem?.status === 0) return t('vehiclePhoto.error.interrupted');
  if (problem?.status === 403) return t('vehiclePhoto.error.forbidden');
  return t('vehiclePhoto.error.generic');
}

/** Mensaje para `vehiclePhoto.failureCode` (fallo posterior al 202). */
export function vehiclePhotoFailureMessage(code: VehiclePhotoFailureCode | null | undefined): string {
  return t((code && FAILURE_KEYS[code]) || 'vehiclePhoto.failure.rejected');
}

function messageParams(params: Record<string, unknown>): Record<string, string | number> {
  const result: Record<string, string | number> = { maxMb: 8 };
  for (const [name, value] of Object.entries(params))
    if (typeof value === 'number' || typeof value === 'string') result[name] = value;
  const maxBytes = Number(params['maxBytes']);
  if (Number.isFinite(maxBytes) && maxBytes > 0) result['maxMb'] = Math.round((maxBytes / MB) * 10) / 10;
  return result;
}
