import { TestBed } from '@angular/core/testing';

import { setAppLanguage } from '../i18n/app-messages';
import { MobileTripSyncService, PendingTripRecord } from './mobile-trip-sync.service';
import { TripExportService } from './trip-export.service';

const record = (extra: Partial<PendingTripRecord> = {}): PendingTripRecord => ({
  clientTripId: 'trip-a',
  startedAt: '2026-11-29T12:00:00Z',
  vehicle: 'ABC-123',
  purpose: 'business',
  miles: 12.346,
  notes: '',
  held: false,
  ...extra,
});

describe('TripExportService', () => {
  let service: TripExportService;
  let sync: { pendingSnapshot: jasmine.Spy };

  beforeEach(() => {
    setAppLanguage('en');
    sync = { pendingSnapshot: jasmine.createSpy('pendingSnapshot') };
    TestBed.configureTestingModule({ providers: [{ provide: MobileTripSyncService, useValue: sync }] });
    service = TestBed.inject(TripExportService);
  });

  it('builds a CSV with date, vehicle, purpose, miles and notes', () => {
    const lines = service
      .buildCsv([record({ notes: 'Client, visit "A"' }), record({ miles: null, purpose: 'medical' })])
      .split('\r\n');
    expect(lines[0]).toBe('Date,Vehicle,Purpose,Miles,Notes');
    expect(lines[1]).toBe('2026-11-29,ABC-123,business,12.35,"Client, visit ""A"""');
    expect(lines[2]).toBe('2026-11-29,ABC-123,medical,,');
  });

  it('neutralizes spreadsheet formulas', () => {
    const lines = service.buildCsv([record({ notes: '=HYPERLINK("x")', vehicle: '+1' })]).split('\r\n');
    expect(lines[1]).toBe(`2026-11-29,'+1,business,12.35,"'=HYPERLINK(""x"")"`);
  });

  it('translates the header', () => {
    setAppLanguage('es');
    expect(service.buildCsv([]).split('\r\n')[0]).toBe('Fecha,Vehículo,Propósito,Millas,Notas');
  });

  it('names the file taxoffix-trips-{yyyy-mm-dd}.csv', () => {
    expect(service.fileName(new Date(2026, 10, 30, 9))).toBe('taxoffix-trips-2026-11-30.csv');
  });

  it('exports the pending trips of the given account without touching the queue', async () => {
    sync.pendingSnapshot.and.resolveTo([record()]);
    const deliver = spyOn(service, 'deliver').and.resolveTo('shared');
    await expectAsync(service.exportPending('office:customer:user')).toBeResolvedTo('shared');
    expect(sync.pendingSnapshot).toHaveBeenCalledWith('office:customer:user');
    expect(deliver.calls.mostRecent().args[0]).toMatch(/^taxoffix-trips-\d{4}-\d{2}-\d{2}\.csv$/);
    expect(deliver.calls.mostRecent().args[1]).toContain('ABC-123');
  });

  it('says when there is nothing to export', async () => {
    sync.pendingSnapshot.and.resolveTo([]);
    const deliver = spyOn(service, 'deliver');
    await expectAsync(service.exportPending()).toBeResolvedTo('empty');
    expect(deliver).not.toHaveBeenCalled();
  });
});
