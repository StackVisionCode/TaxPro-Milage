import { Component, inject, signal } from '@angular/core';
import { Router } from '@angular/router';
import { IonContent, IonIcon, IonRefresher, IonRefresherContent } from '@ionic/angular';
import { addIcons } from 'ionicons';
import {
  calendarOutline,
  callOutline,
  cardOutline,
  chevronForwardOutline,
  clipboardOutline,
  folderOpenOutline,
  helpBuoyOutline,
  lockClosed,
  notificationsOutline,
  personOutline,
  settingsOutline,
  videocamOutline,
} from 'ionicons/icons';

import { PortalSection } from '../summary/portal-summary.logic';
import { PortalSummaryService } from '../summary/portal-summary.service';

type RowId =
  | 'requests'
  | 'documents'
  | 'finances'
  | 'calendar'
  | 'meetings'
  | 'calls'
  | 'notifications'
  | 'support'
  | 'profile'
  | 'settings';

interface MoreRow {
  id: RowId;
  title: string;
  /** Descripción fija: se muestra mientras no haya un dato real que poner en su lugar. */
  meta: string;
  icon: string;
  tone: '' | 'mint' | 'lilac' | 'butter' | 'rose' | 'neutral';
  link: string[];
  query?: Record<string, string>;
  /** Sección del portal de la que depende (plan de la oficina o permiso); sin ella, siempre disponible. */
  section?: PortalSection;
}

/** Lo que una fila enseña en vivo: subtítulo y, si hay algo que atender, una insignia. */
interface RowLive {
  meta: string;
  badge?: string;
  badgeTone?: '' | 'mint' | 'rose';
}

function plural(count: number, one: string, many: string): string {
  return `${count} ${count === 1 ? one : many}`;
}

/**
 * Pestaña "Más": el menú de la suite del cliente (lo mismo que `PantallaMas` en la app de iPhone).
 * Cada fila abre una sección del portal; Reuniones, Llamadas y Notificaciones viven en Comunicaciones.
 * Los subtítulos y las insignias salen de `PortalSummaryService`; una sección que la cuenta no
 * tiene muestra un candado y, al tocarla, explica por qué en lugar de abrirse.
 */
@Component({
  selector: 'app-more',
  standalone: true,
  imports: [IonContent, IonIcon, IonRefresher, IonRefresherContent],
  template: `<ion-content class="v2-content" [fullscreen]="true">
    <ion-refresher slot="fixed" (ionRefresh)="refresh($event)">
      <ion-refresher-content></ion-refresher-content>
    </ion-refresher>
    <main class="v2-page v2-page--tabs">
      <header class="v2-header">
        <div class="v2-header__text">
          <h1 class="v2-title">Más</h1>
          <p class="v2-subtitle">Todo lo de tu oficina en un solo lugar</p>
        </div>
      </header>
      @for (group of groups; track group.title) {
      <section class="v2-section">
        <h2 class="v2-section-title">{{ group.title }}</h2>
        <div class="v2-list-card">
          @for (row of group.rows; track row.id) { @let lock = lockOf(row); @let live = liveOf(row);
          <button
            type="button"
            class="v2-row more-row"
            [class.is-locked]="!!lock"
            [attr.aria-expanded]="lock ? explained() === row.id : null"
            (click)="open(row)"
          >
            <span [class]="'v2-tile ' + (lock ? 'neutral' : row.tone)" aria-hidden="true"
              ><ion-icon [name]="row.icon"
            /></span>
            <span class="v2-row__body">
              <strong class="v2-row__title">{{ row.title }}</strong>
              <span class="v2-row__meta">{{ lock ? 'No disponible para tu cuenta' : live.meta }}</span>
            </span>
            @if (lock) {
            <ion-icon class="more-row__lock" name="lock-closed" aria-hidden="true" />
            } @else if (live.badge) {
            <span [class]="'v2-badge more-row__badge ' + (live.badgeTone ?? '')">{{ live.badge }}</span>
            }
            <ion-icon class="more-row__go" name="chevron-forward-outline" aria-hidden="true" />
          </button>
          @if (lock && explained() === row.id) {
          <p class="more-row__why" role="status">{{ lock }}</p>
          } }
        </div>
      </section>
      }
    </main>
  </ion-content>`,
  styles: [
    `
      .more-row {
        min-height: 68px;
        cursor: pointer;
      }
      .more-row__go {
        flex: 0 0 auto;
        font-size: 18px;
        color: var(--v2-muted);
      }
      .more-row__badge {
        flex: 0 0 auto;
        white-space: nowrap;
      }
      .more-row__lock {
        flex: 0 0 auto;
        font-size: 15px;
        color: var(--v2-muted);
      }
      .more-row.is-locked .v2-row__title,
      .more-row.is-locked .v2-tile {
        color: var(--v2-muted);
      }
      /* La fila bloqueada no pierde su separador cuando es la última: debajo va la explicación */
      .more-row__why {
        margin: 0;
        padding: 12px 14px;
        margin-bottom: 10px;
        border-radius: 16px;
        background: var(--v2-bg);
        color: var(--v2-sub);
        font-size: 13px;
        line-height: 1.4;
      }
    `,
  ],
})
export class MorePage {
  private router = inject(Router);
  private summary = inject(PortalSummaryService);

  /** Fila bloqueada cuya explicación está a la vista. */
  readonly explained = signal<RowId | null>(null);

  readonly groups: { title: string; rows: MoreRow[] }[] = [
    {
      title: 'Tu oficina',
      rows: [
        { id: 'requests', title: 'Solicitudes', meta: 'Documentos y formularios que te pidió tu oficina', icon: 'clipboard-outline', tone: '', link: ['/portal/requests'], section: 'requests' },
        { id: 'documents', title: 'Documentos', meta: 'Tus archivos con la oficina', icon: 'folder-open-outline', tone: 'lilac', link: ['/portal/documents'], section: 'documents' },
        { id: 'finances', title: 'Finanzas', meta: 'Estados de cuenta', icon: 'card-outline', tone: 'mint', link: ['/portal/finances'], section: 'finances' },
        { id: 'calendar', title: 'Calendario', meta: 'Citas y fechas importantes', icon: 'calendar-outline', tone: 'butter', link: ['/portal/calendar'], section: 'calendar' },
      ],
    },
    {
      title: 'Comunicación',
      rows: [
        { id: 'meetings', title: 'Reuniones', meta: 'Videollamadas con tu oficina', icon: 'videocam-outline', tone: 'lilac', link: ['/communication'], query: { section: 'meetings' }, section: 'meetings' },
        { id: 'calls', title: 'Llamadas', meta: 'Historial de llamadas', icon: 'call-outline', tone: 'mint', link: ['/communication'], query: { section: 'calls' }, section: 'calls' },
        { id: 'notifications', title: 'Notificaciones', meta: 'Novedades de tu oficina', icon: 'notifications-outline', tone: 'butter', link: ['/communication'], query: { section: 'notifications' } },
        { id: 'support', title: 'Soporte', meta: 'Ayuda con tu cuenta', icon: 'help-buoy-outline', tone: 'rose', link: ['/portal/support'], section: 'support' },
      ],
    },
    {
      title: 'Tu cuenta',
      rows: [
        { id: 'profile', title: 'Perfil y vehículos', meta: 'Tu cuenta, vehículos y tracking', icon: 'person-outline', tone: 'neutral', link: ['/tabs/profile'] },
        { id: 'settings', title: 'Ajustes', meta: 'Preferencias de la app', icon: 'settings-outline', tone: 'neutral', link: ['/tabs/settings'] },
      ],
    },
  ];

  constructor() {
    addIcons({
      calendarOutline,
      callOutline,
      cardOutline,
      chevronForwardOutline,
      clipboardOutline,
      folderOpenOutline,
      helpBuoyOutline,
      lockClosed,
      notificationsOutline,
      personOutline,
      settingsOutline,
      videocamOutline,
    });
  }

  /** Las pestañas siguen vivas al cambiar de una a otra: al volver se refrescan los contadores. */
  ionViewWillEnter(): void {
    this.explained.set(null);
    void this.summary.refresh();
  }

  async refresh(event: Event): Promise<void> {
    await this.summary.refresh();
    void (event.target as HTMLIonRefresherElement | null)?.complete();
  }

  /** Por qué la sección no está disponible para la cuenta; null = disponible. */
  lockOf(row: MoreRow): string | null {
    return row.section ? this.summary.lockMessage(row.section) : null;
  }

  /** Subtítulo e insignia de la fila con lo último que se sabe; sin dato, la descripción fija. */
  liveOf(row: MoreRow): RowLive {
    const s = this.summary;
    switch (row.id) {
      case 'requests': {
        if (!s.loaded() || s.requestsState() !== 'ready') return { meta: row.meta };
        const c = s.counts();
        const p = s.progress();
        if (p.total === 0) return { meta: 'Sin solicitudes de tu oficina' };
        const parts: string[] = [];
        if (c.pendingDocuments > 0) parts.push(`${c.pendingDocuments} por enviar`);
        if (c.pendingForms > 0) parts.push(plural(c.pendingForms, 'formulario', 'formularios'));
        if (c.returnedForms > 0) parts.push(`${c.returnedForms} con cambios`);
        if (c.rejectedDocuments > 0)
          parts.push(plural(c.rejectedDocuments, 'no aceptada', 'no aceptadas'));
        return {
          meta: parts.length ? parts.join(' · ') : `Al día · ${p.completed} de ${p.total} completas`,
          badge: c.todo > 0 ? `${c.todo} por hacer` : undefined,
        };
      }
      case 'documents': {
        const count = s.documents();
        if (count === null) return { meta: row.meta };
        return { meta: count === '1' ? '1 archivo' : `${count} archivos` };
      }
      case 'calendar': {
        const next = s.nextEvent();
        if (next) return { meta: next.title ? `${next.when} · ${next.title}` : next.when };
        return { meta: s.calendarReady() ? 'Sin citas próximas' : row.meta };
      }
      case 'meetings': {
        const live = s.liveMeetings();
        return live > 0 ? { meta: row.meta, badge: `${live} en vivo`, badgeTone: 'mint' } : { meta: row.meta };
      }
      case 'calls': {
        const missed = s.missedCalls();
        return missed > 0
          ? { meta: row.meta, badge: plural(missed, 'perdida', 'perdidas'), badgeTone: 'rose' }
          : { meta: row.meta };
      }
      case 'notifications': {
        const unread = s.unreadNotifications();
        return unread > 0 ? { meta: row.meta, badge: `${unread} sin leer` } : { meta: row.meta };
      }
      case 'support': {
        const replies = s.unreadSupport();
        return replies > 0
          ? { meta: row.meta, badge: plural(replies, 'respuesta', 'respuestas') }
          : { meta: row.meta };
      }
      default:
        return { meta: row.meta };
    }
  }

  open(row: MoreRow) {
    // Una sección bloqueada no se abre: explica por qué no está disponible.
    if (this.lockOf(row)) {
      this.explained.update((current) => (current === row.id ? null : row.id));
      return;
    }
    if (row.id === 'calls') this.summary.markCallsSeen();
    void this.router.navigate(row.link, row.query ? { queryParams: row.query } : undefined);
  }
}
