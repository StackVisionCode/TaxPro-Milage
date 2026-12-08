/** Estilos que comparten el calendario, el detalle de la cita, el selector de horarios y la reserva. */
export const CALENDAR_SHARED_STYLES = `
  :host { font-family: 'Inter', -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif; }
  button { font-family: inherit; }
  .cal-nav { display: flex; align-items: center; gap: 8px; }
  .cal-nav__label { flex: 1 1 auto; min-width: 0; padding-left: 4px; font-size: 14px; font-weight: 600; color: var(--v2-sub);
    white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  .cal-nav__label.center { text-align: center; padding-left: 0; }
  .cal-nav button:disabled { opacity: 0.4; }
  .cal-stack { display: flex; flex-direction: column; gap: 10px; }
  .cal-zone { display: flex; align-items: center; justify-content: center; gap: 6px; margin: 0; font-size: 12px;
    font-weight: 500; color: var(--v2-muted); text-align: center; }
  .cal-zone ion-icon { flex: 0 0 auto; font-size: 14px; }
  .cal-facts { display: flex; flex-direction: column; gap: 16px; }
  .cal-fact { display: flex; align-items: flex-start; gap: 12px; }
  .cal-fact > ion-icon { flex: 0 0 24px; margin-top: 2px; font-size: 18px; color: var(--v2-muted); }
  .cal-fact__body { flex: 1 1 auto; min-width: 0; display: flex; flex-direction: column; gap: 2px; }
  .cal-fact__label { font-size: 12px; font-weight: 500; color: var(--v2-muted); }
  .cal-fact__value { font-size: 14px; font-weight: 600; line-height: 1.35; color: var(--v2-ink); overflow-wrap: anywhere; }
  .cal-fact__value.struck { text-decoration: line-through; }
  .cal-fact__note { font-size: 12px; line-height: 1.35; color: var(--v2-muted); }
  .cal-retry { align-self: flex-start; width: auto; }
  .cal-btn-busy { display: inline-flex; align-items: center; }
  .cal-skeleton-row { display: flex; gap: 6px; }
  .cal-skeleton-row .v2-skeleton { flex: 1 1 0; min-height: 68px; border-radius: 16px; }
  .cal-empty-action { width: auto; margin-top: 8px; }
  .v2-badge ion-icon { margin-right: 4px; font-size: 12px; }
`;
