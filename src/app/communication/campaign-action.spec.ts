import { AppNotice } from './communication.model';
import { campaignActionButton } from './campaign-action';

const notice = (overrides: Partial<AppNotice> = {}): AppNotice => ({
  id: 'n-1',
  kind: 'campaign.office_update',
  title: 'Tax season is here',
  body: 'Send us your W-2.',
  createdAtUtc: '2026-11-29T15:00:00Z',
  readAtUtc: null,
  resourceType: null,
  resourceId: null,
  resourceContext: {},
  metadata: {},
  ...overrides,
});

describe('campaignActionButton', () => {
  it('Messages abre el chat de la app con su texto en inglés y en español', () => {
    const entry = notice({ resourceContext: { campaignAction: 'Messages' } });

    expect(campaignActionButton(entry, 'en')).toEqual({ label: 'View messages', section: 'chat' });
    expect(campaignActionButton(entry, 'es')).toEqual({ label: 'Ver mensajes', section: 'chat' });
    expect(campaignActionButton(notice({ kind: 'campaign.promotion', metadata: { campaignAction: 'Messages' } }), 'en')?.section).toBe('chat');
  });

  it('sin pantalla en la app no hay botón', () => {
    for (const action of ['Documents', 'Appointments', 'Payments', 'Signatures', 'Forms']) {
      expect(campaignActionButton(notice({ resourceContext: { campaignAction: action } }), 'en')).withContext(action).toBeNull();
    }
  });

  it('ignora valores fuera de la lista, URLs y otros kinds', () => {
    expect(campaignActionButton(notice({ resourceContext: { campaignAction: 'https://evil.example' } }), 'en')).toBeNull();
    expect(campaignActionButton(notice(), 'en')).toBeNull();
    expect(campaignActionButton(notice({ kind: 'communication.message', resourceContext: { campaignAction: 'Messages' } }), 'en')).toBeNull();
  });
});
