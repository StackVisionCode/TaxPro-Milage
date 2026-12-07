import { campaignPushRoute } from './campaign-push-route';

describe('campaignPushRoute', () => {
  it('el aviso In-App (/n/open) abre la bandeja de la app', () => {
    expect(campaignPushRoute('/n/open?ev=0b5e0f3c-1d2e-4f00-9a1b-2c3d4e5f6a7b')).toEqual({
      path: '/communication',
      queryParams: { section: 'notifications' },
    });
  });

  it('la portada del portal (/client/...) abre la portada de la app', () => {
    expect(campaignPushRoute('/client/dashboard')).toEqual({ path: '/tabs/dashboard', queryParams: {} });
  });

  it('nunca sigue enlaces externos ni rutas fuera de la lista', () => {
    for (const actionPath of [
      'https://evil.test/client/dashboard',
      '//evil.test/client/dashboard',
      'javascript:alert(1)',
      '/admin',
      '/n/openx',
      '',
      undefined,
      42,
    ])
      expect(campaignPushRoute(actionPath)).toBeNull();
  });
});
