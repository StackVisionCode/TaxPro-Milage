import { HttpErrorResponse } from '@angular/common/http';

import { setAppLanguage } from '../i18n/app-messages';
import {
  ApplicationAccessStore,
  captureBlockedMessage,
  graceBannerMessage,
  IApplicationAccess,
  mobileAccessRejection,
  sessionExpiryNotice,
} from './application-access';

const access = (state: IApplicationAccess['state'], graceEndsAtUtc: string | null = null): IApplicationAccess => ({
  application: 'client_mobile',
  state,
  graceEndsAtUtc,
  alternativeApplication: null,
});

describe('ApplicationAccess', () => {
  beforeEach(() => setAppLanguage('en'));

  it('shows the grace banner only while the office is in grace', () => {
    expect(graceBannerMessage(access('Grace', '2026-12-30T10:00:00Z'))).toBe(
      'Your tax office is ending mobile app access on December 30, 2026. You can still sync trips you already recorded.'
    );
    expect(graceBannerMessage(access('Allowed'))).toBeNull();
    expect(graceBannerMessage(null)).toBeNull();
  });

  it('blocks new trips in grace and after the access ended', () => {
    expect(captureBlockedMessage(access('Grace', '2026-12-30T10:00:00Z'))).toBe(
      "You can't start new trips in the app. Trips you already recorded will sync until December 30, 2026."
    );
    expect(captureBlockedMessage(access('NotIncluded'))).toBe(
      'Mobile app access ended for your tax office. Trips saved on this phone are kept.'
    );
    expect(captureBlockedMessage(access('Allowed'))).toBeNull();
    expect(captureBlockedMessage(null)).toBeNull();
  });

  it('reads the Mobile commercial rejection with its state', () => {
    const rejected = new HttpErrorResponse({
      status: 403,
      error: {
        code: 'Mobile.ApplicationAccessNotIncluded',
        params: { application: 'client_mobile', state: 'Grace', graceEndsAtUtc: '2026-12-30T10:00:00Z' },
      },
    });
    expect(mobileAccessRejection(rejected)).toEqual({ state: 'Grace', graceEndsAtUtc: '2026-12-30T10:00:00Z' });
    const ended = new HttpErrorResponse({
      status: 403,
      error: { code: 'Mobile.ApplicationAccessNotIncluded', extensions: { params: { state: 'NotIncluded' } } },
    });
    expect(mobileAccessRejection(ended)).toEqual({ state: 'NotIncluded', graceEndsAtUtc: null });
    expect(mobileAccessRejection(new HttpErrorResponse({ status: 403, error: { code: 'Authz.Denied' } }))).toBeNull();
    expect(mobileAccessRejection(new HttpErrorResponse({ status: 0 }))).toBeNull();
  });

  it('warns a few days before the 90-day session limit', () => {
    const now = new Date('2026-11-30T10:00:00Z');
    expect(sessionExpiryNotice('2026-12-05T10:00:00Z', now)).toBe(
      "For your security, you'll need to sign in again on December 5, 2026."
    );
    expect(sessionExpiryNotice('2026-12-20T10:00:00Z', now)).toBeNull();
    expect(sessionExpiryNotice('2026-11-29T10:00:00Z', now)).toBeNull();
    expect(sessionExpiryNotice(null, now)).toBeNull();
  });

  it('keeps the access of the current session', () => {
    const store = new ApplicationAccessStore();
    expect(store.captureBlockedMessage()).toBeNull();
    store.set(access('Grace', '2026-12-30T10:00:00Z'));
    expect(store.access$.value?.state).toBe('Grace');
    expect(store.captureBlockedMessage()).toContain("can't start new trips");
    store.clear();
    expect(store.access$.value).toBeNull();
  });
});
