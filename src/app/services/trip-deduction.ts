import { Trip, TripDeduction, TripDeductionStatus, TripPurpose } from '../models/interfaces';

const STATUS_TEXT: Record<Exclude<TripDeductionStatus, 'Calculated'>, string> = {
  Pending: 'Cálculo pendiente',
  NotDeductible: 'Personal, no deducible',
  RateMissing: 'Falta la tasa del IRS para esta fecha',
  Cancelled: 'Viaje cancelado',
};
const MOVING_NOTE =
  'La mudanza solo es deducible para militares en servicio activo y personal de la comunidad de inteligencia.';

export interface DeductionTotal {
  amount: number;
  /** Viajes deducibles que el total no incluye: sin tasa del IRS o sin confirmar por el servidor. */
  withoutAmount: number;
}

/** Estado de la deducción; sin respuesta del servidor el cálculo está pendiente. */
export function deductionStatus(trip: Trip): TripDeductionStatus {
  if (trip.status === 'Cancelled') return 'Cancelled';
  if (trip.purpose === 'personal') return 'NotDeductible';
  if (trip.syncState === 'pending') return 'Pending';
  if (trip.deduction) return trip.deduction.status;
  return trip.estimatedAmount == null ? 'Pending' : 'Calculated';
}

export function deductionAmount(trip: Trip): number | null {
  if (deductionStatus(trip) !== 'Calculated') return null;
  return trip.deduction ? trip.deduction.amount : trip.estimatedAmount ?? null;
}

/** Importe en dólares o el motivo por el que no lo hay. */
export function deductionText(trip: Trip): string {
  const status = deductionStatus(trip);
  if (status !== 'Calculated') return STATUS_TEXT[status];
  const amount = deductionAmount(trip);
  return amount == null ? STATUS_TEXT.Pending : formatUsd(amount);
}

export function deductionTotal(trips: Trip[]): DeductionTotal {
  const deductible = trips.filter(
    (trip) => trip.status === 'Completed' && trip.purpose !== 'personal'
  );
  const amounts = deductible.map(deductionAmount).filter((amount) => amount != null);
  return {
    amount: amounts.reduce((sum, amount) => sum + amount, 0),
    withoutAmount: deductible.length - amounts.length,
  };
}

/** Tasa y vigencia con que se calculó el viaje, más el aviso de mudanza. */
export function deductionNotes(trip: Trip): string[] {
  const notes: string[] = [];
  const rate = trip.deduction;
  if (deductionStatus(trip) === 'Calculated' && rate?.ratePerMile != null)
    notes.push(`Tasa del IRS: ${formatRate(rate.ratePerMile)} por milla${validity(rate)}.`);
  if (trip.purpose === 'moving') notes.push(MOVING_NOTE);
  return notes;
}

/** Estimado del recorrido en curso; `rate` es null si aún no se conoce la tasa. */
export function liveDeductionText(
  purpose: TripPurpose | undefined,
  miles: number,
  rate: number | null
): string {
  if (purpose === 'personal') return STATUS_TEXT.NotDeductible;
  return rate == null ? STATUS_TEXT.Pending : `${formatUsd(miles * rate)} estimado`;
}

export function formatUsd(amount: number): string {
  return new Intl.NumberFormat('en-US', { style: 'currency', currency: 'USD' }).format(amount);
}

/** Las tasas del IRS pueden llevar medio centavo: $0.725. */
export function formatRate(rate: number): string {
  return new Intl.NumberFormat('en-US', {
    style: 'currency',
    currency: 'USD',
    minimumFractionDigits: 2,
    maximumFractionDigits: 4,
  }).format(rate);
}

function validity(rate: TripDeduction): string {
  if (!rate.effectiveFrom || !rate.effectiveTo) return '';
  return `, vigente del ${calendarDate(rate.effectiveFrom)} al ${calendarDate(rate.effectiveTo)}`;
}

/** Fecha sin hora (AAAA-MM-DD): se lee en UTC para no correrla un día. */
function calendarDate(value: string): string {
  return new Date(`${value}T00:00:00Z`).toLocaleDateString('es-ES', {
    day: 'numeric',
    month: 'short',
    year: 'numeric',
    timeZone: 'UTC',
  });
}
