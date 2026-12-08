import { Component, ElementRef, OnDestroy, OnInit, ViewChild, computed, inject, signal } from '@angular/core';
import { ActivatedRoute } from '@angular/router';
import {
  ActionSheetController,
  AlertController,
  IonBackButton,
  IonContent,
  IonIcon,
  IonModal,
  IonRefresher,
  IonRefresherContent,
  NavController,
} from '@ionic/angular';

import { InfinityLoaderComponent } from '../../shared/infinity-loader.component';
import {
  Anio,
  Archivo,
  Carpeta,
  Coleccion,
  EstadoCarga,
  GrupoMes,
  INTERVALO_SONDEO_MS,
  MAXIMO_SONDEOS,
  MENSAJES,
  Miga,
  ORDENES,
  Orden,
  PAGINA_GLOBAL,
  PAGINA_VISIBLE,
  PLURAL_TIPO,
  TIPOS_ARCHIVO,
  TITULO_CORTO_COLECCION,
  TITULO_ORDEN,
  TipoArchivo,
  algunaDenegada,
  anioCorto,
  anioDesdeId,
  coleccionDesdeId,
  estaPendiente,
  filtrar,
  fusionar,
  gruposPorMes,
  mensajeError,
  ordenar,
} from './documents.models';
import { DocumentosService } from './documents.service';
import { ESTILOS_DOCUMENTOS, FilaDocumentoComponent, registrarIconosDocumentos } from './documents.shared';
import { EnviarDocumentosComponent } from './send-documents.component';

type Modo = 'coleccion' | 'carpetas' | 'carpeta';

/**
 * Lista de archivos de una colección o de una carpeta (lo mismo que `PantallaListaDocumentos` en el iPhone):
 * búsqueda, orden, filtro por tipo, grupos por mes, "Cargar más", subcarpetas con migas y los estados vacíos.
 * El modo llega en `data.modo` de la ruta: `coleccion` (?c=&y=&q=), `carpetas` (raíz) o `carpeta` (/:id).
 */
@Component({
  selector: 'app-portal-documents-list',
  standalone: true,
  imports: [
    IonContent,
    IonBackButton,
    IonIcon,
    IonModal,
    IonRefresher,
    IonRefresherContent,
    InfinityLoaderComponent,
    FilaDocumentoComponent,
    EnviarDocumentosComponent,
  ],
  template: `<ion-content class="v2-content" [fullscreen]="true">
      <ion-refresher slot="fixed" (ionRefresh)="alRefrescar($event)">
        <ion-refresher-content />
      </ion-refresher>
      <main class="v2-page lista" [class.lista--con-enviar]="puedeEnviar()">
        <div class="doc-bar">
          <ion-back-button class="portal-back" defaultHref="/portal/documents" text="" icon="arrow-back" aria-label="Volver" />
          <h1 class="doc-bar__title">{{ titulo() }}</h1>
          <div class="doc-bar__end">
            @if (modo !== 'carpetas') {
              <button type="button" class="v2-glass-btn" [attr.aria-label]="'Ordenar: ' + tituloOrden()" (click)="elegirOrden()">
                <ion-icon name="swap-vertical-outline" aria-hidden="true" />
              </button>
              <button type="button" class="v2-glass-btn" aria-label="Filtrar por tipo de archivo" (click)="elegirTipo()">
                <ion-icon name="funnel-outline" aria-hidden="true" />
              </button>
            }
          </div>
        </div>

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
        } @else if (modo === 'carpetas') {
          @switch (servicio.estadoCarpetas().fase) {
            @case ('cargando') {
              <div class="lista__esqueletos" role="status" aria-label="Cargando carpetas">
                @for (i of [1, 2, 3]; track i) {
                  <div class="v2-skeleton"></div>
                }
              </div>
            }
            @case ('error') {
              <div class="v2-banner" role="alert">
                <ion-icon name="alert-circle-outline" aria-hidden="true" />
                <span>{{ servicio.estadoCarpetas().mensaje }}</span>
              </div>
              <button type="button" class="v2-btn v2-btn--ghost v2-btn--sm doc-retry" (click)="servicio.recargarCarpetas()">Reintentar</button>
            }
            @default {
              @if (!servicio.carpetasRaiz().length) {
                <div class="v2-card">
                  <div class="v2-empty">
                    <ion-icon name="folder-outline" aria-hidden="true" />
                    <h3>Aún no hay carpetas</h3>
                  </div>
                </div>
              } @else {
                <div class="v2-list-card">
                  @for (hija of servicio.carpetasRaiz(); track hija.id) {
                    <button type="button" class="v2-row lista__carpeta" (click)="abrirCarpeta(hija)">
                      <span class="v2-tile lilac" aria-hidden="true"><ion-icon name="folder-outline" /></span>
                      <span class="v2-row__body"><strong class="v2-row__title">{{ hija.name }}</strong></span>
                      <ion-icon class="v2-row__chevron" name="chevron-forward-outline" aria-hidden="true" />
                    </button>
                  }
                </div>
              }
            }
          }
        } @else {
          @if (modo === 'carpeta') {
            <nav class="migas" aria-label="Ubicación">
              @for (miga of migas(); track $index; let ultima = $last) {
                @if (ultima) {
                  <span class="migas__actual" aria-current="page">{{ miga.nombre }}</span>
                } @else {
                  <button type="button" class="migas__enlace" (click)="saltar($index)">{{ miga.nombre }}</button>
                  <ion-icon name="chevron-forward-outline" aria-hidden="true" />
                }
              }
            </nav>
          }

          <label class="v2-search">
            <ion-icon name="search-outline" aria-hidden="true" />
            <input
              #campo
              type="search"
              enterkeyhint="search"
              autocomplete="off"
              [placeholder]="modo === 'carpeta' ? 'Buscar en esta carpeta' : 'Buscar por nombre'"
              [attr.aria-label]="modo === 'carpeta' ? 'Buscar en esta carpeta' : 'Buscar por nombre'"
              [value]="busqueda()"
              (input)="alBuscar($event)"
            />
          </label>

          @if (tipo(); as elegido) {
            <div class="v2-chips">
              <button type="button" class="v2-chip is-active" aria-label="Quitar el filtro de tipo" (click)="ponerTipo(null)">
                {{ pluralTipo(elegido) }}<ion-icon name="close-outline" aria-hidden="true" />
              </button>
            </div>
          }

          @if (avisoDeCarpeta(); as aviso) {
            <div class="v2-banner info">
              <ion-icon name="information-circle-outline" aria-hidden="true" />
              <span>{{ aviso }}</span>
            </div>
          }

          @if (subcarpetas().length) {
            <div class="v2-list-card">
              @for (hija of subcarpetas(); track hija.id) {
                <button type="button" class="v2-row lista__carpeta" (click)="abrirCarpeta(hija)">
                  <span class="v2-tile lilac" aria-hidden="true"><ion-icon name="folder-outline" /></span>
                  <span class="v2-row__body"><strong class="v2-row__title">{{ hija.name }}</strong></span>
                  <ion-icon class="v2-row__chevron" name="chevron-forward-outline" aria-hidden="true" />
                </button>
              }
            </div>
          }

          @switch (estado().fase) {
            @case ('cargando') {
              <div class="lista__esqueletos" role="status" aria-label="Cargando archivos">
                @for (i of [1, 2, 3, 4]; track i) {
                  <div class="v2-skeleton"></div>
                }
              </div>
            }
            @case ('error') {
              <div class="v2-banner" role="alert">
                <ion-icon name="alert-circle-outline" aria-hidden="true" />
                <span>{{ estado().mensaje }}</span>
              </div>
              <button type="button" class="v2-btn v2-btn--ghost v2-btn--sm doc-retry" (click)="reintentar()">Reintentar</button>
            }
            @default {
              @if (!filtrados().length) {
                <!-- Con subcarpetas a la vista, una carpeta sin archivos propios no está "vacía". -->
                @if (hayFiltros() || !subcarpetas().length) {
                  <div class="v2-card">
                    <div class="v2-empty">
                      <ion-icon [name]="vacio().icono" aria-hidden="true" />
                      <h3>{{ vacio().titulo }}</h3>
                      @if (vacio().mensaje) {
                        <p>{{ vacio().mensaje }}</p>
                      }
                      @if (hayFiltros()) {
                        <button type="button" class="v2-link lista__limpiar" (click)="limpiarFiltros()">Limpiar filtros</button>
                      }
                    </div>
                  </div>
                }
              } @else {
                @for (grupo of grupos(); track grupo.titulo) {
                  <section class="v2-section">
                    @if (grupo.titulo) {
                      <h2 class="lista__mes">{{ grupo.titulo }} · {{ grupo.archivos.length }}</h2>
                    }
                    <div class="v2-list-card">
                      @for (archivo of grupo.archivos; track archivo.id) {
                        <app-fila-documento
                          [archivo]="archivo"
                          [solicitud]="servicio.vinculos().get(archivo.id)?.title ?? null"
                          [conUbicacion]="modo === 'coleccion'"
                          (abrir)="abrirArchivo(archivo)"
                        />
                      }
                    </div>
                  </section>
                }
                <div class="lista__pie">
                  <p>Mostrando {{ pagina().length }} de {{ filtrados().length }}{{ masEnServidor() ? '+' : '' }}</p>
                  @if (filtrados().length > pagina().length || masEnServidor()) {
                    <button type="button" class="v2-btn v2-btn--ghost v2-btn--sm doc-retry" [disabled]="cargandoMas()" (click)="cargarMas()">
                      @if (cargandoMas()) {
                        <app-infinity-loader [size]="28" />
                      }
                      Cargar más
                    </button>
                  }
                </div>
              }
            }
          }
        }
      </main>

      @if (puedeEnviar()) {
        <button slot="fixed" type="button" class="v2-btn lista__enviar" aria-label="Enviar documentos" (click)="enviando.set(true)">
          <ion-icon name="arrow-up-outline" aria-hidden="true" />Enviar
        </button>
      }
    </ion-content>

    <ion-modal [isOpen]="enviando()" [canDismiss]="!envioOcupado()" (didDismiss)="alCerrarEnvio()">
      <ng-template>
        <app-enviar-documentos (cerrar)="enviando.set(false)" (ocupado)="envioOcupado.set($event)" />
      </ng-template>
    </ion-modal>`,
  styles: [
    ESTILOS_DOCUMENTOS,
    `
      .lista {
        gap: 12px;
      }
      .lista--con-enviar {
        padding-bottom: calc(var(--ion-safe-area-bottom, 0px) + 96px);
      }
      .lista__esqueletos {
        display: flex;
        flex-direction: column;
        gap: 12px;
      }
      .lista__carpeta {
        min-height: 68px;
        cursor: pointer;
      }
      .lista__mes {
        margin: 8px 0 0;
        padding: 0 4px;
        font-size: 12px;
        font-weight: 600;
        letter-spacing: 0.2px;
        color: var(--v2-muted);
      }
      .lista__limpiar {
        color: var(--v2-primary);
      }
      .lista__pie {
        display: flex;
        flex-direction: column;
        align-items: center;
        gap: 8px;
        padding-top: 8px;
      }
      .lista__pie p {
        margin: 0;
        font-size: 13px;
        color: var(--v2-muted);
      }
      .lista__enviar {
        right: var(--v2-gutter);
        bottom: calc(var(--ion-safe-area-bottom, 0px) + 16px);
        width: auto;
        padding: 0 24px;
        box-shadow: 0 6px 12px rgba(30, 58, 95, 0.18);
      }
      .migas {
        display: flex;
        align-items: center;
        gap: 6px;
        padding: 0 4px;
        overflow-x: auto;
        scrollbar-width: none;
        white-space: nowrap;
        font-size: 14px;
        font-weight: 600;
      }
      .migas::-webkit-scrollbar {
        display: none;
      }
      .migas__enlace {
        flex: 0 0 auto;
        min-height: 44px;
        padding: 0;
        border: 0;
        background: none;
        font: inherit;
        color: var(--v2-primary);
      }
      .migas__actual {
        color: var(--v2-ink);
      }
      .migas ion-icon {
        flex: 0 0 auto;
        font-size: 12px;
        color: var(--v2-muted);
      }
      .v2-search input::-webkit-search-cancel-button {
        -webkit-appearance: none;
      }
    `,
  ],
})
export class DocumentosListaPage implements OnInit, OnDestroy {
  protected readonly servicio = inject(DocumentosService);
  private readonly ruta = inject(ActivatedRoute);
  private readonly nav = inject(NavController);
  private readonly hojas = inject(ActionSheetController);
  private readonly alertas = inject(AlertController);

  @ViewChild('campo') private campo?: ElementRef<HTMLInputElement>;

  protected modo: Modo = 'coleccion';
  private coleccion: Coleccion = 'todos';
  private anio: Anio = 'todos';
  private enfocarBusqueda = false;
  private idCarpeta: string | null = null;

  protected readonly busqueda = signal('');
  protected readonly orden = signal<Orden>('recientes');
  protected readonly tipo = signal<TipoArchivo | null>(null);
  private readonly visibles = signal(PAGINA_VISIBLE);
  protected readonly enviando = signal(false);
  protected readonly envioOcupado = signal(false);
  protected readonly cargandoMas = signal(false);

  // Carpeta abierta
  private readonly carpeta = signal<Carpeta | null>(null);
  private migasPrevias: Miga[] = [];
  private readonly archivosCarpeta = signal<Archivo[]>([]);
  protected readonly subcarpetas = signal<Carpeta[]>([]);
  private readonly totalCarpeta = signal(0);
  private readonly estadoCarpeta = signal<EstadoCarga>({ fase: 'cargando' });
  private turnoSondeo = 0;
  private destruida = false;

  protected readonly hayFiltros = computed(() => !!this.busqueda().trim() || this.tipo() !== null);
  protected readonly tituloOrden = computed(() => TITULO_ORDEN[this.orden()]);

  protected readonly titulo = computed(() => {
    if (this.modo === 'carpetas') return 'Carpetas';
    if (this.modo === 'carpeta') return this.carpeta()?.name ?? 'Carpeta';
    if (this.busqueda().trim()) return 'Resultados';
    const corto = TITULO_CORTO_COLECCION[this.coleccion];
    return this.anio === 'todos' ? corto : `${anioCorto(this.anio)} · ${corto}`;
  });

  protected readonly migas = computed<Miga[]>(() => {
    const carpeta = this.carpeta();
    return [{ id: null, nombre: 'Documentos' }, ...this.migasPrevias, { id: this.idCarpeta, nombre: carpeta?.name ?? 'Carpeta' }];
  });

  protected readonly estado = computed<EstadoCarga>(() => (this.modo === 'carpeta' ? this.estadoCarpeta() : this.servicio.estadoArchivos()));

  /** Archivos del contexto tras búsqueda, tipo y orden. */
  protected readonly filtrados = computed<Archivo[]>(() => {
    let fuente: Archivo[];
    if (this.modo === 'carpetas') return [];
    if (this.modo === 'carpeta') fuente = this.archivosCarpeta();
    // En la raíz la búsqueda es global: en todos los archivos, sin importar la colección.
    else fuente = this.busqueda().trim() ? this.servicio.archivos() : this.servicio.archivosDe(this.anio, this.coleccion);
    return ordenar(filtrar(fuente, this.busqueda(), this.tipo()), this.orden());
  });

  protected readonly pagina = computed(() => this.filtrados().slice(0, this.visibles()));
  protected readonly grupos = computed<GrupoMes[]>(() =>
    this.orden() === 'recientes' ? gruposPorMes(this.pagina()) : [{ titulo: '', archivos: this.pagina() }],
  );

  private readonly hayMasEnCarpeta = computed(() => this.modo === 'carpeta' && this.archivosCarpeta().length < this.totalCarpeta());
  protected readonly masEnServidor = computed(() => (this.modo === 'carpeta' ? this.hayMasEnCarpeta() : this.servicio.hayMasEnServidor()));

  protected readonly puedeEnviar = computed(() => {
    if (this.modo === 'carpetas' || this.servicio.disponibilidad() !== 'disponible') return false;
    const reglas = this.carpeta()?.capacidades;
    return this.servicio.puedeEnviar() && !(reglas ? !reglas.upload : false);
  });

  /** Aviso suave: la oficina desactivó alguna acción en esta carpeta (su nota, si la escribió). */
  protected readonly avisoDeCarpeta = computed<string | null>(() => {
    const carpeta = this.carpeta();
    if (this.modo !== 'carpeta') return null;
    const archivos = this.archivosCarpeta();
    if (!algunaDenegada(carpeta?.capacidades ?? null) && !archivos.some((a) => algunaDenegada(a.capacidades))) return null;
    const nota = [carpeta?.denyReason, ...archivos.map((a) => a.denyReason)].map((n) => n?.trim()).find((n) => !!n);
    return nota ?? 'Tu oficina desactivó algunas acciones en esta carpeta. Contáctala si necesitas alguna.';
  });

  protected readonly vacio = computed<{ icono: string; titulo: string; mensaje?: string }>(() => {
    if (this.hayFiltros()) return { icono: 'search-outline', titulo: 'Ningún documento coincide con tu búsqueda' };
    if (this.modo === 'carpeta') return { icono: 'folder-outline', titulo: 'Esta carpeta está vacía' };
    if (!this.servicio.archivos().length) {
      return { icono: 'folder-outline', titulo: 'Aún no hay documentos', mensaje: 'Tu oficina compartirá archivos aquí.' };
    }
    if (this.coleccion === 'todos') {
      return {
        icono: 'calendar-outline',
        titulo: this.anio === 'sin' ? 'No hay archivos sin año fiscal' : `No hay archivos de ${anioCorto(this.anio)}`,
      };
    }
    return { icono: 'file-tray-outline', titulo: 'Aún no hay nada aquí' };
  });

  constructor() {
    registrarIconosDocumentos();
  }

  ngOnInit(): void {
    const foto = this.ruta.snapshot;
    this.modo = (foto.data['modo'] as Modo | undefined) ?? 'coleccion';
    if (this.modo === 'coleccion') {
      this.coleccion = coleccionDesdeId(foto.queryParamMap.get('c'));
      this.anio = anioDesdeId(foto.queryParamMap.get('y'));
      this.enfocarBusqueda = foto.queryParamMap.get('q') === '1';
    } else if (this.modo === 'carpeta') {
      this.idCarpeta = foto.paramMap.get('id');
      const conocida = this.idCarpeta ? this.servicio.carpetaConocida(this.idCarpeta) : null;
      this.carpeta.set(conocida?.carpeta ?? null);
      this.migasPrevias = conocida?.migas ?? [];
    }
    void this.cargarInicial();
  }

  ionViewDidEnter(): void {
    if (this.enfocarBusqueda && !this.busqueda()) {
      this.enfocarBusqueda = false;
      this.campo?.nativeElement.focus();
    }
  }

  ngOnDestroy(): void {
    this.destruida = true;
    this.turnoSondeo++;
  }

  protected pluralTipo(tipo: TipoArchivo): string {
    return PLURAL_TIPO[tipo];
  }

  // ---------- Búsqueda, orden y tipo ----------

  protected alBuscar(evento: Event): void {
    this.busqueda.set((evento.target as HTMLInputElement).value);
    this.visibles.set(PAGINA_VISIBLE);
  }

  protected ponerTipo(tipo: TipoArchivo | null): void {
    this.tipo.set(tipo);
    this.visibles.set(PAGINA_VISIBLE);
  }

  protected limpiarFiltros(): void {
    this.busqueda.set('');
    this.ponerTipo(null);
  }

  protected async elegirOrden(): Promise<void> {
    const actual = this.orden();
    const hoja = await this.hojas.create({
      header: 'Ordenar',
      buttons: [
        ...ORDENES.map((orden) => ({
          text: TITULO_ORDEN[orden],
          icon: orden === actual ? 'checkmark' : undefined,
          handler: () => {
            this.orden.set(orden);
            this.visibles.set(PAGINA_VISIBLE);
          },
        })),
        { text: 'Cancelar', role: 'cancel' },
      ],
    });
    await hoja.present();
  }

  protected async elegirTipo(): Promise<void> {
    const actual = this.tipo();
    const opciones: (TipoArchivo | null)[] = [null, ...TIPOS_ARCHIVO];
    const hoja = await this.hojas.create({
      header: 'Tipo de archivo',
      buttons: [
        ...opciones.map((tipo) => ({
          text: tipo ? PLURAL_TIPO[tipo] : 'Todos los tipos',
          icon: tipo === actual ? 'checkmark' : undefined,
          handler: () => this.ponerTipo(tipo),
        })),
        { text: 'Cancelar', role: 'cancel' },
      ],
    });
    await hoja.present();
  }

  // ---------- Navegación ----------

  protected abrirArchivo(archivo: Archivo): void {
    void this.nav.navigateForward(['/portal/documents/file', archivo.id]);
  }

  protected abrirCarpeta(hija: Carpeta): void {
    // El camino hasta la hija: las carpetas por las que se pasó, sin la raíz "Documentos".
    this.servicio.recordarCarpeta(hija, this.modo === 'carpeta' ? this.migas().slice(1) : []);
    void this.nav.navigateForward(['/portal/documents/folder', hija.id]);
  }

  /** Salta a una miga anterior: la 0 es la raíz de carpetas. */
  protected saltar(indice: number): void {
    const miga = this.migas()[indice];
    if (!miga) return;
    if (miga.id === null) void this.nav.navigateBack('/portal/documents/folders');
    else void this.nav.navigateBack(['/portal/documents/folder', miga.id]);
  }

  // ---------- Carga ----------

  private async cargarInicial(): Promise<void> {
    if (this.modo !== 'carpeta') {
      // Entrando directo a la lista (o tras un fallo) hace falta la carga completa: acceso, archivos y carpetas.
      const estado = this.modo === 'carpetas' ? this.servicio.estadoCarpetas() : this.servicio.estadoArchivos();
      if (estado.fase !== 'listo') await this.servicio.cargar();
      return;
    }
    if (!this.idCarpeta) {
      this.estadoCarpeta.set({ fase: 'error', mensaje: MENSAJES.cargaCarpeta });
      return;
    }
    if (!this.archivosCarpeta().length) this.estadoCarpeta.set({ fase: 'cargando' });
    try {
      // Una página, no la carpeta entera: una carpeta con cientos de archivos sería una respuesta sin techo.
      const contenido = await this.servicio.contenidoCarpeta(this.idCarpeta, 0, PAGINA_GLOBAL);
      this.archivosCarpeta.set(contenido.files);
      this.subcarpetas.set(contenido.subfolders);
      this.totalCarpeta.set(contenido.fileCount ?? contenido.files.length);
      this.estadoCarpeta.set({ fase: 'listo' });
      this.sondear();
    } catch (error) {
      this.estadoCarpeta.set({ fase: 'error', mensaje: mensajeError(error, MENSAJES.cargaCarpeta) });
    }
  }

  protected reintentar(): void {
    if (this.modo === 'carpeta') void this.cargarInicial();
    else void this.servicio.cargar();
  }

  protected async alRefrescar(evento: Event): Promise<void> {
    await this.refrescar();
    await (evento.target as HTMLIonRefresherElement).complete();
  }

  private async refrescar(): Promise<void> {
    if (this.modo === 'carpetas') return this.servicio.recargarCarpetas();
    if (this.modo === 'coleccion') return this.servicio.recargarArchivos();
    if (!this.idCarpeta) return;
    if (this.estadoCarpeta().fase !== 'listo') return this.cargarInicial();
    const contenido = await this.servicio.contenidoCarpeta(this.idCarpeta, 0, PAGINA_GLOBAL).catch(() => null);
    if (!contenido) return;
    // Fusiona: no pisa lo traído con "Cargar más".
    this.archivosCarpeta.update((actuales) => fusionar(actuales, contenido.files));
    this.subcarpetas.set(contenido.subfolders);
    this.totalCarpeta.update((total) => contenido.fileCount ?? total);
  }

  /** Primero muestra más filas; si ya se ven todas y el servidor tiene más, pide la siguiente página. */
  protected async cargarMas(): Promise<void> {
    if (this.filtrados().length > this.visibles()) {
      this.visibles.update((n) => n + PAGINA_VISIBLE);
      return;
    }
    if (this.cargandoMas()) return;
    this.cargandoMas.set(true);
    try {
      if (this.modo === 'carpeta' && this.idCarpeta) {
        if (!this.hayMasEnCarpeta()) return;
        const contenido = await this.servicio.contenidoCarpeta(this.idCarpeta, this.archivosCarpeta().length, PAGINA_GLOBAL);
        const conocidos = new Set(this.archivosCarpeta().map((a) => a.id));
        this.archivosCarpeta.update((actuales) => [...actuales, ...contenido.files.filter((a) => !conocidos.has(a.id))]);
        this.totalCarpeta.set(contenido.files.length ? (contenido.fileCount ?? this.totalCarpeta()) : this.archivosCarpeta().length);
      } else {
        await this.servicio.cargarMasArchivos();
      }
      this.visibles.update((n) => n + PAGINA_VISIBLE);
    } catch {
      const alerta = await this.alertas.create({ message: MENSAJES.cargarMas, buttons: ['Aceptar'] });
      await alerta.present();
    } finally {
      this.cargandoMas.set(false);
    }
  }

  /** Dentro de una carpeta con archivos en revisión se vuelve a consultar (4 s × 8). La lista global la sondea el servicio. */
  private sondear(): void {
    const turno = ++this.turnoSondeo;
    if (!this.archivosCarpeta().some(estaPendiente)) return;
    void (async () => {
      for (let i = 0; i < MAXIMO_SONDEOS; i++) {
        await new Promise((resolver) => setTimeout(resolver, INTERVALO_SONDEO_MS));
        if (this.destruida || turno !== this.turnoSondeo) return;
        await this.refrescar();
        if (!this.archivosCarpeta().some(estaPendiente)) return;
      }
    })();
  }

  protected alCerrarEnvio(): void {
    this.enviando.set(false);
    this.envioOcupado.set(false);
    void this.refrescar().then(() => {
      if (this.modo === 'carpeta' && !this.destruida) this.sondear();
    });
  }
}
