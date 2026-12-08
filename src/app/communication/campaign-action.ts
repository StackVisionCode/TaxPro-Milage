import { AppLang } from '../pages/notification-settings/notification-settings.texts';
import { AppNotice } from './communication.model';

/** Sección de la página de comunicación que abre el botón. */
export type CampaignActionSection = 'chat';

// Kinds de campaña del catálogo de Notification.
const CAMPAIGN_KINDS: ReadonlySet<string> = new Set(['campaign.office_update', 'campaign.promotion']);

/**
 * Destinos con pantalla en la app. Documents, Appointments, Payments, Signatures y Forms no existen
 * aquí: el aviso se muestra sin botón.
 */
const APP_ACTIONS: Readonly<Record<string, { section: CampaignActionSection; label: Record<AppLang, string> }>> = {
  Messages: { section: 'chat', label: { en: 'View messages', es: 'Ver mensajes' } },
};

/** Botón de un aviso de campaña (lista cerrada; nunca una URL), o null. */
export function campaignActionButton(
  notice: AppNotice,
  lang: AppLang
): { label: string; section: CampaignActionSection } | null {
  if (!CAMPAIGN_KINDS.has(notice.kind)) return null;
  const raw = notice.resourceContext?.['campaignAction'] ?? notice.metadata?.['campaignAction'];
  const action = typeof raw === 'string' && Object.prototype.hasOwnProperty.call(APP_ACTIONS, raw) ? APP_ACTIONS[raw] : null;
  return action ? { label: action.label[lang], section: action.section } : null;
}
