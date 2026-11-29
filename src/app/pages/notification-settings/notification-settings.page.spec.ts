import { ComponentFixture, TestBed } from '@angular/core/testing';
import { provideRouter } from '@angular/router';
import { AlertController, ToastController } from '@ionic/angular';
import {
  NotificationPreference,
  NotificationPreferencesService,
} from '../../services/notification-preferences.service';
import { NotificationSettingsPage } from './notification-settings.page';
import { noticeText, resolveLang } from './notification-settings.texts';

const ROWS: NotificationPreference[] = [
  { category: 'OfficeUpdates', channel: 'Push', enabled: true, locked: false, available: true },
  { category: 'OfficeUpdates', channel: 'InApp', enabled: true, locked: false, available: true },
  { category: 'Promotions', channel: 'Push', enabled: false, locked: false, available: true },
  { category: 'Promotions', channel: 'InApp', enabled: true, locked: false, available: true },
  { category: 'Billing', channel: 'Email', enabled: true, locked: false, available: true },
];

interface AlertOptions {
  header: string;
  message: string;
  buttons: { text: string; role?: string; handler?: () => unknown }[];
}

describe('NotificationSettingsPage', () => {
  let api: jasmine.SpyObj<NotificationPreferencesService>;
  let alerts: AlertOptions[];
  let toasts: { message: string }[];

  async function mount(lang: 'en' | 'es' = 'en', rows = ROWS): Promise<ComponentFixture<NotificationSettingsPage>> {
    api = jasmine.createSpyObj('NotificationPreferencesService', ['list', 'set', 'ensurePushPermission', 'language']);
    api.list.and.resolveTo(rows.map((r) => ({ ...r })));
    api.set.and.resolveTo();
    api.ensurePushPermission.and.resolveTo(true);
    api.language.and.resolveTo(lang);
    alerts = [];
    toasts = [];
    TestBed.configureTestingModule({
      imports: [NotificationSettingsPage],
      providers: [
        provideRouter([]),
        { provide: NotificationPreferencesService, useValue: api },
        {
          provide: AlertController,
          useValue: {
            create: (options: AlertOptions) => {
              alerts.push(options);
              return Promise.resolve({ present: () => Promise.resolve() });
            },
          },
        },
        {
          provide: ToastController,
          useValue: {
            create: (options: { message: string }) => {
              toasts.push(options);
              return Promise.resolve({ present: () => Promise.resolve() });
            },
          },
        },
      ],
    });
    const fixture = TestBed.createComponent(NotificationSettingsPage);
    fixture.detectChanges();
    await new Promise((resolve) => setTimeout(resolve));
    fixture.detectChanges();
    return fixture;
  }

  const text = (f: ComponentFixture<NotificationSettingsPage>): string =>
    ((f.nativeElement as HTMLElement).textContent ?? '').replace(/\s+/g, ' ');
  const cell = (f: ComponentFixture<NotificationSettingsPage>, category: string, channel: string) =>
    f.componentInstance.rows().find((r) => r.category === category && r.channel === channel)!;
  const button = (alert: AlertOptions, label: string) => alert.buttons.find((b) => b.text === label)!;

  it('elige español con es, es-US o es-MX y si no inglés', () => {
    expect(resolveLang('es-MX')).toBe('es');
    expect(resolveLang('es')).toBe('es');
    expect(resolveLang('en-US')).toBe('en');
    expect(resolveLang(null)).toBe('en');
    expect(noticeText('officeTitle', 'es')).toBe('Avisos de tu oficina de impuestos');
    expect(noticeText('promotionsTitle', 'en')).toBe('Promotions and offers');
  });

  it('muestra las dos categorías con Push e In-App como las devuelve la API', async () => {
    const f = await mount();

    expect(text(f)).toContain('Updates from your tax office');
    expect(text(f)).toContain('Promotions and offers');
    expect(f.componentInstance.groups().map((g) => g.cells.map((c) => c.channel))).toEqual([
      ['Push', 'InApp'],
      ['Push', 'InApp'],
    ]);
    expect(text(f)).not.toContain('Billing');
  });

  it('apagar un aviso lo guarda al momento y si falla vuelve atrás', async () => {
    const f = await mount();
    await f.componentInstance.toggle(cell(f, 'OfficeUpdates', 'InApp'));
    expect(api.set).toHaveBeenCalledWith('OfficeUpdates', 'InApp', false);
    expect(cell(f, 'OfficeUpdates', 'InApp').enabled).toBeFalse();

    api.set.and.rejectWith(new Error('boom'));
    await f.componentInstance.toggle(cell(f, 'OfficeUpdates', 'Push'));
    expect(cell(f, 'OfficeUpdates', 'Push').enabled).toBeTrue();
    expect(toasts[0].message).toBe("We couldn't save that change. Try again.");
  });

  it('encender Push de promociones pide consentimiento y «Not now» no guarda', async () => {
    const f = await mount();
    await f.componentInstance.toggle(cell(f, 'Promotions', 'Push'));

    expect(alerts[0].header).toBe('Get promotions from your tax office?');
    await button(alerts[0], 'Not now').handler?.();
    expect(api.set).not.toHaveBeenCalled();
    expect(cell(f, 'Promotions', 'Push').enabled).toBeFalse();
  });

  it('«Allow» pide el permiso del teléfono y guarda; si lo niega queda apagado con aviso', async () => {
    const f = await mount();
    await f.componentInstance.toggle(cell(f, 'Promotions', 'Push'));
    await button(alerts[0], 'Allow').handler?.();
    expect(api.ensurePushPermission).toHaveBeenCalled();
    expect(api.set).toHaveBeenCalledWith('Promotions', 'Push', true);

    api.set.calls.reset();
    api.ensurePushPermission.and.resolveTo(false);
    await f.componentInstance.toggle(cell(f, 'Promotions', 'Push'));
    expect(api.set).toHaveBeenCalledWith('Promotions', 'Push', false);
    await f.componentInstance.toggle(cell(f, 'Promotions', 'Push'));
    await button(alerts[1], 'Allow').handler?.();
    f.detectChanges();
    expect(cell(f, 'Promotions', 'Push').enabled).toBeFalse();
    expect(text(f)).toContain('Notifications are blocked in your phone settings.');
  });

  it('pinta en español con el idioma de la app', async () => {
    const f = await mount('es');

    expect(text(f)).toContain('Avisos de tu oficina de impuestos');
    expect(text(f)).toContain('Promociones y ofertas');
    expect(text(f)).toContain('Notificaciones en este dispositivo');
  });

  it('con In-App disponible muestra sus interruptores en las dos categorías; sin él, solo Push', async () => {
    const on = await mount();
    expect(text(on)).toContain('In-app messages');
    expect(on.componentInstance.groups().map((g) => g.cells.filter((c) => c.channel === 'InApp').length)).toEqual([1, 1]);

    TestBed.resetTestingModule();
    const off = await mount('en', ROWS.map((r) => (r.channel === 'InApp' ? { ...r, available: false } : r)));
    expect(off.componentInstance.groups().map((g) => g.cells.map((c) => c.channel))).toEqual([['Push'], ['Push']]);
    expect(text(off)).not.toContain('In-app messages');
  });
});
