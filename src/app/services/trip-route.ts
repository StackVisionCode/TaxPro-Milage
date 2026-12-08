import { GpsPoint, Trip } from '../models/interfaces';

/** Salto entre dos puntos que ya no se puede dar por camino recorrido; el mismo valor usan servidor y CRM. */
export const ROUTE_GAP_METERS = 250;

const GOOD_ACCURACY_METERS = 50;
const POOR_ACCURACY_METERS = 100;
const POOR_ACCURACY_AFTER_MS = 30_000;
const MIN_STEP_METERS = 10;
const SLOW_STEP_METERS = 15;
const DRIVING_SPEED = 2.2;
/** 200 mph: un salto más rápido es un error del GPS. */
const MAX_SPEED = 90;
const EARTH_METERS = 6_371_000;

export function metersBetween(a: GpsPoint, b: GpsPoint): number {
  const rad = Math.PI / 180;
  const h =
    Math.sin(((b.latitude - a.latitude) * rad) / 2) ** 2 +
    Math.cos(a.latitude * rad) *
      Math.cos(b.latitude * rad) *
      Math.sin(((b.longitude - a.longitude) * rad) / 2) ** 2;
  return EARTH_METERS * 2 * Math.asin(Math.min(1, Math.sqrt(h)));
}

/**
 * ¿La posición forma parte de la ruta? Deja fuera el ruido de un vehículo parado, los saltos imposibles y las
 * posiciones imprecisas; tras 30 s sin puntos acepta hasta 100 m si el avance supera ese margen.
 */
export function extendsRoute(last: GpsPoint, fix: GpsPoint): boolean {
  const elapsed = fix.timestamp - last.timestamp;
  if (elapsed <= 0) return false;
  const meters = metersBetween(last, fix);
  if (meters < MIN_STEP_METERS || meters / (elapsed / 1000) > MAX_SPEED) return false;
  const accuracy = fix.accuracy ?? 0;
  if (accuracy > GOOD_ACCURACY_METERS)
    return accuracy <= POOR_ACCURACY_METERS && elapsed >= POOR_ACCURACY_AFTER_MS && meters > accuracy;
  return (fix.speed ?? 0) >= DRIVING_SPEED || meters > Math.max(SLOW_STEP_METERS, accuracy);
}

/** Lo que diga el servidor; en un viaje aún sin sincronizar, la misma regla sobre la ruta guardada. */
export function isRouteIncomplete(trip: Pick<Trip, 'routeIncomplete' | 'route'>): boolean {
  if (trip.routeIncomplete !== undefined) return trip.routeIncomplete;
  let total = 0;
  let gaps = 0;
  for (let i = 1; i < trip.route.length; i++) {
    const meters = metersBetween(trip.route[i - 1], trip.route[i]);
    total += meters;
    if (meters > ROUTE_GAP_METERS) gaps += meters;
  }
  return gaps > total * 0.1;
}

/** Una máxima menor que la media no es real: el teléfono no informó la velocidad. */
export function topSpeedMph(trip: Pick<Trip, 'maxSpeedMph' | 'averageSpeedMph'>): number | null {
  const max = trip.maxSpeedMph ?? 0;
  return max > 0 && max >= (trip.averageSpeedMph ?? 0) ? max : null;
}

/** Tramos de la ruta separados en camino registrado y saltos sin señal. */
export function routeSegments(route: GpsPoint[]): { gap: boolean; points: GpsPoint[] }[] {
  const segments: { gap: boolean; points: GpsPoint[] }[] = [];
  let current = route.slice(0, 1);
  for (let i = 1; i < route.length; i++) {
    if (metersBetween(route[i - 1], route[i]) <= ROUTE_GAP_METERS) {
      current.push(route[i]);
      continue;
    }
    if (current.length > 1) segments.push({ gap: false, points: current });
    segments.push({ gap: true, points: [route[i - 1], route[i]] });
    current = [route[i]];
  }
  if (current.length > 1) segments.push({ gap: false, points: current });
  return segments;
}
