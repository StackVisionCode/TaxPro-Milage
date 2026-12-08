import { BehaviorSubject } from 'rxjs';

import { BiometricCredentials, BiometricSessionCopy } from './biometric-session';

describe('BiometricSessionCopy', () => {
  let saved: BiometricCredentials | null;
  let enabled: boolean;
  let token: BehaviorSubject<string | null>;
  const session = { refreshToken: 'refresh-1', email: 'client@office.com', sessionExpiresAtUtc: '2027-03-01T00:00:00Z' };
  let copy: BiometricSessionCopy;
  const vault = {
    get: async () => saved,
    set: async (value: BiometricCredentials) => void (saved = value),
  };

  beforeEach(() => {
    enabled = true;
    saved = { username: 'Client@Office.com', password: JSON.stringify({ accessToken: 'old', refreshToken: 'old' }) };
    token = new BehaviorSubject<string | null>(null);
    copy = new BiometricSessionCopy(vault, () => enabled);
    copy.follow(token, () => session);
  });

  it('keeps the copy up to date after every renewal', async () => {
    token.next('access-1');
    session.refreshToken = 'refresh-2';
    token.next('access-2');
    await copy.settled();
    expect(JSON.parse(saved!.password)).toEqual({
      accessToken: 'access-2',
      refreshToken: 'refresh-2',
      sessionExpiresAtUtc: '2027-03-01T00:00:00Z',
    });
  });

  it('does not create a copy when quick sign-in is off, nor replace the one of another account', async () => {
    const before = saved!.password;
    enabled = false;
    token.next('access-1');
    enabled = true;
    saved = { ...saved!, username: 'other@office.com' };
    token.next('access-2');
    token.next(null);
    await copy.settled();
    expect(saved!.password).toBe(before);
  });
});
