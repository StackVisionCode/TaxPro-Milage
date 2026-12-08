import { TripPurpose } from '../models/interfaces';

export interface TripPurposeOption {
  value: TripPurpose;
  label: string;
  /** Trazo del icono en una caja de 24 × 24. */
  icon: string;
  hint: string;
}

/** Los cinco propósitos que acepta el servidor, en el orden en que se eligen. */
export const TRIP_PURPOSES: readonly TripPurposeOption[] = [
  {
    value: 'business',
    label: 'Negocios',
    icon: 'M4 7h16a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V9a2 2 0 0 1 2-2zM16 21V5a2 2 0 0 0-2-2h-4a2 2 0 0 0-2 2v16',
    hint: 'Viajes de trabajo o de tu negocio',
  },
  {
    value: 'medical',
    label: 'Médico',
    icon: 'M11 2a2 2 0 0 0-2 2v5H4a2 2 0 0 0-2 2v2c0 1.1.9 2 2 2h5v5c0 1.1.9 2 2 2h2a2 2 0 0 0 2-2v-5h5a2 2 0 0 0 2-2v-2a2 2 0 0 0-2-2h-5V4a2 2 0 0 0-2-2h-2z',
    hint: 'Citas y tratamientos médicos',
  },
  {
    value: 'moving',
    label: 'Mudanza',
    icon: 'm3 9 9-7 9 7v11a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2zM9 22V12h6v10',
    hint: 'Deducible solo para militares e inteligencia',
  },
  {
    value: 'charity',
    label: 'Beneficencia',
    icon: 'M20.8 4.6a5.5 5.5 0 0 0-7.8 0L12 5.7l-1-1.1a5.5 5.5 0 0 0-7.8 7.8l1 1.1L12 21.2l7.8-7.8 1-1a5.5 5.5 0 0 0 0-7.8z',
    hint: 'Voluntariado con una organización benéfica',
  },
  {
    value: 'personal',
    label: 'Personal',
    icon: 'M19 21v-2a4 4 0 0 0-4-4H9a4 4 0 0 0-4 4v2M12 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8z',
    hint: 'Se registra, pero no es deducible',
  },
];
