/** Estilos propios de Solicitudes que comparten sus pantallas y piezas (lo demás viene de `theme/v2.scss`). */
export const REQUESTS_STYLES = `
  .rq-stack { display: flex; flex-direction: column; gap: 12px; }
  .rq-stack--tight { gap: 8px; }
  .rq-grow { flex: 1 1 auto; min-width: 0; }

  /* Barra de avance en cápsula */
  .rq-progress {
    flex: 1 1 auto;
    height: 8px;
    border-radius: 4px;
    background: var(--v2-line);
    overflow: hidden;
  }
  .rq-progress > span {
    display: block;
    height: 100%;
    border-radius: 4px;
    background: var(--v2-primary);
    transition: width 0.25s ease-out;
  }
  .rq-progress--glass { background: rgba(255, 255, 255, 0.7); }
  .rq-progress--thin { height: 6px; }
  .rq-progress-row { display: flex; align-items: center; gap: 12px; }
  .rq-progress-row strong {
    font-size: 13px;
    font-weight: 600;
    color: var(--v2-sub);
    font-variant-numeric: tabular-nums;
  }

  /* Cabecera de tarjeta: mosaico, título, "Tipo · detalle" e insignia */
  .rq-head { display: flex; align-items: flex-start; gap: 12px; }
  .rq-head__body { flex: 1 1 auto; min-width: 0; display: flex; flex-direction: column; gap: 3px; }
  .rq-head__title {
    margin: 0;
    font-size: 16px;
    line-height: 1.3;
    font-weight: 600;
    color: var(--v2-ink);
    overflow-wrap: anywhere;
  }
  .rq-head__meta { font-size: 13px; line-height: 1.35; color: var(--v2-muted); }
  .rq-head .v2-badge { flex: 0 0 auto; white-space: nowrap; }
  .v2-badge.neutral { background: var(--v2-bg); color: var(--v2-muted); }

  .rq-text { margin: 0; font-size: 13px; line-height: 1.45; color: var(--v2-sub); overflow-wrap: anywhere; white-space: pre-line; }
  .rq-text--muted { color: var(--v2-muted); }
  .rq-text--strong { font-weight: 600; color: var(--v2-ink); }
  .rq-caption { margin: 0; font-size: 12px; line-height: 1.4; color: var(--v2-muted); }

  .tone-danger { color: var(--v2-rose-ink); }
  .tone-warning { color: var(--v2-butter-ink); }
  .tone-success { color: var(--v2-mint-ink); }
  .tone-info { color: var(--v2-sky-ink); }
  .tone-neutral { color: var(--v2-muted); }

  /* Recuadros dentro de una tarjeta */
  .rq-box {
    padding: 12px 14px;
    border-radius: 16px;
    background: var(--v2-bg);
    font-size: 13px;
    line-height: 1.45;
    color: var(--v2-muted);
  }
  .rq-box--rose { background: var(--v2-rose); color: var(--v2-rose-ink); font-weight: 600; }
  .rq-box--butter { background: var(--v2-butter); color: var(--v2-butter-ink); }
  .rq-box--sky { background: var(--v2-sky); color: var(--v2-sky-ink); }
  .rq-box--mint { background: var(--v2-mint); color: var(--v2-mint-ink); }

  /* Fila de archivo */
  .rq-file {
    display: flex;
    align-items: center;
    gap: 10px;
    width: 100%;
    padding: 8px 12px;
    border: 0;
    border-radius: 12px;
    background: var(--v2-bg);
    color: inherit;
    font-family: inherit;
    text-align: left;
  }
  .rq-file > ion-icon { flex: 0 0 auto; font-size: 16px; color: var(--v2-muted); }
  .rq-file__body { flex: 1 1 auto; min-width: 0; display: flex; flex-direction: column; gap: 1px; }
  .rq-file__name {
    font-size: 13px;
    font-weight: 600;
    color: var(--v2-ink);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .rq-file__name.is-struck { color: var(--v2-muted); text-decoration: line-through; }
  .rq-file__meta { font-size: 12px; color: var(--v2-muted); }
  .rq-file__state { flex: 0 0 auto; font-size: 12px; font-weight: 600; }

  /* Subida en curso */
  .rq-upload { display: flex; flex-direction: column; gap: 10px; padding: 14px; border-radius: 16px; background: var(--v2-bg); }
  .rq-upload__row { display: flex; align-items: center; gap: 12px; }
  .rq-upload__name {
    flex: 1 1 auto;
    min-width: 0;
    font-size: 13px;
    font-weight: 600;
    color: var(--v2-ink);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .rq-upload__state { flex: 0 0 auto; font-size: 12px; color: var(--v2-muted); font-variant-numeric: tabular-nums; }

  /* Botón de texto (Quitar, Editar, Reintentar…) con área táctil de 44 px */
  .rq-link {
    flex: 0 0 auto;
    min-width: 44px;
    min-height: 44px;
    padding: 0 6px;
    border: 0;
    background: none;
    font-family: inherit;
    font-size: 13px;
    font-weight: 600;
    color: var(--v2-primary);
  }
  .rq-link--danger { color: var(--v2-red); }
  .rq-link--muted { color: var(--v2-muted); }
  .rq-link:disabled { opacity: 0.45; }

  .rq-retry { display: flex; flex-direction: column; gap: 12px; }
  .rq-footer-row { display: flex; align-items: center; justify-content: space-between; gap: 12px; padding: 0 4px; }

  /* Hojas inferiores */
  .rq-sheet { max-height: 86vh; overflow-y: auto; padding-bottom: calc(20px + var(--ion-safe-area-bottom, 0px)); }
  .rq-sheet__head { display: flex; align-items: flex-start; gap: 12px; }
  .rq-sheet__title {
    flex: 1 1 auto;
    margin: 0;
    font-size: 20px;
    line-height: 1.25;
    font-weight: 600;
    letter-spacing: -0.4px;
    color: var(--v2-ink);
    overflow-wrap: anywhere;
  }
  .rq-sheet__close {
    flex: 0 0 auto;
    display: flex;
    align-items: center;
    justify-content: center;
    width: 44px;
    height: 44px;
    border: 0;
    border-radius: 22px;
    background: var(--v2-bg);
    color: var(--v2-muted);
    font-size: 18px;
  }
  .rq-option {
    display: flex;
    align-items: center;
    gap: 12px;
    width: 100%;
    min-height: 60px;
    padding: 8px 14px;
    border: 0;
    border-radius: 16px;
    background: var(--v2-bg);
    color: var(--v2-ink);
    font-family: inherit;
    font-size: 16px;
    font-weight: 600;
    text-align: left;
  }
  .rq-option > span:not(.v2-tile) { flex: 1 1 auto; min-width: 0; }
  .rq-option > ion-icon:last-child { flex: 0 0 auto; font-size: 16px; color: #c9cdd6; }
  .rq-option .v2-tile { width: 40px; height: 40px; border-radius: 12px; }
  .rq-busy { display: flex; align-items: center; gap: 12px; min-height: 60px; font-size: 13px; font-weight: 600; color: var(--v2-sub); }
  .rq-hidden-input { position: absolute; width: 1px; height: 1px; opacity: 0; pointer-events: none; }
`;
