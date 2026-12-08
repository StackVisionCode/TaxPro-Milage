import { Trip } from '../models/interfaces';
import {
  deductionAmount,
  deductionNotes,
  deductionText,
  deductionTotal,
  formatRate,
  liveDeductionText,
} from './trip-deduction';

const trip = (changes: Partial<Trip> = {}): Trip => ({
  id: '1',
  startTime: '2026-03-01T12:00:00Z',
  status: 'Completed',
  purpose: 'business',
  startLocation: { latitude: 0, longitude: 0, timestamp: 0 },
  route: [],
  distanceMiles: 10,
  distanceKm: 16,
  durationSeconds: 600,
  createdAt: '',
  updatedAt: '',
  syncState: 'synced',
  deduction: {
    status: 'Calculated',
    ratePerMile: 0.725,
    amount: 7.25,
    effectiveFrom: '2026-01-01',
    effectiveTo: '2026-12-31',
  },
  ...changes,
});
const withoutAmount = (status: 'RateMissing' | 'Pending') => ({ status, ratePerMile: null, amount: null });

describe('trip-deduction', () => {
  it('shows the amount calculated by the server', () => {
    expect(deductionText(trip())).toBe('$7.25');
  });
  it('explains why there is no amount', () => {
    expect(deductionText(trip({ purpose: 'personal', estimatedAmount: 0 }))).toBe('Personal, no deducible');
    expect(deductionText(trip({ syncState: 'pending', deduction: undefined }))).toBe('Cálculo pendiente');
    expect(deductionText(trip({ status: 'Cancelled' }))).toBe('Viaje cancelado');
    expect(deductionText(trip({ deduction: withoutAmount('RateMissing') }))).toBe(
      'Falta la tasa del IRS para esta fecha'
    );
  });
  it('reads trips cached before the server sent the deduction', () => {
    expect(deductionAmount(trip({ deduction: undefined, estimatedAmount: 3 }))).toBe(3);
    expect(deductionText(trip({ deduction: undefined, estimatedAmount: null }))).toBe('Cálculo pendiente');
  });
  it('adds what is known and counts deductible trips left out', () => {
    const total = deductionTotal([
      trip(),
      trip({ deduction: withoutAmount('RateMissing') }),
      trip({ purpose: 'personal' }),
      trip({ status: 'Cancelled' }),
    ]);
    expect(total).toEqual({ amount: 7.25, withoutAmount: 1 });
  });
  it('shows the rate with its calendar dates and the moving warning', () => {
    const notes = deductionNotes(trip({ purpose: 'moving' }));
    expect(notes[0]).toContain('$0.725 por milla');
    expect(notes[0]).toMatch(/1 ene 2026.*31 dic 2026/);
    expect(notes[1]).toContain('militares');
  });
  it('marks the live amount as an estimate and never invents a rate', () => {
    expect(liveDeductionText('business', 10, 0.7)).toBe('$7.00 estimado');
    expect(liveDeductionText('business', 10, null)).toBe('Cálculo pendiente');
    expect(liveDeductionText('personal', 10, null)).toBe('Personal, no deducible');
    expect(formatRate(0.7)).toBe('$0.70');
  });
});
