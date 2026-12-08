import { Component, ElementRef, EventEmitter, Input, OnInit, Output, ViewChild, computed, inject, signal } from '@angular/core';
import { Camera, CameraResultType, CameraSource } from '@capacitor/camera';
import { ActionSheetController, IonIcon } from '@ionic/angular';

import { InfinityLoaderComponent } from '../../shared/infinity-loader.component';
import {
  DestinoEnvio,
  ICONO_TIPO,
  MENSAJES,
  PoliticaSubida,
  Solicitud,
  categoria,
  cuentaArchivos,
  fechaCorta,
  formatoBytes,
  mensajeError,
  pistaSubida,
  rechazoDefinitivo,
  rechazoPolitica,
  vencimiento,
} from './documents.models';
import { DocumentosService } from './documents.service';
import { ESTILOS_DOCUMENTOS, registrarIconosDocumentos } from './documents.shared';

type Fase = 'enCola' | 'subiendo' | 'escaneando' | 'enviado' | 'bloqueado' | 'revision' | 'fallido' | 'rechazado';

interface Elemento {
  id: number;
  archivo: File;
  fase: Fase;
  porcentaje: number;
  error: string | null;
  /** Bloqueado por la política de contenido (no por el antivirus). */
  porPolitica: boolean;
}

const TERMINADAS: Fase[] = ['enviado', 'bloqueado', 'revision', 'fallido', 'rechazado'];

/**
 * "Enviar documentos" en tres pasos, como en el iPhone: 1) agregar archivos (cámara, fotos o archivos),
 * 2) para qué son (una solicitud abierta u "Otra cosa": Documentos › año actual), 3) envío en secuencia
 * con progreso real por archivo. Sin solicitudes abiertas se salta el paso 2.
 * Va dentro de un `ion-modal`; quien lo abre escucha `cerrar` y `ocupado`.
 */
@Component({
  selector: 'app-enviar-documentos',
  standalone: true,
  imports: [IonIcon, InfinityLoaderComponent],
  template: `<div class="doc-modal">
    <header class="doc-modal__head">
      <div class="doc-modal__title-row">
        <h2 class="doc-modal__title">{{ titulo() }}</h2>
        <button type="button" class="doc-modal__close" aria-label="Cerrar" [disabled]="enviando()" (click)="cerrar.emit()">
          <ion-icon name="close-outline" aria-hidden="true" />
        </button>
      </div>
      <ol class="pasos">
        @for (marca of marcas(); track marca.numero) {
          <li
            class="pasos__paso"
            [class.is-actual]="paso() === marca.numero"
            [class.is-hecho]="paso() > marca.numero"
            [attr.aria-current]="paso() === marca.numero ? 'step' : null"
          >
            <span class="pasos__num" aria-hidden="true">
              @if (paso() > marca.numero) {
                <ion-icon name="checkmark" />
              } @else {
                {{ marca.visible }}
              }
            </span>
            <span class="pasos__nombre">{{ marca.nombre }}</span>
          </li>
        }
      </ol>
    </header>

    <div class="doc-modal__body">
      @switch (paso()) {
        @case (1) {
          <button type="button" class="zona" (click)="elegir()">
            <span class="v2-tile" aria-hidden="true"><ion-icon name="arrow-up-outline" /></span>
            <strong class="zona__titulo">Tomar una foto o elegir archivos</strong>
            <span class="zona__pista">{{ pista() }}</span>
          </button>
          <input #entradaFotos type="file" accept="image/*" multiple hidden (change)="alElegir($event)" />
          <input #entradaArchivos type="file" multiple hidden (change)="alElegir($event)" />

          @if (rechazados().length) {
            <div class="v2-banner" role="alert">
              <ion-icon name="alert-circle-outline" aria-hidden="true" />
              <span>
                @for (motivo of rechazados(); track $index) {
                  <span class="linea">{{ motivo }}</span>
                }
              </span>
            </div>
          }

          @if (cola().length) {
            <div>
              @for (elemento of cola(); track elemento.id) {
                <div class="v2-row">
                  <span class="v2-tile round neutral" aria-hidden="true"><ion-icon [name]="icono(elemento)" /></span>
                  <span class="v2-row__body">
                    <strong class="v2-row__title">{{ elemento.archivo.name }}</strong>
                    <span class="v2-row__meta">{{ tamano(elemento) }}</span>
                  </span>
                  <button type="button" class="quitar" [attr.aria-label]="'Quitar ' + elemento.archivo.name" (click)="quitar(elemento.id)">
                    <ion-icon name="close-outline" aria-hidden="true" />
                  </button>
                </div>
              }
            </div>
          }
        }
        @case (2) {
          <p class="ayuda">Vincúlalos a una solicitud para que tu oficina sepa qué son.</p>
          <div class="opciones" role="radiogroup" aria-label="¿Para qué son?">
            @for (solicitud of abiertas(); track solicitud.id) {
              <button
                type="button"
                class="opcion"
                role="radio"
                [class.is-elegida]="esDestino(solicitud.id)"
                [attr.aria-checked]="esDestino(solicitud.id)"
                (click)="destino.set({ tipo: 'solicitud', id: solicitud.id })"
              >
                <ion-icon [name]="esDestino(solicitud.id) ? 'radio-button-on-outline' : 'radio-button-off-outline'" aria-hidden="true" />
                <span class="opcion__texto">
                  <strong>{{ solicitud.title }}</strong>
                  <span [class]="solicitud.status === 'Submitted' ? 'tono-primario' : 'tono-aviso'">{{ detalle(solicitud) }}</span>
                </span>
              </button>
            }
            <button
              type="button"
              class="opcion"
              role="radio"
              [class.is-elegida]="destino().tipo === 'general'"
              [attr.aria-checked]="destino().tipo === 'general'"
              (click)="destino.set({ tipo: 'general' })"
            >
              <ion-icon [name]="destino().tipo === 'general' ? 'radio-button-on-outline' : 'radio-button-off-outline'" aria-hidden="true" />
              <span class="opcion__texto">
                <strong>Otra cosa</strong>
                <span>Se guarda en Documentos › {{ anio }}</span>
              </span>
            </button>
          </div>
          <p class="doc-note">Las solicitudes aceptadas, no aceptadas o canceladas están cerradas y no pueden recibir archivos.</p>
        }
        @default {
          <div>
            @for (elemento of cola(); track elemento.id) {
              <div class="v2-row envio">
                <span class="v2-tile round neutral" aria-hidden="true"><ion-icon [name]="icono(elemento)" /></span>
                <span class="v2-row__body">
                  <strong class="v2-row__title">{{ elemento.archivo.name }}</strong>
                  <span class="barra" aria-hidden="true"
                    ><span class="barra__avance" [class]="'barra__avance f-' + elemento.fase" [style.width.%]="avance(elemento)"></span
                  ></span>
                  <span class="envio__texto" [class]="'envio__texto f-' + elemento.fase">{{ texto(elemento) }}</span>
                </span>
                <span class="envio__final">
                  @switch (elemento.fase) {
                    @case ('enviado') {
                      <ion-icon class="ok" name="checkmark-circle" aria-hidden="true" />
                    }
                    @case ('bloqueado') {
                      <ion-icon class="mal" name="close-circle" aria-hidden="true" />
                    }
                    @case ('rechazado') {
                      <ion-icon class="mal" name="close-circle" aria-hidden="true" />
                    }
                    @case ('revision') {
                      <ion-icon class="espera" name="hourglass-outline" aria-hidden="true" />
                    }
                    @case ('subiendo') {
                      <app-infinity-loader [size]="28" />
                    }
                    @case ('escaneando') {
                      <app-infinity-loader [size]="28" />
                    }
                    @case ('fallido') {
                      <button type="button" class="reintentar" [disabled]="enviando()" (click)="reintentar(elemento.id)">Reintentar</button>
                    }
                  }
                </span>
              </div>
            }
          </div>
          @if (todoTerminado() && algunoEnviado()) {
            <div class="v2-banner info" role="status">
              <ion-icon name="checkmark-circle-outline" aria-hidden="true" />
              <span>{{ solicitudDestino() ? 'Tu oficina recibirá un aviso.' : 'Tus archivos están guardados en Documentos.' }}</span>
            </div>
          }
        }
      }
    </div>

    <footer class="doc-modal__foot">
      @switch (paso()) {
        @case (1) {
          <button type="button" class="v2-btn" [disabled]="!cola().length" (click)="continuar()">
            {{ puedeVincular() ? 'Continuar' : 'Enviar ' + cuenta() }}
          </button>
        }
        @case (2) {
          <button type="button" class="v2-btn v2-btn--soft" (click)="paso.set(1)">Atrás</button>
          <button type="button" class="v2-btn" (click)="enviar()">Enviar {{ cuenta() }}</button>
        }
        @default {
          <button type="button" class="v2-btn" [disabled]="enviando()" (click)="cerrar.emit()">
            @if (enviando()) {
              <app-infinity-loader [size]="28" [light]="true" />
            }
            {{ todoTerminado() ? 'Listo' : 'Enviando…' }}
          </button>
        }
      }
    </footer>
  </div>`,
  styles: [
    ESTILOS_DOCUMENTOS,
    `
      :host {
        display: block;
        height: 100%;
      }
      .pasos {
        display: flex;
        flex-wrap: wrap;
        gap: 6px 14px;
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .pasos__paso {
        display: flex;
        align-items: center;
        gap: 6px;
        font-size: 12px;
        font-weight: 600;
        color: var(--v2-muted);
      }
      .pasos__num {
        display: flex;
        align-items: center;
        justify-content: center;
        width: 20px;
        height: 20px;
        border-radius: 10px;
        background: var(--v2-bg);
        font-size: 11px;
      }
      .pasos__paso.is-actual {
        color: var(--v2-ink);
      }
      .pasos__paso.is-actual .pasos__num {
        background: var(--v2-primary);
        color: #fff;
      }
      .pasos__paso.is-hecho .pasos__num {
        background: var(--v2-mint);
        color: var(--v2-mint-ink);
      }
      .zona {
        display: flex;
        flex-direction: column;
        align-items: center;
        gap: 8px;
        width: 100%;
        padding: 26px 16px;
        border: 0;
        border-radius: 20px;
        background: rgba(220, 235, 255, 0.5);
        color: var(--v2-ink);
        font-family: inherit;
        text-align: center;
      }
      .zona__titulo {
        font-size: 16px;
        font-weight: 600;
      }
      .zona__pista {
        font-size: 13px;
        line-height: 1.4;
        color: var(--v2-sub);
      }
      .linea {
        display: block;
      }
      .quitar {
        flex: 0 0 auto;
        display: flex;
        align-items: center;
        justify-content: center;
        width: 44px;
        height: 44px;
        border: 0;
        background: none;
        color: var(--v2-muted);
        font-size: 20px;
      }
      .ayuda {
        margin: 0;
        font-size: 14px;
        font-weight: 500;
        line-height: 1.4;
        color: var(--v2-sub);
      }
      .opciones {
        display: flex;
        flex-direction: column;
        gap: 8px;
      }
      .opcion {
        display: flex;
        align-items: flex-start;
        gap: 12px;
        width: 100%;
        min-height: 44px;
        padding: 14px;
        border: 1px solid var(--v2-line);
        border-radius: 16px;
        background: var(--v2-card);
        color: var(--v2-ink);
        font-family: inherit;
        text-align: left;
      }
      .opcion > ion-icon {
        flex: 0 0 auto;
        font-size: 22px;
        color: #c9cdd6;
      }
      .opcion.is-elegida {
        border-color: var(--v2-primary);
        background: var(--v2-primary-soft);
      }
      .opcion.is-elegida > ion-icon {
        color: var(--v2-primary);
      }
      .opcion__texto {
        display: flex;
        flex-direction: column;
        gap: 2px;
        min-width: 0;
        font-size: 13px;
        line-height: 1.35;
        color: var(--v2-muted);
        overflow-wrap: anywhere;
      }
      .opcion__texto strong {
        font-size: 16px;
        font-weight: 600;
        color: var(--v2-ink);
      }
      .tono-primario {
        color: var(--v2-primary);
      }
      .tono-aviso {
        color: var(--v2-butter-ink);
      }
      .envio {
        align-items: flex-start;
      }
      .envio .v2-row__body {
        gap: 6px;
      }
      .barra {
        display: block;
        height: 4px;
        border-radius: 2px;
        background: var(--v2-line);
        overflow: hidden;
      }
      .barra__avance {
        display: block;
        height: 100%;
        border-radius: 2px;
        background: var(--v2-primary);
        transition: width 0.2s ease-out;
      }
      .barra__avance.f-enviado {
        background: #22c55e;
      }
      .barra__avance.f-bloqueado,
      .barra__avance.f-fallido,
      .barra__avance.f-rechazado {
        background: var(--v2-red);
      }
      .envio__texto {
        font-size: 13px;
        line-height: 1.35;
        color: var(--v2-primary);
      }
      .envio__texto.f-enCola {
        color: var(--v2-muted);
      }
      .envio__texto.f-enviado {
        color: var(--v2-green);
      }
      .envio__texto.f-revision {
        color: var(--v2-butter-ink);
      }
      .envio__texto.f-bloqueado,
      .envio__texto.f-fallido,
      .envio__texto.f-rechazado {
        color: var(--v2-red);
      }
      .envio__final {
        flex: 0 0 auto;
        display: flex;
        align-items: center;
        min-height: 44px;
        font-size: 22px;
      }
      .envio__final .ok {
        color: var(--v2-green);
      }
      .envio__final .mal {
        color: var(--v2-red);
      }
      .envio__final .espera {
        color: var(--v2-butter-ink);
      }
      .reintentar {
        min-height: 44px;
        border: 0;
        background: none;
        font-family: inherit;
        font-size: 14px;
        font-weight: 600;
        color: var(--v2-primary);
      }
      .reintentar:disabled {
        opacity: 0.45;
      }
    `,
  ],
})
export class EnviarDocumentosComponent implements OnInit {
  private readonly servicio = inject(DocumentosService);
  private readonly hojas = inject(ActionSheetController);

  /** Id de la solicitud preseleccionada (desde Solicitudes). */
  @Input() solicitud: string | null = null;
  @Output() readonly cerrar = new EventEmitter<void>();
  /** true mientras se envía: la hoja no debe cerrarse para no perder de vista los resultados. */
  @Output() readonly ocupado = new EventEmitter<boolean>();

  @ViewChild('entradaFotos') private entradaFotos?: ElementRef<HTMLInputElement>;
  @ViewChild('entradaArchivos') private entradaArchivos?: ElementRef<HTMLInputElement>;

  protected readonly anio = new Date().getFullYear();
  protected readonly paso = signal(1);
  protected readonly cola = signal<Elemento[]>([]);
  protected readonly rechazados = signal<string[]>([]);
  protected readonly destino = signal<DestinoEnvio>({ tipo: 'general' });
  protected readonly enviando = signal(false);
  private readonly politica = signal<PoliticaSubida | null>(null);
  private siguienteId = 1;

  protected readonly abiertas = this.servicio.solicitudesAbiertas;
  protected readonly puedeVincular = computed(() => this.abiertas().length > 0);
  protected readonly todoTerminado = computed(() => this.cola().length > 0 && this.cola().every((e) => TERMINADAS.includes(e.fase)));
  protected readonly algunoEnviado = computed(() => this.cola().some((e) => e.fase === 'enviado' || e.fase === 'revision'));
  protected readonly cuenta = computed(() => cuentaArchivos(this.cola().length));
  protected readonly pista = computed(() => {
    const politica = this.politica();
    return politica ? pistaSubida(politica) : 'PDF, imágenes, archivos de Office, CSV, ZIP';
  });

  protected readonly solicitudDestino = computed<Solicitud | null>(() => {
    const destino = this.destino();
    if (destino.tipo !== 'solicitud') return null;
    return this.abiertas().find((s) => s.id === destino.id) ?? this.servicio.solicitudes().find((s) => s.id === destino.id) ?? null;
  });

  protected readonly titulo = computed(() => {
    switch (this.paso()) {
      case 1:
        return 'Enviar documentos';
      case 2:
        return '¿Para qué son?';
      default:
        return `Enviando a ${this.servicio.nombreOficina()}`;
    }
  });

  protected readonly marcas = computed(() => {
    const vincular = this.puedeVincular();
    const marcas = [{ numero: 1, visible: 1, nombre: 'Agregar archivos' }];
    if (vincular) marcas.push({ numero: 2, visible: 2, nombre: 'Elegir destino' });
    marcas.push({ numero: 3, visible: vincular ? 3 : 2, nombre: 'Enviado' });
    return marcas;
  });

  constructor() {
    registrarIconosDocumentos();
  }

  async ngOnInit(): Promise<void> {
    const preseleccion = this.solicitud;
    if (preseleccion && this.abiertas().some((s) => s.id === preseleccion)) this.destino.set({ tipo: 'solicitud', id: preseleccion });
    this.politica.set(await this.servicio.politicaSubida());
  }

  protected esDestino(id: string): boolean {
    const destino = this.destino();
    return destino.tipo === 'solicitud' && destino.id === id;
  }

  protected icono(elemento: Elemento): string {
    return ICONO_TIPO[categoria(elemento.archivo.name)];
  }

  protected tamano(elemento: Elemento): string {
    return formatoBytes(elemento.archivo.size);
  }

  protected detalle(solicitud: Solicitud): string {
    const estado = solicitud.status === 'Submitted' ? 'En revisión · puedes agregar otro archivo' : 'Esperando tu archivo';
    const vence = vencimiento(solicitud);
    return vence ? `${estado} · vence ${fechaCorta(vence)}` : estado;
  }

  protected avance(elemento: Elemento): number {
    return elemento.fase === 'fallido' || elemento.fase === 'rechazado' ? 100 : elemento.porcentaje;
  }

  protected texto(elemento: Elemento): string {
    switch (elemento.fase) {
      case 'enCola':
        return 'En espera…';
      case 'subiendo':
        return `Subiendo ${elemento.porcentaje} %`;
      case 'escaneando':
        return 'Buscando virus…';
      case 'enviado': {
        const solicitud = this.solicitudDestino();
        return solicitud ? `Enviado · agregado a ${solicitud.title}` : `Enviado · guardado en Documentos › ${this.anio}`;
      }
      case 'bloqueado':
        return elemento.porPolitica
          ? 'Bloqueado: este archivo va contra nuestra política de contenido'
          : 'Bloqueado por el análisis de seguridad';
      case 'revision':
        return 'En revisión · estará disponible cuando se apruebe';
      case 'fallido':
      case 'rechazado':
        return elemento.error ?? 'No pudimos enviar este archivo.';
    }
  }

  // ---------- 1 · Agregar archivos ----------

  protected async elegir(): Promise<void> {
    const hoja = await this.hojas.create({
      header: 'Agregar archivos',
      buttons: [
        { text: 'Tomar foto', icon: 'camera-outline', handler: () => void this.tomarFoto() },
        { text: 'Elegir fotos', icon: 'images-outline', handler: () => this.entradaFotos?.nativeElement.click() },
        { text: 'Elegir archivos', icon: 'folder-outline', handler: () => this.entradaArchivos?.nativeElement.click() },
        { text: 'Cancelar', role: 'cancel' },
      ],
    });
    await hoja.present();
  }

  private async tomarFoto(): Promise<void> {
    let datos: string | undefined;
    try {
      const foto = await Camera.getPhoto({ quality: 85, resultType: CameraResultType.DataUrl, source: CameraSource.Camera });
      datos = foto.dataUrl;
    } catch {
      // La persona canceló o negó el permiso de la cámara: no hay nada que agregar.
      return;
    }
    if (!datos) return;
    try {
      const blob = await (await fetch(datos)).blob();
      const png = blob.type === 'image/png';
      const p = (n: number) => String(n).padStart(2, '0');
      const d = new Date();
      const marca = `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())} ${p(d.getHours())}.${p(d.getMinutes())}.${p(d.getSeconds())}`;
      this.agregar([new File([blob], `Foto ${marca}.${png ? 'png' : 'jpg'}`, { type: png ? 'image/png' : 'image/jpeg' })]);
    } catch {
      this.rechazados.set(['No pudimos leer la foto. Tómala de nuevo.']);
    }
  }

  protected alElegir(evento: Event): void {
    const entrada = evento.target as HTMLInputElement;
    const archivos = Array.from(entrada.files ?? []);
    // Vaciar el campo permite volver a elegir el mismo archivo.
    entrada.value = '';
    if (archivos.length) this.agregar(archivos);
  }

  private agregar(archivos: File[]): void {
    const politica = this.politica();
    const motivos: string[] = [];
    const aceptados: Elemento[] = [];
    for (const archivo of archivos) {
      // Sin política solo se mira que no esté vacío: el servidor valida el resto.
      const motivo = archivo.size === 0 ? MENSAJES.archivoVacio(archivo.name) : politica ? rechazoPolitica(politica, archivo) : null;
      if (motivo) motivos.push(motivo);
      else aceptados.push({ id: this.siguienteId++, archivo, fase: 'enCola', porcentaje: 0, error: null, porPolitica: false });
    }
    this.rechazados.set(motivos);
    this.cola.update((cola) => [...cola, ...aceptados]);
  }

  protected quitar(id: number): void {
    this.cola.update((cola) => cola.filter((e) => e.id !== id));
  }

  protected continuar(): void {
    if (this.puedeVincular()) this.paso.set(2);
    else void this.enviar();
  }

  // ---------- 3 · Envío en secuencia ----------

  protected async enviar(): Promise<void> {
    if (this.enviando() || !this.cola().length) return;
    this.paso.set(3);
    this.marcarOcupado(true);
    for (const elemento of this.cola()) {
      if (elemento.fase === 'enCola' || elemento.fase === 'fallido') await this.enviarUno(elemento.id);
    }
    this.marcarOcupado(false);
  }

  protected async reintentar(id: number): Promise<void> {
    if (this.enviando()) return;
    this.marcarOcupado(true);
    await this.enviarUno(id);
    this.marcarOcupado(false);
  }

  private marcarOcupado(valor: boolean): void {
    this.enviando.set(valor);
    this.ocupado.emit(valor);
  }

  private actualizar(id: number, cambio: Partial<Elemento>): void {
    this.cola.update((cola) => cola.map((e) => (e.id === id ? { ...e, ...cambio } : e)));
  }

  private async enviarUno(id: number): Promise<void> {
    const elemento = this.cola().find((e) => e.id === id);
    if (!elemento) return;
    this.actualizar(id, { fase: 'subiendo', porcentaje: 0, error: null });
    try {
      const resultado = await this.servicio.enviar(elemento.archivo, this.destino(), (avance) => {
        // El resultado final lo decide el estado del archivo, no el aviso de progreso.
        if (avance.fase === 'subiendo' || avance.fase === 'escaneando') {
          this.actualizar(id, { fase: avance.fase, porcentaje: avance.porcentaje });
        }
      });
      if (resultado.status === 'PendingReview') {
        this.actualizar(id, { fase: 'revision', porcentaje: 100 });
      } else {
        const bloqueado = ['Infected', 'ScanFailed', 'BlockedByPolicy'].includes(resultado.status);
        this.actualizar(id, {
          fase: bloqueado ? 'bloqueado' : 'enviado',
          porcentaje: 100,
          porPolitica: resultado.status === 'BlockedByPolicy',
        });
      }
    } catch (error) {
      const rechazo = rechazoDefinitivo(error, elemento.archivo.name);
      if (rechazo) this.actualizar(id, { fase: 'rechazado', error: rechazo });
      else this.actualizar(id, { fase: 'fallido', error: mensajeError(error, MENSAJES.envioFallido) });
    }
  }
}
