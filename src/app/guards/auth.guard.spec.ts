import { HttpErrorResponse } from '@angular/common/http';
import { TestBed } from '@angular/core/testing';
import { ActivatedRouteSnapshot, Router, RouterStateSnapshot, UrlTree } from '@angular/router';
import { of, throwError } from 'rxjs';

import { CustomerSessionRefreshService } from '../services/customer-session-refresh.service';
import { CustomerTokenService } from '../services/customer-token.service';
import { SessionEndService } from '../services/session-end.service';
import { authGuard, noAuthGuard } from './auth.guard';

describe('session guards', () => {
  const now = Math.floor(Date.now() / 1000);
  let tokens: { token: string | null; refreshToken: string | null; decodeToken: () => { exp: number } | null };
  let refresh: jasmine.Spy;
  let handleFailure: jasmine.Spy;

  const run = async (guard: typeof authGuard): Promise<true | string> => {
    const result = await TestBed.runInInjectionContext(
      () => guard({} as ActivatedRouteSnapshot, { url: '/tabs/tracking' } as RouterStateSnapshot) as Promise<true | UrlTree>
    );
    return result === true ? true : result.toString();
  };
  const session = (exp: number, refreshToken: string | null = 'refresh') =>
    Object.assign(tokens, { token: 'access', refreshToken, decodeToken: () => ({ exp }) });

  beforeEach(() => {
    tokens = { token: null, refreshToken: null, decodeToken: () => null };
    refresh = jasmine.createSpy('refreshAccessToken').and.returnValue(of('new-access'));
    handleFailure = jasmine.createSpy('handleRefreshFailure');
    TestBed.configureTestingModule({
      providers: [
        { provide: CustomerTokenService, useValue: tokens },
        { provide: CustomerSessionRefreshService, useValue: { refreshAccessToken: refresh } },
        { provide: SessionEndService, useValue: { handleRefreshFailure: handleFailure } },
      ],
    });
    TestBed.inject(Router);
  });

  it('renews the session when only the short access token expired', async () => {
    session(now - 60);
    expect(await run(authGuard)).toBeTrue();
    expect(refresh).toHaveBeenCalled();
    expect(await run(noAuthGuard)).toBe('/tabs/dashboard');
  });

  it('opens without connection, so a trip can be recorded', async () => {
    session(now - 60);
    refresh.and.returnValue(throwError(() => new HttpErrorResponse({ status: 0 })));
    expect(await run(authGuard)).toBeTrue();
    expect(handleFailure).toHaveBeenCalled();
  });

  it('goes to the login when the server ended the session or there is none', async () => {
    expect(await run(authGuard)).toBe('/login?returnUrl=%2Ftabs%2Ftracking');
    expect(await run(noAuthGuard)).toBeTrue();
    session(now - 60);
    refresh.and.returnValue(throwError(() => new HttpErrorResponse({ status: 401 })));
    expect(await run(authGuard)).toContain('/login');
    expect(handleFailure).toHaveBeenCalled();
    session(now - 60, null);
    expect(await run(authGuard)).toContain('/login');
  });

  it('does not renew a valid access token', async () => {
    session(now + 600);
    expect(await run(authGuard)).toBeTrue();
    expect(refresh).not.toHaveBeenCalled();
  });
});
