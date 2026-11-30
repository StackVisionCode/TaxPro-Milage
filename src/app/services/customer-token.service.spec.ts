import { TestBed } from '@angular/core/testing';

import { CustomerTokenService } from './customer-token.service';
import { SecureSessionStore } from './secure-session-store';

describe('CustomerTokenService', () => {
  let saved: string | null;
  let secure: { isAvailable: () => boolean; read: jasmine.Spy; write: jasmine.Spy; remove: jasmine.Spy };

  function setup(native: boolean): CustomerTokenService {
    secure = {
      isAvailable: () => native,
      read: jasmine.createSpy('read').and.callFake(async () => saved),
      write: jasmine.createSpy('write').and.callFake(async (value: string) => {
        saved = value;
      }),
      remove: jasmine.createSpy('remove').and.callFake(async () => {
        saved = null;
      }),
    };
    TestBed.configureTestingModule({ providers: [{ provide: SecureSessionStore, useValue: secure }] });
    return TestBed.inject(CustomerTokenService);
  }

  beforeEach(() => {
    saved = null;
    localStorage.clear();
  });
  afterEach(() => localStorage.clear());

  it('keeps the tokens in the secure store on the phone, never in localStorage', async () => {
    const service = setup(true);
    service.setTokens('access', 'refresh', '2027-02-28T10:00:00Z');
    await service.persisted();
    expect(localStorage.getItem('customer_auth_token')).toBeNull();
    expect(localStorage.getItem('customer_refresh_token')).toBeNull();
    expect(JSON.parse(saved!)).toEqual({
      accessToken: 'access',
      refreshToken: 'refresh',
      sessionExpiresAtUtc: '2027-02-28T10:00:00Z',
    });
    expect(service.token).toBe('access');
    expect(service.refreshToken).toBe('refresh');
    expect(service.sessionExpiresAtUtc).toBe('2027-02-28T10:00:00Z');
  });

  it('restores the session from the secure store when the app starts', async () => {
    const service = setup(true);
    saved = JSON.stringify({ accessToken: 'a', refreshToken: 'r', sessionExpiresAtUtc: null });
    expect(service.token).toBeNull();
    await service.restore();
    expect(service.token).toBe('a');
    expect(service.refreshToken).toBe('r');
  });

  it('moves the tokens an older version left in localStorage into the secure store', async () => {
    localStorage.setItem('customer_auth_token', 'old-access');
    localStorage.setItem('customer_refresh_token', 'old-refresh');
    const service = setup(true);
    await service.restore();
    await service.persisted();
    expect(service.token).toBe('old-access');
    expect(localStorage.getItem('customer_auth_token')).toBeNull();
    expect(localStorage.getItem('customer_refresh_token')).toBeNull();
    expect(JSON.parse(saved!).refreshToken).toBe('old-refresh');
  });

  it('erases the secure copy on sign out', async () => {
    const service = setup(true);
    service.setTokens('access', 'refresh', '2027-02-28T10:00:00Z');
    service.removeTokens();
    await service.persisted();
    expect(secure.remove).toHaveBeenCalled();
    expect(saved).toBeNull();
    expect(service.token).toBeNull();
    expect(service.refreshToken).toBeNull();
    expect(service.sessionExpiresAtUtc).toBeNull();
  });

  it('keeps using localStorage in the browser', async () => {
    const service = setup(false);
    service.setTokens('access', 'refresh');
    await service.persisted();
    expect(localStorage.getItem('customer_auth_token')).toBe('access');
    expect(service.refreshToken).toBe('refresh');
    expect(secure.write).not.toHaveBeenCalled();
  });
});
