# TaxOffix para iPhone (nativa)

App nativa en SwiftUI (Swift 5, iOS 17 o superior, solo iPhone, vertical) que reemplaza el lado iPhone de la app Ionic + Capacitor de este repositorio. Usa el mismo bundle id (`com.taxoffix.mileage`) y la misma API. No toca la carpeta `ios/` (Capacitor) ni `src/`.

## Generar, compilar y probar

```sh
./compilar.sh                      # xcodegen generate + compilar para el simulador
./compilar.sh build-for-testing    # compila también las pruebas de interfaz
open TaxoffixMileage.xcodeproj     # o desde Xcode: Run
```

`compilar.sh` usa un entorno limpio (`env -i`): las variables de miniconda (`CC`, `LD`, `LIPO`, `LDFLAGS`…) hacen que Xcode tome herramientas que no son las suyas y la compilación falla. Desde Xcode no pasa.

Pruebas de interfaz (dos pruebas de humo: sin sesión la app abre en el login y existe el botón `login.submit`; con `-uiPreviewData` aparecen las cinco pestañas `tab-inicio`, `tab-historial`, `tab-tracking`, `tab-chat` y `tab-mas`):

```sh
env -i HOME="$HOME" PATH="/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin" \
  xcodebuild -project TaxoffixMileage.xcodeproj -scheme TaxoffixMileage \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro' test
```

El proyecto de Xcode se genera con XcodeGen desde `project.yml`; `Info.plist` también sale de ahí.

## URL de la API

`project.yml` → ajuste `TAXOFFIX_API_URL` (Debug y Release: `https://api.taxoffix.io`, la misma que `src/environments/environment.ts`). Llega a `Info.plist` y la lee `Entorno.urlAPI`. Una variable de entorno `TAXOFFIX_API_URL` al correr le gana (por ejemplo `http://localhost:5047` para el gateway local).

## Argumentos de arranque

| Argumento | Efecto |
| --- | --- |
| `-uiPreviewData` | Servicios en memoria con datos de ejemplo (sin servidor, llavero ni GPS). Arranca con sesión. |
| `-uiPestana <nombre>` | Abre en esa pestaña: `inicio`, `historial`, `tracking`, `chat` o `mas`. Con el nombre de una sección de "Más" (por ejemplo `perfil`) abre esa sección. |
| `-uiDestinoMas <nombre>` | Abre la pestaña "Más" con esa sección encima: `solicitudes`, `documentos`, `finanzas`, `calendario`, `reuniones`, `llamadas`, `soporte`, `notificaciones`, `perfil`, `ajustes`. |
| `-uiLlamadaEntrante YES` | Junto con `-uiPreviewData`: arranca con una videollamada entrante de ejemplo (la pantalla de llamada entrante sobre la app). |
| `-uiPruebaWebRTC YES` | Solo Debug: autoprueba del enlace WebRTC sin servidor (dos conexiones dentro de la app; resultado en consola y en `tmp/prueba-webrtc.txt` del contenedor). Con `-uiPruebaWebRTCConAudio YES` además arranca micrófono y altavoz. |
| `-uiAvisoPrueba <tipo>` | Solo Debug: pide el permiso de notificaciones y publica un aviso local de ejemplo 5 segundos después de entrar. `<tipo>`: `chat`, `aviso`, `llamada`, `conduccion`, `parada` o `recorrido`. Para ver la tira, manda la app a segundo plano antes (con la app al frente el de `llamada` no se muestra). |
| `-uiSinSesion` | Junto con `-uiPreviewData`: arranca en el login. Cualquier correo con clave de 6+ caracteres entra; un correo con `oficinas` pide elegir oficina (la segunda exige MFA, código `123456`), con `ocupada` simula sesión activa en otro equipo y con `error` falla. |

## Estructura

| Carpeta | Qué tiene |
| --- | --- |
| `App/` | `TaxoffixMileageApp` (@main), `EstadoApp` + `RaizApp` (splash, acceso o contenedor principal), `Dependencias` |
| `Datos/` | Capa de datos: entorno, cliente HTTP, sesión, servicios y modelos |
| `Datos/Muestras/` | Servicios en memoria y `DatosMuestra` |
| `Datos/Portal/` | Servicios y modelos de los módulos del portal del cliente (un archivo o carpeta por módulo) |
| `Diseno/` | Sistema de diseño (colores, tipografía, componentes) |
| `Pantallas/` | `Acceso/`, `Principal/ContenedorPrincipal` (las cinco pestañas), `Inicio/`, `Historial/`, `Tracking/`, `Mensajes/` (pestaña Chat), `Mas/` (menú "Más") y una carpeta por sección del portal |
| `Recursos/` | Fuentes Inter y `Assets.xcassets` |

## Navegación

La barra inferior es el componente "V2/TabBar" del diseño (`Diseno/BarraPestanas.swift`): blanca, iconos Lucide de contorno (`Assets.xcassets/tab-*.imageset`) y etiqueta de 11 pt; la pestaña activa usa el mismo icono en tinta.

| Pestaña (`Pestana`) | Pantalla raíz | Insignia |
| --- | --- | --- |
| `inicio` · Inicio | `PantallaInicio` | — |
| `historial` · Historial | `PantallaHistorial` | — |
| `tracking` · Tracking | `PantallaTracking` | — |
| `chat` · Chat | `PantallaMensajes` | mensajes sin leer |
| `mas` · Más | `PantallaMas` | notificaciones nuevas + solicitudes por hacer |

`PantallaMas` es dueña de la pila de la quinta pestaña y empuja las secciones (`DestinoMas`): Solicitudes, Documentos, Finanzas, Calendario, Reuniones, Llamadas, Soporte, Notificaciones, Perfil y vehículos, Ajustes. Los valores de cada fila y las insignias salen de `Pantallas/Mas/ResumenPortal.swift`, el único sitio que lee los contadores de los servicios. Una sección que la cuenta no tiene disponible muestra un candado y abre una explicación.

Para abrir una sección desde cualquier pantalla:

```swift
estadoApp.pestana = .tracking          // cambiar de pestaña
estadoApp.abrirEnMas(.perfil)          // pestaña "Más" + Perfil encima del menú
estadoApp.abrirEnMas(.notificaciones)
```

Las pantallas empujadas llevan `.cubreBarraPestanas()` (oculta la barra mientras están en pantalla). Al cerrar sesión `RaizApp` vuelve a Inicio; los servicios del portal sueltan solos sus datos al cambiar `SesionCliente.identidad`.

## Cómo se usa desde una vista

```swift
struct MiPantalla: View {
    @Environment(Dependencias.self) private var dependencias   // servicios
    @Environment(EstadoApp.self) private var estadoApp         // pestaña activa

    var body: some View {
        List(dependencias.viajes.viajes) { Text($0.purpose.etiqueta) }   // se redibuja sola (Observation)
            .task { try? await dependencias.viajes.cargarViajes() }
    }
}

#Preview { MiPantalla().conDatosDeMuestra() }   // conDatosDeMuestra(conSesion:tracking:)
```

Todo es `@MainActor`. Las propiedades de estado de los servicios son observables aunque se lean a través del protocolo.

## Capa de datos

Los modelos son `Codable` y sus propiedades llevan el nombre del JSON de la API (`distanceMiles`, `startTime`…); los tipos están en español.

### Servicios (protocolos; `Dependencias` los entrega)

**`ServicioAutenticacion`** (`dependencias.autenticacion`) — `customer-auth.service.ts`
- Estado: `estado: EstadoSesion` (`.comprobando`, `.sinSesion`, `.conSesion`), `cliente: PerfilCliente?`, `avisoDeCierre: String?`, `loginBiometricoActivo: Bool`
- `restaurarSesion() async`
- `iniciarSesion(correo:clave:) async throws -> ResultadoLogin`
- `elegirOficina(_:referencia:codigoMFA:) async throws -> ResultadoLogin`
- `tomarSesion(ticket:) async throws`
- `cargarPerfil() async throws -> PerfilCliente?`
- `cerrarSesion() async throws`, `descartarAvisoDeCierre()`
- `biometriaDisponible() -> TipoBiometria?`, `activarLoginBiometrico(_:) async throws`, `iniciarSesionConBiometria() async throws -> Bool`
- `mensajeDeError(_:porDefecto:) -> String`
- `ResultadoLogin`: `.sesionIniciada`, `.elegirOficina(referencia:oficinas:)`, `.sesionActivaEnOtroDispositivo(ticket:)`. Textos en `TextosAcceso`.

**`ServicioViajes`** (`dependencias.viajes`) — `trip.service.ts`
- Estado: `viajes: [Viaje]`, `viajesRecientes: [Viaje]`, `estadisticas: EstadisticasUsuario?`, `cargando: Bool`, `operacionesPendientes: Int`, `errorSincronizacion: String?`
- `cargarViajes(_ filtros: FiltrosViaje = .init()) async throws -> [Viaje]`, `viajes(desde:hasta:) async throws -> [Viaje]`
- `viaje(id:) async throws -> Viaje?` (con la ruta completa)
- `actualizarViaje(id:proposito:notas:) async throws -> Viaje`, `eliminarViaje(id:) async throws`
- `configuracionMillaje(proposito:) async throws -> ConfiguracionMillaje`, `configuracionIRS() async throws -> ConfiguracionIRS`
- `cargarEstadisticas() async throws -> EstadisticasUsuario`, `estadisticasGuardadas() async throws -> EstadisticasUsuario`
- `millajeUltimosSieteDias() async throws -> [MillajeDiario]`, `estimadoDelMes() async throws -> Double?`
- `sincronizarPendientes() async throws`, `limpiarCache()`
- Auxiliares: `FiltroHistorial` (búsqueda, propósito, fechas y filtros rápidos del historial; `aplicar(a:)`, `totalMillas(_:)`, `deduccionTotal(_:)`) y `Deducciones` (`total(_:)`, `enCurso(millas:tarifa:)`, `textoEnCurso(millas:tarifa:moneda:)`).

**`ServicioPerfil`** (`dependencias.perfil`) — `tracking-api.service.ts` + contacto/avatar + preferencias
- Estado: `vehiculos: [Vehiculo]`, `urlFotoPerfil: URL?`, `preferencias: Preferencias`
- `contacto() async throws -> ContactoCliente`, `refrescarFotoPerfil() async`, `subirFotoPerfil(_ jpeg: Data) async throws -> ResultadoFotoPerfil`
- `cargarVehiculos() async throws -> [Vehiculo]`, `vehiculo(id:) async throws -> Vehiculo`
- `crearVehiculo(_: DatosVehiculo) async throws -> Vehiculo`, `actualizarVehiculo(id:_:) async throws -> Vehiculo`, `eliminarVehiculo(id:) async throws`
- `vehiculoPredeterminado() async throws -> Vehiculo?`, `marcarPredeterminado(_:) async throws -> Vehiculo`
- `subirFotoVehiculo(_ jpeg: Data, id:)`, `quitarFotoVehiculo(id:)`, `refrescarVehiculo(id:)`, `fotoVehiculo(_:) -> Data?` (`/mobile/vehicles/{id}/photo`). Las pantallas usan `dependencias.fotosVehiculo` (`FotosVehiculo`): sube, espera la revisión (3, 6, 12 y 24 s), ofrece reintentar y guarda las imágenes en memoria por `fileId`.
- Acceso de la oficina a la app (`Datos/AccesoAplicacion.swift`): gracia, oficinas sin acceso en el login, motivo del cierre de sesión y exportación a CSV de los viajes sin sincronizar. `AvisoAccesoApp` lo muestra en Inicio y Tracking. Un viaje que Mobile rechaza por acceso queda apartado en la cola (`held`), nunca se borra.
- `datosVehiculoNuevo(placa:marca:modelo:anio:color:millaje:) -> DatosVehiculo`
- `Preferencias` (observable, se guarda al asignar): `minutosAutoStop`, `deteccionConduccion`, `propositoPorDefecto`, `modoOscuro`, `notificaciones`, `idioma`, `tamanoLetra`.

**`ServicioTracking`** (`dependencias.tracking`) — `gps-tracking.service.ts`
- Estado: `estado: EstadoTracking` (`isTracking`, `isPaused`, `currentDistance` millas, `currentSpeed` mph, `elapsedTime` segundos, `routePoints`, `currentPosition`, `purpose`), `conduccionDetectada`, `vehiculoDetenido`, `segundosDetenido`, `minutosAutoStop`, `permiso: PermisoUbicacion`, `ultimoViajeGuardado: Viaje?`, `ultimoCierreAutomatico: Bool`
- `solicitarPermisos() async throws -> Bool`, `posicionActual() async -> PuntoGPS?`
- `iniciar(proposito:) async throws`, `pausar() async throws`, `reanudar() async throws`
- `detener(automatico: Bool = false) async throws -> Viaje?`, `cancelar() async throws`
- `fijarMinutosAutoStop(_:)`, `iniciarDeteccionConduccion() async`, `detenerDeteccionConduccion()`
- `suspenderParaCerrarSesion() async throws`

### Piezas internas

| Tipo | Qué hace |
| --- | --- |
| `Entorno` | `urlAPI`, rutas de la API, parámetros del GPS, moneda, centro del mapa |
| `ClienteAPI` | URLSession + JSON; token Bearer; 401 → renovar → repetir → cierre forzado (`auth.interceptor.ts`) |
| `SesionCliente` | Tokens en el llavero, claims del JWT, vigencia, identidad y ámbito de la cuenta |
| `ColaViajes` | Cola durable por cuenta (`mobile-trip-sync.service.ts`): mismas claves y JSON que la app híbrida |
| `ProveedorUbicacion`, `Distancias` | CoreLocation (también en segundo plano) y haversine |
| `AvisosLocales` | Notificaciones locales, insignia del icono y toques sobre un aviso (`dependencias.avisos`, ver abajo) |
| `Llavero`, `AlmacenPreferencias` | Llavero y UserDefaults (prefijo `TaxProMileage.`, el de Capacitor Preferences) |
| `ErrorAPI`, `ErrorApp`, `MensajesError` | Errores con los mensajes en español de la app híbrida |
| `DatosMuestra`, `Servicio…Muestra` | Datos y servicios en memoria |

### Modelos

`Viaje`, `EstadoViaje` (`InProgress`, `Completed`, `Paused`, `Cancelled`), `PropositoViaje` (`business`, `medical`, `moving`, `personal`, `charity`), `PuntoGPS`, `FiltrosViaje`, `EstadisticasUsuario`, `MillajeDiario`, `ConfiguracionMillaje`, `ConfiguracionIRS`, `Vehiculo`, `DatosVehiculo`, `EstadoTracking`, `PerfilCliente`, `OficinaCliente`, `ContactoCliente`, `RespuestaLogin`, `SolicitudLogin`, `SolicitudLoginOficina`, y los DTO de `/mobile` (`ViajeMovil`, `PuntoMovil`, `PaginaMovil`, `PaginaPuntos`, `EstadisticasMovil`).

### Servicios del portal (`Datos/Portal/`, también en `Dependencias`)

Cada uno tiene su protocolo, `Servicio…API(api:sesion:)` y `Servicio…Muestra()`, y expone si el módulo está disponible para la cuenta (plan de la oficina o permiso).

| `dependencias.` | Protocolo | Pantalla | Lo que lee el cascarón (`ResumenPortal`) |
| --- | --- | --- | --- |
| `solicitudes` | `ServicioSolicitudes` | `PantallaSolicitudes` | `porHacer`, `disponibilidad` |
| `documentos` | `ServicioDocumentos` | `PantallaDocumentos` | `archivos.count`, `hayMasEnServidor`, `disponibilidad` |
| `finanzas` | `ServicioFinanzas` | `PantallaFinanzas` | `disponibilidad` |
| `calendario` | `ServicioCalendario` | `PantallaCalendario` | `proximo?.cuando`, `disponibilidad` |
| `mensajes` | `ServicioMensajes` | `PantallaMensajes` (pestaña Chat) | `totalSinLeer` |
| `notificaciones` | `ServicioNotificaciones` | `PantallaNotificaciones` | `sinLeer` |
| `llamadas` | `ServicioLlamadas` | `PantallaLlamadas` | `perdidasSinVer`, `acceso` |
| `reuniones` | `ServicioReuniones` | `PantallaReuniones` | `enVivo`, `acceso` |
| `soporte` | `ServicioSoporte` | `PantallaSoporte` | `respuestasSinLeer`, `acceso` |

## Audio y video en vivo (llamadas y reuniones)

`Datos/Portal/Medios/` lleva el audio y el video por WebRTC, igual que el portal web. Es el único paquete de terceros del proyecto: `https://github.com/stasel/WebRTC` (el `WebRTC.xcframework` de Google), fijado en `project.yml`.

| Archivo | Qué hace |
| --- | --- |
| `ProveedorMediosWebRTC` | Implementa `ProveedorMedios` (`Datos/Portal/Llamadas/ProveedorMedios.swift`): llamadas 1:1 (`active-call.service.ts`) y reuniones en malla (`active-meeting.service.ts`). Arriba del archivo está la lista de eventos y comandos que usa. |
| `EnlacePar` | Un `RTCPeerConnection` contra un par: cuatro emisores en orden fijo, negociación con colisiones, reinicio ICE (`peer-connection-factory.ts`). |
| `MediosLocales` | Micrófono y cámara, permisos, sesión de audio (auricular / altavoz) y tonos de llamada. |
| `SenalizacionMedios` | Piezas puras: cargas de los eventos, política ICE, ajuste de Opus en el SDP. |
| `VistaVideoWebRTC` | `RTCMTLVideoView` para SwiftUI. |

`Dependencias.medios` lo crea con los servicios reales y `TaxoffixMileageApp` lo inyecta con `.environment(\.proveedorMedios, …)`; con `-uiPreviewData` es nil y las pantallas lo explican. La llamada entrante y la llamada en curso se ven sobre cualquier pantalla (`presentaLlamadasEntrantes()`, una ventana propia); para llamar desde cualquier sitio: `.presentaLlamada(a: $contacto)`.

No cubre: reuniones con estrategia SFU (mediasoup; la antesala ofrece el portal web sin pedir permisos), compartir la pantalla del iPhone, levantar la mano y reacciones. Con la app cerrada o el iPhone bloqueado, `TimbreLlamadas` recibe el push VoIP y `LlamadaDelSistema` lo hace sonar con CallKit (hace falta un iPhone real y la clave de Apple guardada en TaxOffix Console). La llamada sigue en segundo plano. El simulador no tiene cámara: ahí todo es solo audio.

## Notificaciones locales

`Datos/AvisosLocales.swift` (`dependencias.avisos`) publica avisos con `UNUserNotificationCenter`, como los avisos locales de `mobile-push.service.ts` y `sendDrivingNotification`. `TaxoffixMileageApp.init` lo arranca con `instalar(estadoApp:)` (ahí queda puesto el delegado, antes de terminar el lanzamiento). No usa vistas ni abre otro socket: escucha el `TiempoReal` compartido y observa los servicios.

| Aviso | Origen | Título / texto | Al tocarlo |
| --- | --- | --- | --- |
| Mensaje de chat de otra persona | evento `chat.message.new` | nombre del remitente (o "Nuevo mensaje") / el texto recortado, "Te enviaron un archivo" o "Nota de voz" | pestaña Chat con esa conversación |
| Notificación del portal | evento `notification.received` | los suyos | Más → Notificaciones |
| Llamada entrante | `ServicioLlamadas.entrante` | "Llamada entrante" / "Videollamada de tu oficina" o "Llamada de tu oficina" | Más → Llamadas |
| Conducción sin recorrido en curso | `ServicioTracking.conduccionDetectada` | "¿Estás conduciendo?" / "Toca para registrar las millas de este viaje." | pestaña Tracking |
| Vehículo detenido los minutos elegidos, con el recorrido abierto | `ServicioTracking.vehiculoDetenido` | "¿Ya llegaste?" / "Tu recorrido sigue abierto. Si vuelves a arrancar continúa; si no, se cierra solo." (se retira al arrancar o cerrar) | pestaña Tracking |
| Recorrido cerrado por auto-stop | `ServicioTracking.ultimoViajeGuardado` + `ultimoCierreAutomatico` | "Recorrido guardado" / "12.4 mi · Negocios" | pestaña Historial |

- El permiso se pide una vez, ya con sesión (nunca en el login; con `-uiPreviewData` no se pide solo). `avisos.permiso` es observable: `.noDeterminado`, `.concedido`, `.denegado`.
- Ajustes → Personalización → "Notificaciones" (`Preferencias.notificaciones`) enciende o apaga todos los avisos y la insignia; si iOS tiene el permiso denegado, la fila lo dice y ofrece "Abrir Ajustes".
- Con la app al frente no hay tira para la llamada (ya está su pantalla) ni para la conversación que está abierta. Los avisos de conducción y de recorrido guardado solo se publican con la app en segundo plano. No avisan los mensajes propios, los de sistema ni los de una conversación silenciada.
- La insignia del icono es mensajes sin leer + notificaciones sin leer; vuelve a cero al cerrar sesión.
- Cada aviso guarda la cuenta (`account` = `SesionCliente.identidad`, el `accountKey` de la app híbrida) y la sección (`section`: `chat`, `calls`, `notifications`, `tracking`, `history`). Un toque con otra cuenta en sesión no hace nada, y al cerrar sesión o cambiar de cuenta se retiran los avisos. Si el toque abre la app, el destino espera a que haya sesión y el contenedor principal esté en pantalla.
- Son avisos locales: solo llegan mientras el proceso está vivo (app abierta, o en segundo plano con un recorrido o una llamada en curso). Con la app cerrada no llega nada hasta tener push remoto.

### Push remoto (pendiente)

El servidor solo envía push por Firebase. Para activarlo en iPhone hace falta: `GoogleService-Info.plist` de `com.taxoffix.mileage`, el SDK FirebaseMessaging, una clave APNs subida a Firebase y el entitlement de push (`aps-environment`). El token FCM se registra con `POST /notifications/push/devices` y cuerpo `{ platform: "Apns", token: <token FCM>, deviceId }` (devuelve `{ id }`), y se da de baja con `DELETE /notifications/push/devices/{id}` al cerrar sesión; ver `src/app/communication/mobile-push.service.ts`. Los datos del push (`account`, `section`, `conversationId`…) usan las mismas claves que `AvisosLocales` ya atiende al tocar.

## Fuera de alcance por ahora

Notificaciones push remotas (arriba) y el historial de rutas frecuentes (`route-history.service.ts`). El mapa va con MapKit: no se agregó Mapbox. El único paquete de terceros es WebRTC (arriba).
