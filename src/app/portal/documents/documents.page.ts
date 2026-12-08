import { Component, ElementRef, OnDestroy, ViewChild, computed, inject, signal } from '@angular/core';
import { ActivatedRoute } from '@angular/router';
import { IonBackButton, IonContent, IonIcon, IonModal, IonRefresher, IonRefresherContent, NavController } from '@ionic/angular';

import {
  Anio,
  Archivo,
  Coleccion,
  ICONO_COLECCION,
  TITULO_COLECCION,
  TITULO_CORTO_COLECCION,
  anioCorto,
  anioId,
  anioLargo,
  conteos,
  cuentaArchivos,
  fechaRelativa,
  ordenar,
  pestanasAnio,
  resumenAnio,
} from './documents.models';
import { DocumentosService } from './documents.service';
import { ESTILOS_DOCUMENTOS, FilaDocumentoComponent, registrarIconosDocumentos } from './documents.shared';
import { EnviarDocumentosComponent } from './send-documents.component';

interface Mosaico {
  id: string;
  icono: string;
  titulo: string;
  etiqueta: string;
  cuenta: number;
  tono: string;
  coleccion: Coleccion | null;
}

const RECIENTES_VISIBLES = 5;

/**
 * Documentos — la "bóveda" del cliente con su oficina (lo mismo que `PantallaDocumentos` en el iPhone):
 * tarjetas de vidrio con el resumen de cada año fiscal, píldoras de año, y una hoja blanca con las
 * colecciones, los archivos recientes y "Enviar documentos".
 */
@Component({
  selector: 'app-portal-documents',
  standalone: true,
  imports: [IonContent, IonBackButton, IonIcon, IonModal, IonRefresher, IonRefresherContent, FilaDocumentoComponent, EnviarDocumentosComponent],
  template: `<ion-content class="v2-content" [fullscreen]="true">
      <ion-refresher slot="fixed" (ionRefresh)="refrescar($event)">
        <ion-refresher-content />
      </ion-refresher>
      <main class="v2-page inicio">
        <div class="portal-top">
          <ion-back-button class="portal-back" defaultHref="/tabs/more" text="" icon="arrow-back" aria-label="Volver" />
          <button
            type="button"
            class="v2-glass-btn"
            aria-label="Buscar documentos"
            [disabled]="servicio.disponibilidad() !== 'disponible'"
            (click)="buscar()"
          >
            <ion-icon name="search-outline" aria-hidden="true" />
          </button>
        </div>
        <header class="v2-header">
          <div class="v2-header__text">
            <p class="v2-subtitle">Tus archivos con la oficina</p>
            <h1 class="v2-title inicio__titulo">Documentos</h1>
          </div>
        </header>

        @if (servicio.disponibilidad() !== 'disponible') {
          <div class="v2-card">
            <div class="v2-empty">
              <ion-icon name="lock-closed-outline" aria-hidden="true" />
              <h3>Documentos no está disponible</h3>
              <p>
                {{
                  servicio.disponibilidad() === 'plan'
                    ? 'Documentos no está disponible para tu cuenta. Contacta a tu oficina si lo necesitas.'
                    : 'Tu oficina no te ha dado acceso a documentos.'
                }}
              </p>
            </div>
          </div>
        } @else {
          @switch (servicio.estadoArchivos().fase) {
            @case ('cargando') {
              <div class="inicio__cargando" role="status" aria-label="Cargando tus documentos">
                <div class="v2-skeleton inicio__esqueleto-tarjeta"></div>
                <div class="v2-skeleton inicio__esqueleto-chip"></div>
                @for (i of [1, 2, 3, 4]; track i) {
                  <div class="v2-skeleton"></div>
                }
              </div>
            }
            @case ('error') {
              <div class="v2-banner" role="alert">
                <ion-icon name="alert-circle-outline" aria-hidden="true" />
                <span>{{ servicio.estadoArchivos().mensaje }}</span>
              </div>
              <button type="button" class="v2-btn v2-btn--ghost v2-btn--sm doc-retry" (click)="servicio.cargar()">Reintentar</button>
            }
            @default {
              <div #carril class="anios" (scroll)="alDeslizar()">
                @for (resumen of resumenes(); track anioId(resumen.anio)) {
                  <article class="v2-glass-card anios__tarjeta" [class.anios__tarjeta--unica]="resumenes().length === 1">
                    <span class="anios__etiqueta"><ion-icon name="folder-outline" aria-hidden="true" />{{ anioLargo(resumen.anio) }}</span>
                    <div>
                      <p class="anios__sub">
                        {{ resumen.anio === 'todos' ? 'Archivos en total' : resumen.anio === 'sin' ? 'Archivos sin año' : 'Archivos este año' }}
                      </p>
                      <p class="anios__cifra">
                        <strong>{{ resumen.cuenta }}{{ resumen.anio === 'todos' && servicio.hayMasEnServidor() ? '+' : '' }}</strong>
                        @if (resumen.anio !== 'todos') {
                          <span>de {{ resumen.total }}{{ servicio.hayMasEnServidor() ? '+' : '' }} en total</span>
                        }
                      </p>
                    </div>
                    <dl class="anios__datos">
                      <div>
                        <dt>Último agregado</dt>
                        <dd>{{ resumen.ultimoAgregado ? fechaRelativa(resumen.ultimoAgregado) : '—' }}</dd>
                      </div>
                      <div>
                        <dt>Necesitan atención</dt>
                        <dd>{{ resumen.necesitanAtencion === 0 ? 'Ninguno' : cuentaArchivos(resumen.necesitanAtencion) }}</dd>
                      </div>
                    </dl>
                  </article>
                }
              </div>

              <div class="pildoras">
                <div class="v2-chips pildoras__lista" role="group" aria-label="Año fiscal">
                  @for (pestana of pestanas(); track anioId(pestana.anio)) {
                    <button
                      type="button"
                      class="v2-chip"
                      [class.is-active]="pestana.anio === anioActivo()"
                      [attr.aria-pressed]="pestana.anio === anioActivo()"
                      [attr.aria-label]="anioLargo(pestana.anio) + ', ' + cuentaArchivos(pestana.cuenta)"
                      (click)="elegirAnio(pestana.anio)"
                    >
                      {{ anioCorto(pestana.anio) }}
                    </button>
                  }
                </div>
                @if (servicio.puedeEnviar()) {
                  <button type="button" class="pildoras__enviar" aria-label="Enviar documentos" (click)="abrirEnvio()">
                    <ion-icon name="arrow-up-outline" aria-hidden="true" />
                  </button>
                }
              </div>

              <section class="v2-sheet inicio__hoja">
                <div class="hoja__cabecera">
                  <button type="button" class="hoja__lista" aria-label="Ver todos los documentos" (click)="verColeccion('todos')">
                    <ion-icon name="list-outline" aria-hidden="true" />
                  </button>
                  <h2 class="hoja__titulo">Colecciones</h2>
                  <span class="hoja__hueco"></span>
                </div>

                <div class="mosaicos">
                  @for (mosaico of mosaicos(); track mosaico.id) {
                    <button
                      type="button"
                      class="mosaico"
                      [class]="'mosaico ' + mosaico.tono"
                      [attr.aria-label]="mosaico.etiqueta + ', ' + mosaico.cuenta"
                      (click)="abrirMosaico(mosaico)"
                    >
                      <ion-icon [name]="mosaico.icono" aria-hidden="true" />
                      <span>{{ mosaico.titulo }} · {{ mosaico.cuenta }}</span>
                    </button>
                  }
                </div>

                @if (!servicio.archivos().length) {
                  <div class="v2-empty">
                    <ion-icon name="folder-outline" aria-hidden="true" />
                    <h3>Aún no hay documentos</h3>
                    <p>Tu oficina compartirá archivos aquí.</p>
                  </div>
                } @else if (!recientes().length) {
                  <div class="v2-empty">
                    <ion-icon name="calendar-outline" aria-hidden="true" />
                    <h3>{{ anioActivo() === 'sin' ? 'No hay archivos sin año fiscal' : 'No hay archivos de ' + anioCorto(anioActivo()) }}</h3>
                  </div>
                } @else {
                  <div>
                    <h3 class="hoja__recientes">Recientes</h3>
                    @for (archivo of recientesVisibles(); track archivo.id) {
                      <app-fila-documento
                        [archivo]="archivo"
                        [solicitud]="servicio.vinculos().get(archivo.id)?.title ?? null"
                        (abrir)="abrirArchivo(archivo)"
                      />
                    }
                    @if (recientes().length > recientesVisibles().length) {
                      <button type="button" class="hoja__ver-todos" (click)="verColeccion('todos')">
                        Ver los {{ recientes().length }}{{ anioActivo() === 'todos' && servicio.hayMasEnServidor() ? '+' : '' }} archivos
                      </button>
                    }
                  </div>
                }

                @if (servicio.puedeEnviar()) {
                  <button type="button" class="v2-btn" (click)="abrirEnvio()">
                    <ion-icon name="arrow-up-outline" aria-hidden="true" />Enviar documentos
                  </button>
                } @else {
                  <div class="v2-banner info">
                    <ion-icon name="lock-closed-outline" aria-hidden="true" />
                    <span>{{
                      servicio.puedeSubir()
                        ? 'Tu oficina desactivó el envío de documentos para tu cuenta.'
                        : 'Tu oficina no ha habilitado el envío de documentos para ti.'
                    }}</span>
                  </div>
                }
              </section>
            }
          }
        }
      </main>
    </ion-content>

    <ion-modal [isOpen]="enviando()" [canDismiss]="!envioOcupado()" (didDismiss)="alCerrarEnvio()">
      <ng-template>
        <app-enviar-documentos [solicitud]="solicitudInicial" (cerrar)="enviando.set(false)" (ocupado)="envioOcupado.set($event)" />
      </ng-template>
    </ion-modal>`,
  styles: [
    ESTILOS_DOCUMENTOS,
    `
      .inicio {
        padding-bottom: 0;
      }
      .inicio__titulo {
        font-size: 40px;
        font-weight: 400;
        letter-spacing: -1.4px;
      }
      .inicio__cargando {
        display: flex;
        flex-direction: column;
        gap: 12px;
        padding-bottom: 28px;
      }
      .inicio__esqueleto-tarjeta {
        min-height: 190px;
        border-radius: 28px;
      }
      .inicio__esqueleto-chip {
        min-height: 40px;
        border-radius: 20px;
      }
      .anios {
        display: flex;
        gap: 12px;
        margin: -12px calc(-1 * var(--v2-gutter)) -36px;
        padding: 12px var(--v2-gutter) 32px;
        overflow-x: auto;
        scroll-snap-type: x mandatory;
        scroll-padding: 0 var(--v2-gutter);
        scrollbar-width: none;
      }
      .anios::-webkit-scrollbar {
        display: none;
      }
      .anios__tarjeta {
        flex: 0 0 auto;
        width: max(240px, calc(100% - 44px));
        scroll-snap-align: start;
        display: flex;
        flex-direction: column;
        gap: 14px;
      }
      .anios__tarjeta--unica {
        width: 100%;
      }
      .anios__etiqueta {
        display: inline-flex;
        align-items: center;
        gap: 8px;
        font-size: 14px;
        font-weight: 600;
      }
      .anios__etiqueta ion-icon {
        font-size: 18px;
      }
      .anios__sub {
        margin: 0;
        font-size: 14px;
        font-weight: 500;
        color: var(--v2-sub);
      }
      .anios__cifra {
        display: flex;
        align-items: baseline;
        flex-wrap: wrap;
        gap: 8px;
        margin: 2px 0 0;
        font-size: 14px;
        font-weight: 500;
        color: var(--v2-sub);
      }
      .anios__cifra strong {
        font-size: 44px;
        line-height: 1.05;
        font-weight: 500;
        letter-spacing: -1.6px;
        color: var(--v2-ink);
      }
      .anios__datos {
        display: flex;
        gap: 12px;
        margin: 0;
      }
      .anios__datos > div {
        flex: 1 1 0;
        min-width: 0;
      }
      .anios__datos dt {
        font-size: 12px;
        font-weight: 600;
        color: var(--v2-sub);
      }
      .anios__datos dd {
        margin: 2px 0 0;
        font-size: 15px;
        font-weight: 600;
      }
      .pildoras {
        display: flex;
        align-items: center;
        gap: 8px;
        margin-right: calc(-1 * var(--v2-gutter));
        padding-right: var(--v2-gutter);
      }
      .pildoras__lista {
        flex: 1 1 auto;
        min-width: 0;
        padding-right: 20px;
        -webkit-mask-image: linear-gradient(90deg, #000 0, #000 88%, transparent 100%);
        mask-image: linear-gradient(90deg, #000 0, #000 88%, transparent 100%);
      }
      .pildoras__enviar {
        flex: 0 0 auto;
        display: flex;
        align-items: center;
        justify-content: center;
        width: 44px;
        height: 44px;
        border: 0;
        border-radius: 22px;
        background: var(--v2-primary);
        color: #fff;
        font-size: 20px;
      }
      .inicio__hoja {
        flex: 1 1 auto;
        margin: 0 calc(-1 * var(--v2-gutter));
        padding-bottom: calc(var(--ion-safe-area-bottom, 0px) + 24px);
      }
      .hoja__cabecera {
        display: flex;
        align-items: center;
      }
      .hoja__lista,
      .hoja__hueco {
        flex: 0 0 auto;
        width: 44px;
        height: 44px;
      }
      .hoja__lista {
        display: flex;
        align-items: center;
        justify-content: center;
        border: 0;
        background: none;
        color: var(--v2-ink);
        font-size: 22px;
      }
      .hoja__titulo {
        flex: 1 1 auto;
        margin: 0;
        text-align: center;
        font-size: 18px;
        font-weight: 600;
        letter-spacing: -0.3px;
      }
      .mosaicos {
        display: grid;
        grid-template-columns: repeat(3, minmax(0, 1fr));
        gap: 8px;
      }
      .mosaico {
        display: flex;
        flex-direction: column;
        align-items: flex-start;
        justify-content: space-between;
        gap: 14px;
        min-height: 88px;
        padding: 12px;
        border: 0;
        border-radius: 16px;
        background: var(--v2-sky);
        color: var(--v2-sky-ink);
        font-family: inherit;
        font-size: 13px;
        font-weight: 600;
        line-height: 1.25;
        text-align: left;
        overflow-wrap: anywhere;
      }
      .mosaico ion-icon {
        font-size: 20px;
      }
      .mosaico:active {
        filter: brightness(0.96);
      }
      .mosaico.mint {
        background: var(--v2-mint);
        color: var(--v2-mint-ink);
      }
      .mosaico.lilac {
        background: var(--v2-lilac);
        color: var(--v2-lilac-ink);
      }
      .mosaico.butter {
        background: var(--v2-butter);
        color: var(--v2-butter-ink);
      }
      .mosaico.rose {
        background: var(--v2-rose);
        color: var(--v2-rose-ink);
      }
      .mosaico.neutral {
        background: var(--v2-bg);
        color: var(--v2-ink);
      }
      .hoja__recientes {
        margin: 0 0 4px;
        font-size: 14px;
        font-weight: 600;
        color: var(--v2-muted);
      }
      .hoja__ver-todos {
        display: block;
        width: 100%;
        min-height: 44px;
        border: 0;
        background: none;
        font-family: inherit;
        font-size: 14px;
        font-weight: 600;
        color: var(--v2-primary);
      }
    `,
  ],
})
export class DocumentosPage implements OnDestroy {
  protected readonly servicio = inject(DocumentosService);
  private readonly nav = inject(NavController);
  private readonly ruta = inject(ActivatedRoute);

  @ViewChild('carril') private carril?: ElementRef<HTMLElement>;

  /** null hasta que la persona elige: entonces manda el año más reciente. */
  private readonly anio = signal<Anio | null>(null);
  protected readonly enviando = signal(false);
  protected readonly envioOcupado = signal(false);
  /** Solicitud preseleccionada al abrir con `?send=1&request=<id>` (desde Solicitudes). */
  protected solicitudInicial: string | null = null;
  private envioPedido = false;
  private reloj: ReturnType<typeof setTimeout> | null = null;

  protected readonly anioId = anioId;
  protected readonly anioCorto = anioCorto;
  protected readonly anioLargo = anioLargo;
  protected readonly fechaRelativa = fechaRelativa;
  protected readonly cuentaArchivos = cuentaArchivos;

  protected readonly pestanas = computed(() => pestanasAnio(this.servicio.archivos()));
  protected readonly anioActivo = computed<Anio>(() => {
    const elegido = this.anio();
    const pestanas = this.pestanas();
    return elegido !== null && pestanas.some((p) => p.anio === elegido) ? elegido : (pestanas[0]?.anio ?? 'todos');
  });
  protected readonly resumenes = computed(() => this.pestanas().map((p) => resumenAnio(this.servicio.archivos(), p.anio)));
  protected readonly recientes = computed(() => ordenar(this.servicio.archivosDe(this.anioActivo(), 'todos'), 'recientes'));
  protected readonly recientesVisibles = computed(() => this.recientes().slice(0, RECIENTES_VISIBLES));

  protected readonly mosaicos = computed<Mosaico[]>(() => {
    const cuentas = conteos(this.servicio.archivos(), this.anioActivo(), this.servicio.vinculos());
    const de = (coleccion: Coleccion, tono: string): Mosaico => ({
      id: coleccion,
      icono: ICONO_COLECCION[coleccion],
      titulo: TITULO_CORTO_COLECCION[coleccion],
      etiqueta: TITULO_COLECCION[coleccion],
      cuenta: cuentas[coleccion],
      tono,
      coleccion,
    });
    return [
      de('recientes', ''),
      de('firmados', 'mint'),
      {
        id: 'carpetas',
        icono: 'folder-outline',
        titulo: 'Carpetas',
        etiqueta: 'Carpetas',
        cuenta: this.servicio.carpetasRaiz().length,
        tono: 'lilac',
        coleccion: null,
      },
      de('solicitudes', 'neutral'),
      de('correo', 'neutral'),
      de('atencion', 'rose'),
      de('formularios', 'butter'),
    ];
  });

  constructor() {
    registrarIconosDocumentos();
  }

  async ionViewWillEnter(): Promise<void> {
    const parametros = this.ruta.snapshot.queryParamMap;
    await this.servicio.cargar();
    if (!this.envioPedido && parametros.get('send') === '1' && this.servicio.puedeEnviar() && this.servicio.disponibilidad() === 'disponible') {
      this.envioPedido = true;
      this.solicitudInicial = parametros.get('request');
      this.enviando.set(true);
    }
  }

  ngOnDestroy(): void {
    if (this.reloj) clearTimeout(this.reloj);
  }

  protected async refrescar(evento: Event): Promise<void> {
    await this.servicio.cargar();
    await (evento.target as HTMLIonRefresherElement).complete();
  }

  protected elegirAnio(anio: Anio): void {
    this.anio.set(anio);
    const carril = this.carril?.nativeElement;
    const indice = this.pestanas().findIndex((p) => p.anio === anio);
    const tarjeta = carril?.children.item(indice) as HTMLElement | null;
    const primera = carril?.children.item(0) as HTMLElement | null;
    if (carril && tarjeta && primera) carril.scrollTo({ left: tarjeta.offsetLeft - primera.offsetLeft, behavior: 'smooth' });
  }

  /** Al soltar el carrusel, el año activo es el de la tarjeta que quedó alineada. */
  protected alDeslizar(): void {
    if (this.reloj) clearTimeout(this.reloj);
    this.reloj = setTimeout(() => {
      const carril = this.carril?.nativeElement;
      if (!carril || !carril.children.length) return;
      const origen = (carril.children.item(0) as HTMLElement).offsetLeft;
      let mejor = 0;
      let distancia = Infinity;
      for (let i = 0; i < carril.children.length; i++) {
        const d = Math.abs((carril.children.item(i) as HTMLElement).offsetLeft - origen - carril.scrollLeft);
        if (d < distancia) {
          distancia = d;
          mejor = i;
        }
      }
      const pestana = this.pestanas()[mejor];
      if (pestana && pestana.anio !== this.anioActivo()) this.anio.set(pestana.anio);
    }, 140);
  }

  protected buscar(): void {
    void this.nav.navigateForward('/portal/documents/list', { queryParams: { c: 'todos', y: 'todos', q: '1' } });
  }

  protected verColeccion(coleccion: Coleccion): void {
    void this.nav.navigateForward('/portal/documents/list', { queryParams: { c: coleccion, y: anioId(this.anioActivo()) } });
  }

  protected abrirMosaico(mosaico: Mosaico): void {
    if (mosaico.coleccion) this.verColeccion(mosaico.coleccion);
    else void this.nav.navigateForward('/portal/documents/folders');
  }

  protected abrirArchivo(archivo: Archivo): void {
    void this.nav.navigateForward(['/portal/documents/file', archivo.id]);
  }

  protected abrirEnvio(): void {
    this.solicitudInicial = null;
    this.enviando.set(true);
  }

  protected alCerrarEnvio(): void {
    this.enviando.set(false);
    this.envioOcupado.set(false);
    void this.servicio.recargarArchivos();
  }
}
