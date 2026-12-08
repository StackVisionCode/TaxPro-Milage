import { pushRequestPath } from './notification-catalog';

describe('pushRequestPath', () => {
  it('la solicitud de documento abre su pantalla de subida', () => {
    expect(pushRequestPath({ resourceType: 'client_request', resourceId: 'abc-1' })).toBe('/portal/requests/abc-1');
  });

  it('el formulario abre su asistente', () => {
    expect(pushRequestPath({ resourceType: 'form_request', resourceId: 'f-1' })).toBe('/portal/requests/forms/f-1');
  });

  it('un id con forma rara abre la lista, nunca otra ruta', () => {
    expect(pushRequestPath({ resourceType: 'client_request', resourceId: '../../login?x=1' })).toBe('/portal/requests');
    expect(pushRequestPath({ resourceType: 'client_request' })).toBe('/portal/requests');
  });

  it('los demás avisos siguen su camino', () => {
    expect(pushRequestPath({ section: 'chat' })).toBeNull();
    expect(pushRequestPath({ resourceType: 'meeting', resourceId: 'm-1' })).toBeNull();
  });
});
