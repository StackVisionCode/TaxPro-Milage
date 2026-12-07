/** Estilos que comparten la página de Comunicaciones y sus secciones (hojas, diálogos, barras). */
/** Las secciones hijas no pintan caja propia: sus bloques se alinean con los de la página. */
export const COMM_HOST = `
  :host {
    display: contents;
    color: var(--v2-ink);
  }
`;
export const COMM_STYLES = `
  button {
    font-family: inherit;
    cursor: pointer;
  }
  button:disabled {
    opacity: 0.5;
  }
  button:focus-visible,
  textarea:focus-visible,
  input:focus-visible,
  [tabindex]:focus-visible {
    outline: 2px solid var(--v2-primary);
    outline-offset: 2px;
  }
  h1, h2, h3, p {
    margin: 0;
  }
  .sr-only {
    position: absolute;
    width: 1px;
    height: 1px;
    overflow: hidden;
    clip-path: inset(50%);
  }
  .top {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 8px;
  }
  .top__actions {
    display: flex;
    align-items: center;
    gap: 8px;
  }
  .time {
    font-size: 12px;
    color: var(--v2-muted);
    white-space: nowrap;
  }
  .stack {
    display: grid;
    gap: 8px;
  }
  .hint {
    padding: 0 4px;
    font-size: 12px;
    font-weight: 500;
    text-align: center;
    color: var(--v2-muted);
  }
  .more {
    display: flex;
    justify-content: center;
    min-height: 44px;
  }
  .row-btn {
    cursor: pointer;
    min-height: 68px;
  }
  .row-btn:disabled {
    opacity: 1;
    cursor: default;
  }
  .v2-row__title.missed {
    color: var(--v2-red);
  }
  .v2-search input {
    min-width: 0;
  }
  .search-clear {
    flex: 0 0 auto;
    display: grid;
    place-items: center;
    width: 32px;
    height: 32px;
    padding: 0;
    border: 0;
    border-radius: 16px;
    background: none;
    color: var(--v2-muted);
    font-size: 18px;
  }

  /* ---------- Hoja inferior y diálogo de confirmación ---------- */
  .backdrop {
    position: fixed;
    inset: 0;
    z-index: 900;
    display: flex;
    flex-direction: column;
    justify-content: flex-end;
    background: rgba(17, 19, 24, 0.45);
  }
  .backdrop.center {
    justify-content: center;
    padding: 24px;
  }
  .sheet {
    max-height: 88vh;
    overflow-y: auto;
    display: flex;
    flex-direction: column;
    gap: 16px;
    padding: 20px var(--v2-gutter) max(20px, var(--ion-safe-area-bottom, env(safe-area-inset-bottom, 0px)));
    border-radius: 32px 32px 0 0;
    background: var(--v2-bg);
  }
  .sheet__head {
    display: flex;
    align-items: flex-start;
    justify-content: space-between;
    gap: 12px;
  }
  .sheet__title {
    font-size: 22px;
    line-height: 1.2;
    font-weight: 600;
    letter-spacing: -0.4px;
    overflow-wrap: anywhere;
  }
  .sheet__sub {
    margin-top: 4px;
    font-size: 13px;
    color: var(--v2-muted);
  }
  .dialog {
    display: flex;
    flex-direction: column;
    gap: 10px;
    padding: 22px 20px 16px;
    border-radius: 28px;
    background: var(--v2-card);
  }
  .dialog h2 {
    font-size: 18px;
    font-weight: 600;
  }
  .dialog p {
    font-size: 14px;
    line-height: 1.4;
    color: var(--v2-sub);
  }
  .dialog .v2-btn-row {
    margin-top: 8px;
  }
  .badge-row {
    display: flex;
    flex-wrap: wrap;
    gap: 6px;
  }
  .v2-badge.neutral {
    background: var(--v2-bg);
    color: var(--v2-sub);
  }
  .skeleton-list {
    display: grid;
    gap: 8px;
  }
  .v2-empty .v2-btn {
    width: auto;
    margin-top: 8px;
  }
`;
