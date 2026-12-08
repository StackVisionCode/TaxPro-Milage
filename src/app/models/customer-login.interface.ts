import { IApplicationAccess } from '../services/application-access';

export interface ICustomerLogin {
  email: string;
  password: string;
  tenantId?: string;
}

export type OfficeAvailability = 'Available' | 'Grace' | 'ApplicationNotIncluded' | 'OfficePaused';

export interface ICustomerTenantOption {
  tenantId: string;
  name: string;
  subdomain: string;
  mfaRequired: boolean;
  // Ausente en un backend anterior: se trata como disponible.
  availability?: OfficeAvailability;
  alternativeApplication?: string | null;
  graceEndsAtUtc?: string | null;
}

export interface ICustomerTenantLoginRequest {
  discoverySessionRef: string;
  tenantId: string;
  mfaCode?: string;
  rememberDevice?: boolean;
}

export interface ICustomerLoginResponse {
  requiresTenantSelection: boolean;
  discoverySessionRef?: string;
  offices: ICustomerTenantOption[];
  accessToken?: string;
  refreshToken?: string;
  expiresInSeconds?: number;
  mfaSetupRequired: boolean;
  takeoverRequired: boolean;
  takeoverTicket?: string;
  takeoverTicketExpiresInSeconds?: number;
  deviceToken?: string;
  // Cambio obligatorio: los tokens son restringidos y la app no abre sesión.
  passwordChangeRequired?: boolean;
  portalUrl?: string | null;
  // Fin absoluto de la sesión móvil (90 días).
  sessionExpiresAtUtc?: string | null;
}

export interface IAuthTokens {
  accessToken: string;
  refreshToken: string;
  expiresInSeconds: number;
  deviceToken?: string;
  sessionExpiresAtUtc?: string | null;
}

export interface ITakeoverResponse {
  takeoverRequired: boolean;
  mfaSetupRequired?: boolean;
  tokens?: IAuthTokens;
}

export interface ICustomerTenantProfile {
  id: string;
  name: string;
  subDomain: string;
  defaultTimeZoneId: string;
}

export interface ICustomerProfile {
  customerId: string;
  userId: string;
  firstName: string;
  lastName: string;
  email: string;
  phoneNumber: string;
  companyId: string;
  actorType: string;
  tenant: ICustomerTenantProfile;
  roles: string[];
  permissions: string[];
  timeZoneId: string;
}

export interface IMeResponse {
  id: string;
  name: string;
  lastName: string;
  email: string;
  actorType: string;
  customerId: string | null;
  tenant: ICustomerTenantProfile;
  roles: string[];
  permissions: string[];
  timeZoneId: string;
  phoneNumber?: string | null;
  language?: string | null;
  applicationAccess?: IApplicationAccess | null;
}

export interface IMyCustomerContactResponse {
  primaryPhone: string | null;
  primaryEmail: string;
  avatarFileId: string | null;
  pendingAvatarFileId?: string | null;
  avatarUploadStatus?: string | null;
  avatarModerationStatus?: string | null;
  avatarModerationFileId?: string | null;
}

export interface IMyCustomerAvatarUploadResponse {
  fileId: string;
  status: 'processing';
}
