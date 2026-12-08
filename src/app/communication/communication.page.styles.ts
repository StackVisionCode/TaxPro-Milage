/** Estilos propios de la página de Comunicaciones (lista de chats, hilo y compositor). */
export const PAGE_STYLES = `
  :host {
    color: var(--v2-ink);
  }

  /* ---------- Encabezado ---------- */
  ion-back-button.back {
    display: block;
    width: 44px;
    height: 44px;
    margin: 0;
    border-radius: 22px;
    border: 1px solid rgba(255, 255, 255, 0.8);
    -webkit-backdrop-filter: blur(16px);
    backdrop-filter: blur(16px);
    --background: rgba(255, 255, 255, 0.5);
    --background-hover: rgba(255, 255, 255, 0.8);
    --border-radius: 22px;
    --color: var(--v2-ink);
    --min-width: 42px;
    --min-height: 42px;
    --padding-start: 0;
    --padding-end: 0;
    --icon-font-size: 20px;
    --icon-margin-start: 0;
    --icon-margin-end: 0;
    --icon-padding-start: 0;
    --icon-padding-end: 0;
  }
  .connection {
    white-space: nowrap;
    color: var(--v2-muted);
  }
  .connection.is-on {
    color: var(--v2-green);
  }
  .error {
    margin: 0;
  }
  .v2-banner span {
    flex: 1 1 auto;
    min-width: 0;
  }
  .banner-close {
    flex: 0 0 auto;
    display: grid;
    place-items: center;
    width: 28px;
    height: 28px;
    margin: -5px -6px -5px 0;
    padding: 0;
    border: 0;
    border-radius: 14px;
    background: none;
    color: inherit;
  }
  .hint.left {
    text-align: left;
  }
  .text-btn {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    min-height: 44px;
    padding: 0 4px;
    border: 0;
    background: none;
    color: var(--v2-primary);
    font-size: 13px;
    font-weight: 600;
  }
  .text-btn.muted {
    color: var(--v2-muted);
  }
  .text-btn.small {
    min-height: 32px;
    padding: 0;
    font-size: 12px;
  }
  .danger-text {
    color: var(--v2-red);
  }

  /* ---------- Nuevo mensaje y Mi oficina ---------- */
  .contact {
    min-height: 68px;
    cursor: pointer;
  }
  .contact:disabled {
    opacity: 1;
  }
  .contact:disabled:not(.is-opening) {
    opacity: 0.5;
  }
  .contact__photo {
    flex: 0 0 auto;
    width: 44px;
    height: 44px;
    border-radius: 22px;
    object-fit: cover;
    background: var(--v2-sky);
  }
  .contact__go {
    font-size: 18px;
    color: var(--v2-muted);
  }
  .round-btn {
    flex: 0 0 auto;
    display: grid;
    place-items: center;
    width: 44px;
    height: 44px;
    padding: 0;
    border: 0;
    border-radius: 22px;
    background: var(--v2-primary-soft);
    color: var(--v2-primary);
    font-size: 20px;
  }

  /* ---------- Lista de conversaciones ---------- */
  .conversation {
    min-height: 68px;
    cursor: pointer;
  }
  .avatar {
    position: relative;
    flex: 0 0 auto;
    display: block;
  }
  .presence {
    position: absolute;
    right: -1px;
    bottom: -1px;
    width: 11px;
    height: 11px;
    border: 2px solid var(--v2-card);
    border-radius: 50%;
    box-sizing: content-box;
    background: #c9cdd6;
  }
  .presence.online {
    background: #22c55e;
  }
  .presence.busy {
    background: var(--v2-butter-ink);
  }
  .conversation__name {
    display: flex;
    align-items: center;
    gap: 6px;
    min-width: 0;
  }
  .conversation__name .v2-row__title {
    overflow: hidden;
    white-space: nowrap;
    text-overflow: ellipsis;
  }
  .v2-row__title.is-read {
    font-weight: 500;
  }
  .conversation__muted {
    flex: 0 0 auto;
    font-size: 13px;
    color: var(--v2-muted);
  }
  .v2-row__meta.is-unread {
    color: var(--v2-sub);
  }
  .clamp,
  .clamp3 {
    display: -webkit-box;
    -webkit-box-orient: vertical;
    overflow: hidden;
  }
  .clamp {
    -webkit-line-clamp: 2;
  }
  .clamp3 {
    -webkit-line-clamp: 3;
  }

  /* ---------- Hilo ---------- */
  .v2-page.is-thread {
    gap: 12px;
    padding-bottom: 0;
  }
  .thread-head {
    position: sticky;
    top: 0;
    z-index: 4;
    display: flex;
    align-items: center;
    gap: 8px;
    margin: calc(-1 * (var(--ion-safe-area-top, 0px) + 12px)) calc(-1 * var(--v2-gutter)) 0;
    padding: calc(var(--ion-safe-area-top, 0px) + 12px) 12px 10px;
    background: rgba(200, 222, 240, 0.72);
    -webkit-backdrop-filter: blur(18px);
    backdrop-filter: blur(18px);
  }
  .thread-head__text {
    flex: 1 1 auto;
    min-width: 0;
    display: flex;
    flex-direction: column;
    gap: 2px;
  }
  .thread-head__text h2 {
    font-size: 17px;
    line-height: 1.25;
    font-weight: 600;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .thread-head__text span {
    display: flex;
    align-items: center;
    gap: 6px;
    font-size: 12px;
    color: var(--v2-sub);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .thread-head__text span.dot::before {
    content: '';
    flex: 0 0 auto;
    width: 7px;
    height: 7px;
    border-radius: 50%;
    background: #c9cdd6;
  }
  .thread-head__text span.dot.online::before {
    background: #22c55e;
  }
  .thread-head__text span.dot.busy::before {
    background: var(--v2-butter-ink);
  }
  .thread-menu {
    position: absolute;
    top: calc(100% - 4px);
    right: 12px;
    z-index: 5;
    min-width: 240px;
    padding: 6px;
    border-radius: 20px;
    background: var(--v2-card);
    box-shadow: 0 12px 32px rgba(30, 58, 95, 0.18);
  }
  .thread-menu button {
    display: flex;
    align-items: center;
    gap: 12px;
    width: 100%;
    min-height: 48px;
    padding: 0 14px;
    border: 0;
    border-radius: 14px;
    background: none;
    color: var(--v2-ink);
    font-size: 15px;
    font-weight: 500;
    text-align: left;
  }
  .thread-menu ion-icon {
    font-size: 20px;
    color: var(--v2-muted);
  }
  .thread-search {
    display: flex;
    align-items: center;
    gap: 8px;
  }
  .thread-search .v2-search {
    flex: 1 1 auto;
    min-width: 0;
  }
  .result {
    cursor: pointer;
  }
  .result__head {
    display: flex;
    align-items: baseline;
    justify-content: space-between;
    gap: 8px;
    font-size: 14px;
  }
  .pill-btn {
    align-self: center;
    display: inline-flex;
    align-items: center;
    gap: 6px;
    min-height: 44px;
    padding: 0 16px;
    border: 0;
    border-radius: 22px;
    background: var(--v2-card);
    color: var(--v2-primary);
    font-size: 13px;
    font-weight: 600;
  }
  .messages {
    flex: 1 1 auto;
    min-height: 20vh;
    display: flex;
    flex-direction: column;
    gap: 8px;
    padding-bottom: 4px;
  }
  .thread-skeleton {
    display: flex;
    flex-direction: column;
    gap: 10px;
  }
  .thread-skeleton .v2-skeleton {
    min-height: 56px;
    border-radius: 20px;
  }
  .thread-skeleton .a {
    width: 230px;
  }
  .thread-skeleton .b {
    width: 190px;
    align-self: flex-end;
  }
  .thread-skeleton .c {
    width: 250px;
  }
  .day {
    align-self: center;
    margin: 8px 0 4px;
    padding: 5px 12px;
    border-radius: 12px;
    background: var(--v2-card);
    color: var(--v2-sub);
    font-size: 12px;
    font-weight: 600;
  }
  /* Aviso del sistema (llamadas, miembros): píldora centrada, no una burbuja de persona */
  .system-note {
    align-self: center;
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 6px;
    max-width: 90%;
    margin: 6px 0;
  }
  .system-note__text {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    padding: 6px 12px;
    border-radius: 14px;
    background: var(--v2-card);
    color: var(--v2-sub);
    font-size: 12.5px;
    font-weight: 500;
    text-align: center;
  }
  .system-note__text ion-icon {
    flex: 0 0 auto;
    font-size: 15px;
  }
  .system-note.missed .system-note__text {
    background: var(--v2-rose);
    color: var(--v2-rose-ink);
  }
  .system-note__action {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    min-height: 40px;
    padding: 0 16px;
    border: 0;
    border-radius: 20px;
    background: var(--v2-primary-soft);
    color: var(--v2-primary);
    font-size: 13px;
    font-weight: 600;
  }
  .system-note__action ion-icon {
    font-size: 16px;
  }

  /* ---------- Burbujas ---------- */
  .msg {
    align-self: flex-start;
    max-width: 86%;
    display: flex;
    flex-direction: column;
    align-items: flex-start;
    gap: 4px;
    padding: 3px;
    border-radius: 22px;
    transition: background-color 0.3s;
  }
  .msg.mine {
    align-self: flex-end;
    align-items: flex-end;
  }
  .msg.arrived {
    transform-origin: 0 100%;
    animation: msg-in 0.36s cubic-bezier(0.2, 1.3, 0.4, 1) backwards;
  }
  .msg.mine.arrived {
    transform-origin: 100% 100%;
  }
  @keyframes msg-in {
    from {
      opacity: 0;
      transform: translateY(24px) scale(0.7);
    }
  }
  @media (prefers-reduced-motion: reduce) {
    .msg.arrived,
    .typing__dots i {
      animation: none !important;
    }
  }
  .msg.highlight {
    background: var(--v2-primary-soft);
  }
  .msg__sender {
    padding-left: 6px;
    font-size: 12px;
    color: var(--v2-muted);
  }
  .msg__content {
    max-width: 100%;
    display: flex;
    flex-direction: column;
    align-items: inherit;
    gap: 3px;
    border-radius: 20px;
    -webkit-user-select: none;
    user-select: none;
    -webkit-touch-callout: none;
  }
  .bubble {
    max-width: 100%;
    display: flex;
    flex-direction: column;
    gap: 4px;
    padding: 10px 14px;
    border-radius: 20px 20px 20px 6px;
    background: var(--v2-card);
    color: var(--v2-ink);
    overflow-wrap: anywhere;
  }
  .mine .bubble {
    border-radius: 20px 20px 6px 20px;
    background: var(--v2-primary);
    color: #fff;
  }
  .bubble__text {
    font-size: 15px;
    line-height: 1.4;
    overflow-wrap: anywhere;
  }
  .bubble__text.pre,
  .bubble__text > span,
  .bubble__text > a {
    white-space: pre-wrap;
  }
  .bubble__text a {
    color: var(--v2-primary);
    text-decoration: underline;
  }
  .mine .bubble .bubble__text a {
    color: #fff;
  }
  .bubble__text.plain {
    padding: 0 6px;
    white-space: pre-wrap;
  }
  .bubble__text ion-icon {
    vertical-align: -3px;
    font-size: 17px;
  }
  .bubble.deleted {
    border: 1px dashed #c9cdd6;
    background: transparent;
    color: var(--v2-muted);
    font-style: italic;
  }
  .bubble.pending {
    opacity: 0.7;
  }
  .bubble.pending.failed {
    opacity: 0.45;
  }
  .foot {
    font-size: 11px;
    color: var(--v2-muted);
  }
  .foot.out {
    padding: 0 6px;
  }
  .mine .bubble .foot {
    align-self: flex-end;
    color: rgba(255, 255, 255, 0.8);
  }
  .foot .seen {
    font-weight: 600;
  }
  .foot__edited {
    min-height: 24px;
    padding: 0;
    border: 0;
    background: none;
    color: inherit;
    font-size: inherit;
    text-decoration: underline;
  }
  .pending__error {
    font-size: 12px;
    color: var(--v2-red);
    text-align: right;
  }
  .pending__actions {
    display: flex;
    gap: 16px;
  }
  .reactions {
    display: flex;
    flex-wrap: wrap;
    gap: 6px;
  }
  .reaction {
    display: inline-flex;
    align-items: center;
    gap: 4px;
    min-height: 28px;
    padding: 0 9px;
    border: 1px solid var(--v2-line);
    border-radius: 14px;
    background: var(--v2-card);
    color: var(--v2-sub);
    font-size: 12px;
    font-weight: 600;
  }
  .reaction.own {
    border-color: rgba(20, 102, 255, 0.4);
    background: var(--v2-primary-soft);
    color: var(--v2-primary);
  }
  .reaction:disabled {
    opacity: 1;
  }

  /* ---------- Nota de voz ---------- */
  .voice {
    display: flex;
    flex-direction: column;
    gap: 8px;
    min-width: 230px;
    max-width: 100%;
    padding: 10px 12px;
    border-radius: 20px;
    background: var(--v2-card);
  }
  .voice__row {
    display: flex;
    align-items: center;
    gap: 12px;
  }
  .voice__play {
    flex: 0 0 auto;
    display: grid;
    place-items: center;
    width: 44px;
    height: 44px;
    padding: 0;
    border: 0;
    border-radius: 22px;
    background: var(--v2-primary);
    color: #fff;
    font-size: 18px;
  }
  .voice__wave {
    flex: 1 1 auto;
    min-width: 0;
    display: flex;
    align-items: center;
    gap: 2px;
    height: 28px;
  }
  .voice__wave i {
    flex: 1 1 0;
    min-height: 3px;
    border-radius: 2px;
    background: #c9cdd6;
  }
  .voice__wave i.played {
    background: var(--v2-primary);
  }
  .voice__time {
    flex: 0 0 auto;
    font-size: 12px;
    font-variant-numeric: tabular-nums;
    color: var(--v2-muted);
  }
  .voice__transcript {
    font-size: 13px;
    line-height: 1.4;
    color: var(--v2-sub);
    overflow-wrap: anywhere;
  }
  .voice__note {
    font-size: 12px;
    color: var(--v2-muted);
  }
  .voice__error {
    font-size: 12px;
    color: var(--v2-red);
  }

  /* ---------- Adjuntos ---------- */
  .file {
    display: flex;
    align-items: center;
    gap: 10px;
    min-width: 200px;
    max-width: 100%;
    min-height: 56px;
    padding: 6px 12px 6px 6px;
    border: 0;
    border-radius: 20px;
    background: var(--v2-card);
    color: var(--v2-ink);
    text-align: left;
  }
  .file__text {
    flex: 1 1 auto;
    min-width: 0;
    display: flex;
    flex-direction: column;
    gap: 2px;
  }
  .file__name {
    overflow: hidden;
    font-size: 14px;
    font-weight: 600;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
  .file__meta {
    font-size: 12px;
    color: var(--v2-muted);
  }
  .file.blocked .file__meta {
    color: var(--v2-red);
  }
  .file:disabled {
    opacity: 1;
  }
  .file__go {
    font-size: 20px;
    color: var(--v2-muted);
  }
  .media-image {
    display: block;
    padding: 0;
    border: 0;
    border-radius: 16px;
    overflow: hidden;
    background: var(--v2-bg);
  }
  .media-image img {
    display: block;
    width: 220px;
    max-width: 100%;
    max-height: 280px;
    object-fit: cover;
  }
  .media-audio {
    display: block;
    width: 240px;
    max-width: 100%;
    height: 44px;
    border-radius: 22px;
  }
  .media-video {
    display: block;
    width: 240px;
    max-width: 100%;
    max-height: 320px;
    border-radius: 16px;
    background: #000;
  }
  .image-viewer {
    position: fixed;
    inset: 0;
    z-index: 1000;
    display: grid;
    place-items: center;
    padding: 16px;
    background: rgba(17, 19, 24, 0.92);
  }
  .image-viewer img {
    max-width: 100%;
    max-height: 100%;
    border-radius: 12px;
    object-fit: contain;
  }
  .image-viewer__close {
    position: absolute;
    top: calc(var(--ion-safe-area-top, 0px) + 12px);
    right: 16px;
  }

  /* ---------- Compositor ---------- */
  .dock {
    position: sticky;
    bottom: 0;
    z-index: 3;
    display: flex;
    flex-direction: column;
    gap: 8px;
    margin: 0 calc(-1 * var(--v2-gutter));
    padding: 10px 16px max(12px, var(--ion-safe-area-bottom, env(safe-area-inset-bottom, 0px)));
    border-radius: 28px 28px 0 0;
    background: var(--v2-card);
    box-shadow: 0 -8px 24px rgba(30, 58, 95, 0.08);
  }
  .typing {
    min-height: 16px;
    padding: 0 6px;
    font-size: 12px;
    color: var(--v2-muted);
  }
  .typing__dots {
    display: inline-flex;
    gap: 4px;
    margin-right: 8px;
  }
  .typing__dots i {
    width: 6px;
    height: 6px;
    border-radius: 50%;
    background: var(--v2-primary);
    animation: typing-dot 1.1s ease-in-out infinite;
  }
  .typing__dots i:nth-child(2) {
    animation-delay: 0.15s;
  }
  .typing__dots i:nth-child(3) {
    animation-delay: 0.3s;
  }
  @keyframes typing-dot {
    0%,
    60%,
    100% {
      opacity: 0.35;
      transform: none;
    }
    30% {
      opacity: 1;
      transform: translateY(-4px);
    }
  }
  .typing:empty {
    display: none;
  }
  .readonly {
    display: flex;
    align-items: center;
    justify-content: center;
    gap: 8px;
    min-height: 44px;
    font-size: 14px;
    text-align: center;
    color: var(--v2-sub);
  }
  .readonly ion-icon {
    flex: 0 0 auto;
    font-size: 18px;
  }
  .edit-bar {
    display: flex;
    align-items: center;
    gap: 8px;
    padding-left: 6px;
    color: var(--v2-primary);
  }
  .edit-bar > ion-icon {
    flex: 0 0 auto;
    font-size: 18px;
  }
  .edit-bar__text {
    flex: 1 1 auto;
    min-width: 0;
    display: flex;
    flex-direction: column;
    gap: 1px;
    font-size: 12px;
  }
  .edit-bar__text span {
    overflow: hidden;
    white-space: nowrap;
    text-overflow: ellipsis;
    font-size: 13px;
    color: var(--v2-muted);
  }
  .record-bar {
    display: flex;
    align-items: center;
    gap: 8px;
  }
  .record-bar__status {
    flex: 1 1 auto;
    min-width: 0;
    display: flex;
    align-items: center;
    gap: 10px;
    min-height: 44px;
    padding: 0 16px;
    border-radius: 22px;
    background: var(--v2-bg);
    font-size: 15px;
    font-variant-numeric: tabular-nums;
  }
  .record-bar__status i {
    flex: 0 0 auto;
    width: 10px;
    height: 10px;
    border-radius: 50%;
    background: var(--v2-red);
    transition: transform 0.1s ease-out;
  }
  .chat-composer {
    display: flex;
    flex-direction: column;
    gap: 8px;
  }
  .composer-input {
    display: flex;
    align-items: flex-end;
    gap: 8px;
  }
  .composer-field {
    flex: 1 1 auto;
    min-width: 0;
    display: flex;
    align-items: flex-end;
    border-radius: 24px;
    background: var(--v2-bg);
    padding-left: 16px;
  }
  .composer-field textarea {
    flex: 1 1 auto;
    min-width: 0;
    min-height: 44px;
    max-height: 120px;
    padding: 12px 0;
    border: 0;
    outline: 0;
    resize: none;
    background: transparent;
    color: var(--v2-ink);
    font-family: inherit;
    font-size: 16px;
    line-height: 20px;
    field-sizing: content;
  }
  .composer-field textarea::placeholder {
    color: var(--v2-muted);
  }
  .composer-icon {
    flex: 0 0 auto;
    display: grid;
    place-items: center;
    width: 44px;
    height: 44px;
    padding: 0;
    border: 0;
    border-radius: 22px;
    background: transparent;
    color: var(--v2-muted);
    font-size: 22px;
  }
  .composer-attach {
    background: var(--v2-bg);
    color: var(--v2-ink);
  }
  .composer-attach.danger {
    color: var(--v2-red);
  }
  .composer-icon[aria-expanded='true'] {
    color: var(--v2-primary);
  }
  .composer-send {
    flex: 0 0 auto;
    display: grid;
    place-items: center;
    width: 44px;
    height: 44px;
    padding: 0;
    border: 0;
    border-radius: 22px;
    background: var(--v2-primary);
    color: #fff;
    font-size: 18px;
  }
  .composer-send.soft {
    background: var(--v2-primary-soft);
    color: var(--v2-primary);
    font-size: 21px;
  }
  .composer-panel {
    padding: 12px;
    border-radius: 20px;
    background: var(--v2-bg);
  }
  .attachment-menu {
    display: grid;
    grid-template-columns: repeat(4, minmax(0, 1fr));
    gap: 6px;
  }
  .attachment-menu button {
    display: grid;
    gap: 6px;
    justify-items: center;
    min-height: 44px;
    padding: 6px 2px;
    border: 0;
    background: transparent;
    color: var(--v2-ink);
    font-size: 12px;
    font-weight: 600;
  }
  .attachment-menu span {
    display: grid;
    place-items: center;
    width: 48px;
    height: 48px;
    border-radius: 16px;
    background: var(--v2-card);
    font-size: 24px;
  }
  .emoji-menu {
    display: grid;
    grid-template-columns: repeat(6, minmax(0, 1fr));
    gap: 2px;
    max-height: 220px;
    overflow: auto;
  }
  .emoji-menu button {
    min-height: 44px;
    padding: 4px;
    border: 0;
    background: transparent;
    font-size: 24px;
  }
  .sending {
    display: flex;
    align-items: center;
    gap: 8px;
    padding: 0 6px;
    font-size: 12px;
    color: var(--v2-muted);
  }
  .counter {
    align-self: flex-end;
    padding: 0 6px;
    font-size: 12px;
    font-variant-numeric: tabular-nums;
    color: var(--v2-muted);
  }
  .counter.over {
    color: var(--v2-red);
  }

  /* ---------- Hojas del chat ---------- */
  .react-row {
    display: flex;
    justify-content: space-between;
    gap: 6px;
    padding: 8px;
    border-radius: 24px;
    background: var(--v2-card);
  }
  .react-row button {
    flex: 1 1 0;
    min-height: 48px;
    padding: 0;
    border: 0;
    border-radius: 16px;
    background: none;
    font-size: 26px;
  }
  .react-row button.own {
    background: var(--v2-primary-soft);
  }
  .action {
    min-height: 52px;
    cursor: pointer;
    font-size: 16px;
    font-weight: 500;
  }
  .action ion-icon {
    font-size: 20px;
    color: var(--v2-muted);
  }
  .action.danger,
  .action.danger ion-icon {
    color: var(--v2-red);
  }
  .version {
    display: flex;
    flex-direction: column;
    gap: 6px;
  }
  .version small {
    font-size: 12px;
    color: var(--v2-muted);
  }
  .version p {
    font-size: 15px;
    line-height: 1.4;
    white-space: pre-wrap;
    overflow-wrap: anywhere;
  }
  .info__description {
    font-size: 15px;
    line-height: 1.45;
    color: var(--v2-sub);
    overflow-wrap: anywhere;
  }
  .setting {
    cursor: pointer;
  }
  .switch {
    flex: 0 0 auto;
    appearance: none;
    -webkit-appearance: none;
    position: relative;
    width: 50px;
    height: 30px;
    margin: 0;
    border-radius: 15px;
    background: #dfe2e8;
    transition: background-color 0.2s;
  }
  .switch::after {
    content: '';
    position: absolute;
    top: 3px;
    left: 3px;
    width: 24px;
    height: 24px;
    border-radius: 50%;
    background: #fff;
    box-shadow: 0 1px 3px rgba(0, 0, 0, 0.2);
    transition: transform 0.2s;
  }
  .switch:checked {
    background: var(--v2-primary);
  }
  .switch:checked::after {
    transform: translateX(20px);
  }

  /* ---------- Avisos ---------- */
  .push {
    display: flex;
    flex-direction: column;
    gap: 14px;
  }
  .push__info {
    display: flex;
    align-items: center;
    gap: 12px;
  }
  .push__info p {
    flex: 1 1 auto;
    min-width: 0;
    font-size: 14px;
    line-height: 1.4;
    color: var(--v2-sub);
  }
  .busy {
    display: flex;
    justify-content: center;
    padding: 12px 0;
  }
`;
