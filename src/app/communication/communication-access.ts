import { AccessInfo } from './communication.model';

/** Disponibilidad de un módulo según el plan de la oficina y los permisos del cliente. */
export type ModuleAccess = 'available' | 'noPlan' | 'noPermission';

export interface CommAccess {
  chat: ModuleAccess;
  /** Puede responder en sus conversaciones. */
  canSend: boolean;
  /** Puede iniciar una conversación nueva. */
  canStartChat: boolean;
  calls: ModuleAccess;
  canAudioCall: boolean;
  canVideoCall: boolean;
  meetings: ModuleAccess;
}

/** Mientras no se conozca el acceso no se esconde nada: decide el servidor. */
export const FULL_ACCESS: CommAccess = {
  chat: 'available',
  canSend: true,
  canStartChat: true,
  calls: 'available',
  canAudioCall: true,
  canVideoCall: true,
  meetings: 'available',
};

/** Traduce `GET /auth/me/access` a lo que la app deja hacer (mismas reglas que el iPhone y el portal web). */
export function resolveAccess(info: AccessInfo | null | undefined): CommAccess {
  if (!info) return FULL_ACCESS;
  const modules = Array.isArray(info.modules) ? info.modules : null;
  const permissions = Array.isArray(info.effectivePermissions) ? new Set(info.effectivePermissions) : null;
  const hasModule = (name: string) => !modules || modules.includes(name);
  const has = (name: string) => !permissions || permissions.has(name);
  const state = (module: string, anyOf: string[]): ModuleAccess =>
    !hasModule(module) ? 'noPlan' : anyOf.some(has) ? 'available' : 'noPermission';
  const comms = hasModule('comms');
  return {
    chat: state('comms', ['communication.chat.start', 'communication.chat.reply']),
    canSend: comms && has('communication.chat.reply'),
    canStartChat: comms && has('communication.chat.start'),
    calls: state('comms', ['communication.call.start', 'communication.videocall.start']),
    canAudioCall: comms && has('portal.calls.use') && has('communication.call.start'),
    canVideoCall: comms && has('portal.calls.use') && has('communication.videocall.start'),
    meetings: state('meetings', ['communication.meeting.join']),
  };
}

/** Título y mensaje cuando un módulo no está disponible. */
export function unavailableCopy(module: string, access: ModuleAccess): { title: string; message: string } {
  return access === 'noPlan'
    ? {
        title: `${module} no está disponible`,
        message: `${module} no está incluido en el plan de tu oficina. Habla con tu oficina si lo necesitas.`,
      }
    : {
        title: `No tienes acceso a ${module.toLowerCase()}`,
        message: `Tu oficina desactivó ${module.toLowerCase()} para tu cuenta. Habla con tu oficina si lo necesitas.`,
      };
}
