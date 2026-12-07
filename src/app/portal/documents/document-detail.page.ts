import { Component, OnInit, computed, inject, signal } from '@angular/core';
import { ActivatedRoute } from '@angular/router';
import { Browser } from '@capacitor/browser';
import { AlertController, IonBackButton, IonContent, IonIcon, IonModal } from '@ionic/angular';

import { InfinityLoaderComponent } from '../../shared/infinity-loader.component';
import {
  Archivo,
  EstadoCarga,
  ICONO_TIPO,
  MENSAJES,
  categoria,
  esImagenVisible,
  estaDisponible,
  estaPendiente,
  estadoVisible,
  estadoHttp,
  fechaCorta,
  fechaLarga,
  formatoBytes,
  mensajeError,
  tipoVisible,
  ubicacion,
} from './documents.models';
import { DocumentosService } from './documents.service';
import { ESTILOS_DOCUMENTOS, registrarIconosDocumentos } from './documents.shared';

const INSIGNIA: Record<string, string> = { info: '', aviso: 'butter', peligro: 'rose', exito: 'mint' };

/**
 * Detalle de un archivo (lo mismo que `PantallaDetalleArchivo` en el iPhone): datos (año fiscal, ubicación,
 * fecha, revisión de seguridad, solicitud vinculada) y las acciones Abrir y Descargar, con sus bloqueos
 * cuando la oficina los desactiva. Las imágenes se ven dentro de la app; el resto se abre con el navegador
 * del sistema usando el enlace firmado y temporal del servidor.
 */
@Component({
  selector: 'app-portal-document-detail',
  standalone: true,
  imports: [IonContent, IonBackButton, IonIcon, IonModal, InfinityLoaderComponent],
  template: `<ion-content class="v2-content" [fullscreen]="true">
      <main class="v2-page">
        <div class="doc-bar">
          <ion-back-button class="portal-back" defaultHref="/portal/documents" text="" icon="arrow-back" aria-label="Volver" />
          <h1 class="doc-bar__title">Detalle del archivo</h1>
          <div class="doc-bar__end"></div>
        </div>

        @if (archivo(); as a) {
          <div class="v2-card detalle__cabecera">
            <span class="v2-tile round neutral detalle__icono" aria-hidden="true"><ion-icon [name]="icono()" /></span>
            <strong class="detalle__nombre">{{ a.originalName }}</strong>
            <span class="detalle__meta">{{ resumen() }}</span>
            @if (estado(); as e) {
              <span class="v2-badge" [class]="'v2-badge ' + insignia(e.tono)">{{ e.texto }}</span>
            }
          </div>

          <section class="detalle__acciones">
            <button type="button" class="v2-btn" [disabled]="!!sinVista() || !!enCurso()" (click)="abrir(a)">
              @if (enCurso() === 'abrir') {
                <app-infinity-loader [size]="28" [light]="true" />
              } @else {
                <ion-icon [name]="sinVista() ? 'lock-closed-outline' : 'open-outline'" aria-hidden="true" />
              }
              Abrir
            </button>
            <button type="button" class="v2-btn v2-btn--ghost v2-btn--sm" [disabled]="!!sinDescarga() || !!enCurso()" (click)="descargar(a)">
              @if (enCurso() === 'descargar') {
                <app-infinity-loader [size]="28" />
              } @else {
                <ion-icon [name]="sinDescarga() ? 'lock-closed-outline' : 'download-outline'" aria-hidden="true" />
              }
              Descargar
            </button>
            <!-- El motivo del bloqueo, a la vista. -->
            @if (sinVista() ?? sinDescarga(); as motivo) {
              <p class="doc-note detalle__motivo">
                <ion-icon [name]="disponible() ? 'lock-closed-outline' : 'time-outline'" aria-hidden="true" />{{ motivo }}
              </p>
            }
          </section>

          @if (aviso(); as mensaje) {
            <div class="v2-banner" role="alert">
              <ion-icon name="alert-circle-outline" aria-hidden="true" />
              <span>{{ mensaje }}</span>
            </div>
          }

          <dl class="v2-list-card detalle__datos">
            <div class="v2-row">
              <dt>Año fiscal</dt>
              <dd>{{ a.taxYear ?? 'Ninguno' }}</dd>
            </div>
            <div class="v2-row">
              <dt>Ubicación</dt>
              <dd>{{ ubicacionDe(a) }}</dd>
            </div>
            <div class="v2-row">
              <dt>Agregado</dt>
              <dd>{{ fechaLarga(a.creado) }}</dd>
            </div>
            <div class="v2-row">
              <dt>Revisión de seguridad</dt>
              <dd>{{ revision() }}</dd>
            </div>
            <div class="v2-row">
              <dt>Solicitud vinculada</dt>
              <dd>{{ servicio.vinculos().get(a.id)?.title ?? 'Ninguna' }}</dd>
            </div>
          </dl>

          <p class="doc-note">Los archivos vienen de tu oficina y de ti.</p>
        } @else {
          @switch (carga().fase) {
            @case ('error') {
              <div class="v2-banner" role="alert">
                <ion-icon name="alert-circle-outline" aria-hidden="true" />
                <span>{{ carga().mensaje }}</span>
              </div>
              @if (!sinAcceso()) {
                <button type="button" class="v2-btn v2-btn--ghost v2-btn--sm doc-retry" (click)="cargar()">Reintentar</button>
              }
            }
            @default {
              <div class="detalle__cargando" role="status" aria-label="Cargando el archivo">
                <div class="v2-skeleton detalle__esqueleto"></div>
                <div class="v2-skeleton"></div>
                <div class="v2-skeleton detalle__esqueleto"></div>
              </div>
            }
          }
        }
      </main>
    </ion-content>

    <ion-modal [isOpen]="!!imagen()" (didDismiss)="cerrarImagen()">
      <ng-template>
        <div class="doc-modal visor">
          <header class="doc-modal__head">
            <div class="doc-modal__title-row">
              <h2 class="doc-modal__title">{{ archivo()?.originalName }}</h2>
              <button type="button" class="doc-modal__close" aria-label="Cerrar" (click)="cerrarImagen()">
                <ion-icon name="close-outline" aria-hidden="true" />
              </button>
            </div>
          </header>
          <div class="visor__lienzo">
            @if (imagenFallida()) {
              <div class="v2-empty">
                <ion-icon name="eye-off-outline" aria-hidden="true" />
                <h3>Sin vista previa</h3>
                <p>{{ vistaPreviaFallida }}</p>
              </div>
            } @else {
              @if (!imagenLista()) {
                <app-infinity-loader [size]="72" />
              }
              <!-- Sin menú contextual: cuando la oficina solo deja ver, no se ofrece "guardar imagen". -->
              <img
                [src]="imagen()"
                [alt]="archivo()?.originalName"
                [class.is-lista]="imagenLista()"
                draggable="false"
                (load)="imagenLista.set(true)"
                (error)="imagenFallida.set(true)"
                (contextmenu)="$event.preventDefault()"
              />
            }
          </div>
        </div>
      </ng-template>
    </ion-modal>`,
  styles: [
    ESTILOS_DOCUMENTOS,
    `
      .detalle__cabecera {
        display: flex;
        flex-direction: column;
        align-items: center;
        gap: 12px;
        padding: 24px 16px;
        text-align: center;
      }
      .detalle__icono {
        width: 64px;
        height: 64px;
        border-radius: 32px;
      }
      .detalle__icono ion-icon {
        font-size: 28px;
      }
      .detalle__nombre {
        font-size: 16px;
        font-weight: 600;
        line-height: 1.3;
        overflow-wrap: anywhere;
      }
      .detalle__meta {
        font-size: 13px;
        line-height: 1.4;
        color: var(--v2-muted);
      }
      .detalle__acciones {
        display: flex;
        flex-direction: column;
        gap: 8px;
      }
      .detalle__motivo {
        display: flex;
        align-items: flex-start;
        gap: 6px;
        padding-top: 4px;
      }
      .detalle__motivo ion-icon {
        flex: 0 0 auto;
        margin-top: 2px;
        font-size: 14px;
      }
      .detalle__datos {
        margin: 0;
      }
      .detalle__datos .v2-row {
        justify-content: space-between;
        align-items: baseline;
        min-height: 48px;
      }
      .detalle__datos dt {
        flex: 0 0 auto;
        font-size: 15px;
        font-weight: 500;
        color: var(--v2-ink);
      }
      .detalle__datos dd {
        margin: 0;
        min-width: 0;
        text-align: right;
        font-size: 14px;
        color: var(--v2-muted);
        overflow-wrap: anywhere;
      }
      .detalle__cargando {
        display: flex;
        flex-direction: column;
        gap: 12px;
      }
      .detalle__esqueleto {
        min-height: 180px;
      }
      .visor__lienzo {
        flex: 1 1 auto;
        min-height: 0;
        display: flex;
        align-items: center;
        justify-content: center;
        overflow: auto;
        padding-bottom: var(--ion-safe-area-bottom, 0px);
        background: var(--v2-bg);
      }
      .visor__lienzo img {
        display: none;
        max-width: 100%;
        max-height: 100%;
        object-fit: contain;
        -webkit-touch-callout: none;
        -webkit-user-select: none;
        user-select: none;
      }
      .visor__lienzo img.is-lista {
        display: block;
      }
    `,
  ],
})
export class DocumentoDetallePage implements OnInit {
  protected readonly servicio = inject(DocumentosService);
  private readonly ruta = inject(ActivatedRoute);
  private readonly alertas = inject(AlertController);

  private id = '';
  /** Copia traída con `GET /storage/files/{id}` cuando el archivo no está en las listas cargadas. */
  private readonly traido = signal<Archivo | null>(null);
  protected readonly carga = signal<EstadoCarga>({ fase: 'cargando' });
  protected readonly sinAcceso = signal(false);
  protected readonly enCurso = signal<'abrir' | 'descargar' | null>(null);
  protected readonly aviso = signal<string | null>(null);
  protected readonly imagen = signal<string | null>(null);
  protected readonly imagenLista = signal(false);
  protected readonly imagenFallida = signal(false);

  protected readonly vistaPreviaFallida = MENSAJES.vistaPreviaFallida;
  protected readonly fechaLarga = fechaLarga;
  protected readonly ubicacionDe = ubicacion;

  /** La versión más reciente: el servicio la actualiza mientras el antivirus trabaja. */
  protected readonly archivo = computed<Archivo | null>(() => this.servicio.archivos().find((a) => a.id === this.id) ?? this.traido());
  protected readonly estado = computed(() => {
    const a = this.archivo();
    return a ? estadoVisible(a) : null;
  });
  protected readonly icono = computed(() => ICONO_TIPO[categoria(this.archivo()?.originalName ?? '')]);
  protected readonly disponible = computed(() => {
    const a = this.archivo();
    return !!a && estaDisponible(a);
  });
  protected readonly resumen = computed(() => {
    const a = this.archivo();
    return a ? `${tipoVisible(a.originalName)} · ${formatoBytes(a.sizeBytes)} · ${ubicacion(a)}` : '';
  });
  protected readonly sinVista = computed(() => {
    const a = this.archivo();
    return a ? this.servicio.motivoSinVistaPrevia(a) : null;
  });
  protected readonly sinDescarga = computed(() => {
    const a = this.archivo();
    return a ? this.servicio.motivoSinDescarga(a) : null;
  });
  protected readonly revision = computed(() => {
    const a = this.archivo();
    if (!a) return '';
    if (estaDisponible(a)) return 'Aprobada' + (a.escaneado ? ` · ${fechaCorta(a.escaneado)}` : '');
    return this.estado()?.texto ?? 'Pendiente';
  });

  constructor() {
    registrarIconosDocumentos();
  }

  ngOnInit(): void {
    this.id = this.ruta.snapshot.paramMap.get('id') ?? '';
    this.traido.set(this.servicio.archivoConocido(this.id));
    void this.cargar();
  }

  protected insignia(tono: string): string {
    return INSIGNIA[tono] ?? '';
  }

  /** Trae el archivo si no se conoce, o lo refresca si el antivirus todavía lo revisa. */
  protected async cargar(): Promise<void> {
    const conocido = this.archivo();
    if (conocido && !estaPendiente(conocido)) return;
    if (!conocido) this.carga.set({ fase: 'cargando' });
    try {
      this.traido.set(await this.servicio.archivo(this.id));
      this.carga.set({ fase: 'listo' });
    } catch (error) {
      if (conocido) return;
      const prohibido = estadoHttp(error) === 403;
      this.sinAcceso.set(prohibido);
      this.carga.set({
        fase: 'error',
        mensaje: prohibido ? 'Tu oficina no te ha dado acceso a este archivo.' : mensajeError(error, 'No pudimos cargar este archivo.'),
      });
    }
  }

  /**
   * Imágenes: dentro de la app, con el enlace de visor (el servidor lo juzga con el permiso de vista previa).
   * Otros tipos: en el navegador del sistema, solo si además se permite descargar (el navegador deja guardar).
   */
  protected async abrir(a: Archivo): Promise<void> {
    if (!this.servicio.puedeVer(a) || this.enCurso()) return;
    const enLaApp = esImagenVisible(a.originalName);
    if (!enLaApp && !this.servicio.puedeBajar(a)) {
      await this.avisar(
        'Tu oficina solo permite ver este archivo, y en esta app la vista sin descarga funciona con imágenes. Ábrelo desde el portal web.',
      );
      return;
    }
    this.enCurso.set('abrir');
    this.aviso.set(null);
    try {
      const url = await this.servicio.urlDescarga(a.id, 'preview');
      if (enLaApp) {
        this.imagenLista.set(false);
        this.imagenFallida.set(false);
        this.imagen.set(url);
      } else {
        await Browser.open({ url });
      }
    } catch (error) {
      this.aviso.set(mensajeError(error, MENSAJES.vistaPreviaFallida));
    } finally {
      this.enCurso.set(null);
    }
  }

  protected async descargar(a: Archivo): Promise<void> {
    if (this.enCurso()) return;
    if (!this.servicio.puedeBajar(a)) {
      await this.avisar(this.servicio.motivoSinDescarga(a) ?? MENSAJES.descargaDesactivada);
      return;
    }
    this.enCurso.set('descargar');
    this.aviso.set(null);
    try {
      await Browser.open({ url: await this.servicio.urlDescarga(a.id, 'download') });
    } catch (error) {
      this.aviso.set(mensajeError(error, MENSAJES.descargaFallida));
    } finally {
      this.enCurso.set(null);
    }
  }

  protected cerrarImagen(): void {
    this.imagen.set(null);
  }

  private async avisar(mensaje: string): Promise<void> {
    const alerta = await this.alertas.create({ message: mensaje, buttons: ['Aceptar'] });
    await alerta.present();
  }
}
