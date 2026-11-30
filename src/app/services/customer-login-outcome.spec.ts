import { HttpErrorResponse } from '@angular/common/http';
import { setAppLanguage } from '../i18n/app-messages';
import { ICustomerLoginResponse, ICustomerTenantOption } from '../models/customer-login.interface';
import {
  applicationAccessNotice,
  interpretLoginResponse,
  isOfficeSelectable,
  loginErrorMessage,
  MfaSetupRequiredError,
  officeStatusLabel,
  unavailableOfficeNotice,
} from './customer-login-outcome';

const base: ICustomerLoginResponse = {
  requiresTenantSelection: false,
  offices: [],
  mfaSetupRequired: false,
  takeoverRequired: false,
};

const apiError = (status: number, code: string, retryAfterSeconds?: number) =>
  new HttpErrorResponse({ status, error: { code, message: 'server text', retryAfterSeconds } });

describe('interpretLoginResponse', () => {
  it('asks to choose an office when Auth returns the selector', () => {
    const office = { tenantId: 't1', name: 'Acme', subdomain: 'acme', mfaRequired: false };

    const outcome = interpretLoginResponse({
      ...base,
      requiresTenantSelection: true,
      discoverySessionRef: 'ref',
      offices: [office],
    });

    expect(outcome).toEqual({ kind: 'selectOffice', reference: 'ref', offices: [office] });
  });

  // Auth solo da un token para configurar MFA: la app no puede usarlo, así que no se guarda ni se toma otra sesión.
  it('stops before the takeover when the office still requires setting up MFA', () => {
    const outcome = interpretLoginResponse({
      ...base,
      mfaSetupRequired: true,
      takeoverRequired: true,
      takeoverTicket: 'ticket',
    });

    expect(outcome).toEqual({ kind: 'mfaSetupRequired' });
  });

  it('stops when the session only allows setting up MFA', () => {
    const outcome = interpretLoginResponse({ ...base, mfaSetupRequired: true, accessToken: 'a', refreshToken: 'r' });

    expect(outcome).toEqual({ kind: 'mfaSetupRequired' });
  });

  // Token restringido de cambio obligatorio: no se abre sesión ni se toma la otra; el cambio va al portal.
  it('sends the password change to the office portal instead of opening a session', () => {
    const portalUrl = 'https://acme.taxoffix.io/portal/client/auth/login';

    const outcome = interpretLoginResponse({
      ...base,
      passwordChangeRequired: true,
      portalUrl,
      accessToken: 'a',
      refreshToken: 'r',
    });

    expect(outcome).toEqual({ kind: 'passwordChangeRequired', portalUrl, accessToken: 'a' });
  });

  it('does not take over the other session when a password change is required', () => {
    const outcome = interpretLoginResponse({
      ...base,
      passwordChangeRequired: true,
      portalUrl: null,
      takeoverRequired: true,
      takeoverTicket: 'ticket',
    });

    expect(outcome).toEqual({ kind: 'passwordChangeRequired', portalUrl: null, accessToken: undefined });
  });

  it('asks to confirm the takeover of the other app session', () => {
    const outcome = interpretLoginResponse({ ...base, takeoverRequired: true, takeoverTicket: 'ticket' });

    expect(outcome).toEqual({ kind: 'takeover', ticket: 'ticket' });
  });

  it('returns the session tokens', () => {
    const outcome = interpretLoginResponse({ ...base, accessToken: 'a', refreshToken: 'r' });

    expect(outcome).toEqual({ kind: 'session', accessToken: 'a', refreshToken: 'r' });
  });

  it('treats a response without tokens as invalid', () => {
    expect(interpretLoginResponse(base)).toEqual({ kind: 'invalid' });
  });
});

describe('loginErrorMessage', () => {
  beforeEach(() => setAppLanguage('es'));
  afterEach(() => setAppLanguage('en'));

  it('tells how many minutes to wait after too many attempts, rounding up', () => {
    const message = loginErrorMessage(apiError(429, 'Auth.LockedOut', 241), 'fallback');

    expect(message).toBe('Demasiados intentos. Intenta de nuevo en 5 minutos.');
  });

  it('uses the singular for one minute', () => {
    expect(loginErrorMessage(apiError(429, 'Auth.LockedOut', 30), 'fallback')).toBe(
      'Demasiados intentos. Intenta de nuevo en 1 minuto.'
    );
  });

  it('sends the client to the web portal to set up MFA', () => {
    expect(loginErrorMessage(new MfaSetupRequiredError(), 'fallback')).toContain('portal web');
  });

  it('names wrong credentials without saying which one failed', () => {
    expect(loginErrorMessage(apiError(401, 'Auth.Invalid'), 'fallback')).toBe('Correo o contraseña incorrectos.');
  });

  it('explains an expired sign-in so the client starts again', () => {
    expect(loginErrorMessage(apiError(401, 'Auth.HandoffInvalid'), 'fallback')).toContain('Vuelve a ingresar');
  });

  it('explains an expired session takeover', () => {
    expect(loginErrorMessage(apiError(401, 'Auth.TakeoverInvalid'), 'fallback')).toContain('Vuelve a iniciar sesión');
  });

  it('names a wrong MFA code', () => {
    expect(loginErrorMessage(apiError(401, 'Auth.MfaInvalid'), 'fallback')).toBe('El código es incorrecto o venció.');
  });

  it('falls back when the code is unknown or there is no connection', () => {
    expect(loginErrorMessage(apiError(500, 'Something.Else'), 'fallback')).toBe('fallback');
    expect(loginErrorMessage(new HttpErrorResponse({ status: 0 }), 'fallback')).toBe(
      'No hay conexión con el servidor. Revisa tu internet.'
    );
  });
});

const office = (extra: Partial<ICustomerTenantOption> = {}): ICustomerTenantOption => ({
  tenantId: 't1',
  name: 'Acme',
  subdomain: 'acme',
  mfaRequired: false,
  ...extra,
});

const accessError = (code: string, params?: Record<string, unknown>) =>
  new HttpErrorResponse({ status: 403, error: { code, message: 'server text', params } });

describe('office availability', () => {
  beforeEach(() => setAppLanguage('en'));

  it('lets the client choose available and grace offices; an older backend counts as available', () => {
    expect(isOfficeSelectable(office())).toBeTrue();
    expect(isOfficeSelectable(office({ availability: 'Available' }))).toBeTrue();
    expect(isOfficeSelectable(office({ availability: 'Grace', graceEndsAtUtc: '2026-12-30T10:00:00Z' }))).toBeTrue();
    expect(isOfficeSelectable(office({ availability: 'ApplicationNotIncluded' }))).toBeFalse();
    expect(isOfficeSelectable(office({ availability: 'OfficePaused' }))).toBeFalse();
  });

  it('labels each office by its availability', () => {
    expect(officeStatusLabel(office({ availability: 'Available' }))).toBeNull();
    expect(officeStatusLabel(office({ availability: 'Grace', graceEndsAtUtc: '2026-12-30T10:00:00Z' }))).toBe(
      'Mobile app access ends on December 30, 2026'
    );
    expect(officeStatusLabel(office({ availability: 'ApplicationNotIncluded' }))).toBe('Not available in the app');
    expect(officeStatusLabel(office({ availability: 'OfficePaused' }))).toBe('Services paused');
  });

  it('explains why a disabled office cannot be opened', () => {
    expect(
      unavailableOfficeNotice(office({ availability: 'ApplicationNotIncluded', alternativeApplication: 'client_portal' }))
    ).toEqual({
      title: 'Mobile app not available',
      message:
        "Your tax office doesn't offer the mobile app right now. You can keep using the client web portal.",
      portalAction: true,
    });
    expect(unavailableOfficeNotice(office({ availability: 'ApplicationNotIncluded' }))).toEqual({
      title: 'Mobile app not available',
      message: "Your tax office doesn't offer the mobile app right now. Contact your tax office if you need help.",
      portalAction: false,
    });
    expect(unavailableOfficeNotice(office({ availability: 'OfficePaused' })).message).toBe(
      "Your tax office's services are paused right now. Contact your tax office."
    );
  });
});

describe('application access errors', () => {
  beforeEach(() => setAppLanguage('en'));
  afterEach(() => setAppLanguage('en'));

  it('offers the client portal when the app is not included but the portal is', () => {
    const error = accessError('Auth.ApplicationAccessNotIncluded', {
      application: 'client_mobile',
      alternativeApplication: 'client_portal',
    });
    expect(loginErrorMessage(error, 'fallback')).toBe(
      "Your tax office doesn't offer the mobile app right now. You can keep using the client web portal."
    );
    expect(applicationAccessNotice(error)?.portalAction).toBeTrue();
  });

  it('asks to contact the office when there is no alternative', () => {
    const error = accessError('Auth.ApplicationAccessNotIncluded', { application: 'client_mobile' });
    expect(loginErrorMessage(error, 'fallback')).toContain('Contact your tax office');
    expect(applicationAccessNotice(error)?.portalAction).toBeFalse();
  });

  it('reads the alternative from the ProblemDetails extensions too', () => {
    const error = new HttpErrorResponse({
      status: 403,
      error: {
        code: 'Auth.ApplicationAccessNotIncluded',
        extensions: { params: { alternativeApplication: 'client_portal' } },
      },
    });
    expect(applicationAccessNotice(error)?.portalAction).toBeTrue();
  });

  it('says the office services are paused instead of a credentials error', () => {
    const error = accessError('Auth.SubscriptionInactive');
    expect(loginErrorMessage(error, 'fallback')).toBe(
      "Your tax office's services are paused right now. Contact your tax office."
    );
    expect(applicationAccessNotice(error)?.portalAction).toBeFalse();
  });

  it('shows the commercial message in Spanish', () => {
    setAppLanguage('es');
    expect(loginErrorMessage(accessError('Auth.ApplicationAccessNotIncluded'), 'fallback')).toBe(
      'Tu oficina no ofrece la app móvil en este momento. Comunícate con tu oficina si necesitas ayuda.'
    );
  });

  it('is not a commercial case for other errors', () => {
    expect(applicationAccessNotice(accessError('Auth.Invalid'))).toBeNull();
    expect(applicationAccessNotice(new Error('boom'))).toBeNull();
  });

  it('translates the existing sign-in messages', () => {
    expect(loginErrorMessage(accessError('Auth.Invalid'), 'fallback')).toBe('Incorrect email or password.');
  });
});
