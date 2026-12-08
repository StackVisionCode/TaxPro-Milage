import { TestBed } from '@angular/core/testing';
import { HttpErrorResponse } from '@angular/common/http';
import { Router } from '@angular/router';
import { ToastController } from '@ionic/angular';

import { setAppLanguage } from '../i18n/app-messages';
import { CustomerSessionRefreshService } from './customer-session-refresh.service';
import { CustomerTokenService } from './customer-token.service';
import { MobileTrackingPlatform } from './mobile-tracking-platform.service';
import {
  forgotPasswordUrl,
  isTransientRefreshFailure,
  noConnectionMessage,
  portalLoginUrl,
  quickSignInOffMessage,
  QuickSignInDisabledError,
  refreshRejectionReason,
  renewQuickSignIn,
  sessionEndMessage,
} from './session-end';
import { SessionEndService } from './session-end.service';

describe('SessionEnd', () => {
  const rejected = (error: unknown) => new HttpErrorResponse({ status: 401, error });
  const forbidden = (error: unknown) => new HttpErrorResponse({ status: 403, error });

  beforeEach(() => setAppLanguage('en'));
  afterEach(() => setAppLanguage('en'));

  describe('refresh rejection reason', () => {
    it('reads the reason from the ProblemDetails body', () => {
      expect(refreshRejectionReason(rejected({ reason: 'password_change' }))).toBe('password_change');
      expect(refreshRejectionReason(rejected({ reason: 'ADMIN_REVOKE' }))).toBe('admin_revoke');
      expect(refreshRejectionReason(rejected({ extensions: { reason: 'mfa_reset_by_office' } }))).toBe(
        'mfa_reset_by_office'
      );
      expect(refreshRejectionReason(rejected('{"reason":"password_change"}'))).toBe('password_change');
    });

    it('falls back to generic for unknown or missing reasons', () => {
      expect(refreshRejectionReason(rejected({ reason: 'account_secured' }))).toBe('generic');
      expect(refreshRejectionReason(rejected({ reason: 42 }))).toBe('generic');
      expect(refreshRejectionReason(rejected({ reason: 'constructor' }))).toBe('generic');
      expect(refreshRejectionReason(rejected(null))).toBe('generic');
      expect(refreshRejectionReason(rejected('not json'))).toBe('generic');
      expect(refreshRejectionReason(new Error('boom'))).toBe('generic');
    });

    it('uses the copy of each reason', () => {
      expect(sessionEndMessage('password_change')).toBe('Your password was changed. Sign in with your new password.');
      expect(sessionEndMessage('admin_revoke')).toBe('You were signed out. Sign in again to continue.');
      expect(sessionEndMessage('mfa_reset_by_office')).toBe(
        'Your two-step verification was reset. Sign in again to continue.'
      );
      expect(sessionEndMessage('generic')).toBe('You were signed out. Sign in again to continue.');
    });

    it('explains a session closed because the office lost the mobile app', () => {
      expect(refreshRejectionReason(rejected({ reason: 'application_access_removed' }))).toBe(
        'application_access_removed'
      );
      expect(
        refreshRejectionReason(
          forbidden({ code: 'Auth.ApplicationAccessNotIncluded', reason: 'application_not_included' })
        )
      ).toBe('application_access_removed');
      expect(sessionEndMessage('application_access_removed')).toBe(
        'Mobile app access ended for your tax office. Trips saved on this phone are kept.'
      );
    });

    it('explains a paused office and the 90-day session limit', () => {
      expect(refreshRejectionReason(forbidden({ code: 'Auth.SubscriptionInactive' }))).toBe('office_paused');
      expect(sessionEndMessage('office_paused')).toBe(
        "Your tax office's services are paused right now. Contact your tax office."
      );
      expect(refreshRejectionReason(rejected({ code: 'Auth.SessionExpired' }))).toBe('absolute_lifetime');
      expect(sessionEndMessage('absolute_lifetime')).toContain('90 days');
    });

    it('shows the session messages in Spanish', () => {
      setAppLanguage('es');
      expect(sessionEndMessage('password_change')).toBe(
        'Se cambió tu contraseña. Inicia sesión con tu nueva contraseña.'
      );
      expect(sessionEndMessage('application_access_removed')).toBe(
        'Tu oficina dejó de ofrecer la app móvil. Los viajes guardados en este teléfono se conservan.'
      );
    });
  });

  it('treats no response, timeouts and server outages as connection failures', () => {
    expect(isTransientRefreshFailure(new HttpErrorResponse({ status: 0 }))).toBeTrue();
    expect(isTransientRefreshFailure(new HttpErrorResponse({ status: 504 }))).toBeTrue();
    const timeout = new Error('Timeout has occurred');
    timeout.name = 'TimeoutError';
    expect(isTransientRefreshFailure(timeout)).toBeTrue();
    expect(isTransientRefreshFailure(rejected({ reason: 'password_change' }))).toBeFalse();
    expect(isTransientRefreshFailure(new Error('boom'))).toBeFalse();
  });

  describe('forgot password url', () => {
    it('opens the forgot page of the office portal', () => {
      expect(forgotPasswordUrl('acme', 'https://api.taxoffix.io')).toBe(
        'https://acme.taxoffix.io/portal/client/auth/forgot-password'
      );
    });

    it('opens the central client login without an office', () => {
      expect(forgotPasswordUrl(null, 'https://api.taxoffix.io')).toBe('https://app.taxoffix.io/client');
      expect(forgotPasswordUrl('evil.com/x', 'https://api.taxoffix.io')).toBe('https://app.taxoffix.io/client');
    });
  });

  describe('portal login url', () => {
    it('opens the login of the office portal', () => {
      expect(portalLoginUrl('acme', 'https://api.taxoffix.io')).toBe('https://acme.taxoffix.io/portal/client/auth/login');
    });

    it('opens the central client login without an office', () => {
      expect(portalLoginUrl(undefined, 'https://api.taxoffix.io')).toBe('https://app.taxoffix.io/client');
      expect(portalLoginUrl('evil.com/x', 'https://api.taxoffix.io')).toBe('https://app.taxoffix.io/client');
    });
  });

  describe('quick sign-in renewal', () => {
    it('forgets the saved credentials when the server rejects the refresh', async () => {
      const forget = jasmine.createSpy('forget').and.resolveTo();
      const renewal = renewQuickSignIn(() => Promise.reject(rejected({ reason: 'password_change' })), forget);
      await expectAsync(renewal).toBeRejectedWith(jasmine.any(QuickSignInDisabledError));
      await expectAsync(renewal).toBeRejectedWithError(quickSignInOffMessage());
      expect(forget).toHaveBeenCalled();
    });

    it('keeps the saved credentials when there is no connection', async () => {
      const forget = jasmine.createSpy('forget').and.resolveTo();
      const renewal = renewQuickSignIn(() => Promise.reject(new HttpErrorResponse({ status: 0 })), forget);
      await expectAsync(renewal).toBeRejectedWithError(noConnectionMessage());
      expect(forget).not.toHaveBeenCalled();
    });

    it('keeps the saved credentials when the server asks to wait', async () => {
      const forget = jasmine.createSpy('forget').and.resolveTo();
      await expectAsync(
        renewQuickSignIn(() => Promise.reject(new HttpErrorResponse({ status: 429 })), forget)
      ).toBeRejected();
      expect(forget).not.toHaveBeenCalled();
    });

    it('returns the new tokens when the refresh works', async () => {
      const forget = jasmine.createSpy('forget');
      await expectAsync(renewQuickSignIn(() => Promise.resolve('tokens'), forget)).toBeResolvedTo('tokens');
      expect(forget).not.toHaveBeenCalled();
    });
  });

  it('remembers the chosen office for "Forgot password?"', () => {
    TestBed.configureTestingModule({
      providers: [
        { provide: CustomerTokenService, useValue: {} },
        { provide: CustomerSessionRefreshService, useValue: {} },
        { provide: Router, useValue: {} },
        { provide: ToastController, useValue: {} },
        { provide: MobileTrackingPlatform, useValue: {} },
      ],
    });
    const service = TestBed.inject(SessionEndService);
    service.rememberOffice('acme');
    expect(service.forgotPasswordUrl()).toContain('://acme.');
    expect(service.forgotPasswordUrl()).toContain('/portal/client/auth/forgot-password');
    expect(service.portalLoginUrl()).toContain('://acme.');
    expect(service.portalLoginUrl()).toContain('/portal/client/auth/login');
  });

  it('keeps the trips account and the portal option when the app access ends', () => {
    const removeTokens = jasmine.createSpy('removeTokens');
    const navigate = jasmine.createSpy('navigate').and.resolveTo(true);
    TestBed.configureTestingModule({
      providers: [
        {
          provide: CustomerTokenService,
          useValue: {
            removeTokens,
            decodeToken: () => ({
              tenant_id: 'office-a',
              customer_id: 'customer-a',
              sub: 'user-a',
              actor_type: 'CustomerPortal',
            }),
          },
        },
        { provide: CustomerSessionRefreshService, useValue: {} },
        { provide: Router, useValue: { navigate } },
        { provide: ToastController, useValue: {} },
        { provide: MobileTrackingPlatform, useValue: {} },
      ],
    });
    const service = TestBed.inject(SessionEndService);
    service.handleRefreshFailure(
      forbidden({
        code: 'Auth.ApplicationAccessNotIncluded',
        params: { application: 'client_mobile', alternativeApplication: 'client_portal' },
      })
    );
    expect(removeTokens).toHaveBeenCalled();
    expect(navigate).toHaveBeenCalledWith(['/login']);
    expect(service.takeNotice()).toBe(
      'Mobile app access ended for your tax office. Trips saved on this phone are kept.'
    );
    expect(service.takeEndedAccess()).toEqual({ scope: 'office-a:customer-a:user-a', portal: true });
    expect(service.takeEndedAccess()).toBeNull();
  });
});
