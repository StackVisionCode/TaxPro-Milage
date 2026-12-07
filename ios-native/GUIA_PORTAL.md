# Guía para portar el portal del cliente a la app nativa

La app nativa (`ios-native/`, Swift 5 · SwiftUI · iOS 17+, textos en español) ya tiene millas
(login, inicio, tracking, historial, perfil, ajustes). Ahora se le añaden TODOS los módulos del
portal del cliente que están diseñados en `milage.pen`. Varios agentes trabajan a la vez, cada
uno en sus carpetas. Esta guía es común a todos.

## Fuentes

| Qué | Dónde |
|---|---|
| Comportamiento y contratos del API (fuente de verdad) | `/Users/enger/Desktop/code/STV/CLIENTTAXPROFRONTEND/src/app` — portal web Angular. Rutas en `app.routes.ts`; servicios en `core/**` y `services/**`; pantallas en `components/customer-*`; acceso por módulo en `core/access/portal-features.ts`; URL base en `environments/`. La interfaz está en inglés: tradúcela al español. |
| Lo que la app híbrida ya hace con chat/llamadas/reuniones desde móvil | `/Users/enger/Desktop/code/STV/TaxPro-Milage/src/app/communication/` y `COMMUNICATION.md` |
| Diseño | `/Users/enger/Desktop/code/STV/TaxPro-Milage/milage.pen` (nunca lo leas con Read/Grep). Carga la herramienta con ToolSearch `select:mcp__pencil__get_screenshot` y pide los nodos que te toquen (`filePath` = esa ruta). |
| Capa de datos existente | `ios-native/README.md`, `TaxoffixMileage/Datos/` (`ClienteAPI`, `SesionCliente`, `Errores`, modelos, `Muestras/`) |
| Sistema de diseño | `TaxoffixMileage/Diseno/README.md` — úsalo; no restyles desde cero |
| Pantallas ya hechas (imita su estilo de código) | `TaxoffixMileage/Pantallas/Historial/`, `Perfil/`, `Inicio/` |

## Convenciones obligatorias (otros agentes dependen de estos nombres)

**Datos** — un archivo o carpeta por módulo dentro de `TaxoffixMileage/Datos/Portal/`:

- Protocolo `ServicioX: AnyObject, Observable` (`@MainActor`), con el estado que las pantallas observan.
- Implementación real `ServicioXAPI` con `init(api: ClienteAPI, sesion: SesionCliente)`.
- Implementación de muestra `ServicioXMuestra` con `init()` y datos realistas en español
  (se usa con el argumento de arranque `-uiPreviewData` y en las vistas previas).
- Modelos `Codable` con nombres de tipo en español y propiedades iguales al JSON del API.
- Los nombres son fijos: `ServicioSolicitudes`, `ServicioDocumentos`, `ServicioFinanzas`,
  `ServicioCalendario`, `ServicioMensajes`, `ServicioNotificaciones`, `ServicioLlamadas`,
  `ServicioReuniones`, `ServicioSoporte`.
- `Dependencias` (en `App/`) expone: `solicitudes`, `documentos`, `finanzas`, `calendario`,
  `mensajes`, `notificaciones`, `llamadas`, `reuniones`, `soporte`. Ese cableado lo hace el agente
  de navegación; tú solo creas los tipos con los `init` indicados. Si necesitas otra dependencia
  en el `init` (por ejemplo otro servicio), dilo en tu informe.
- Cada módulo puede estar desactivado para una oficina o cliente (`portal-features.ts`): porta esa
  regla y expón en tu servicio si el módulo está disponible y por qué no (plan / permiso).

**Pantallas** — una carpeta por módulo dentro de `TaxoffixMileage/Pantallas/`:

- Nombres fijos y sin argumentos: `PantallaSolicitudes`, `PantallaDocumentos`, `PantallaFinanzas`,
  `PantallaCalendario`, `PantallaNotificaciones`, `PantallaLlamadas`, `PantallaReuniones`,
  `PantallaSoporte`. Se EMPUJAN sobre un `NavigationStack` ajeno (no crees uno propio), ocultan la
  barra de navegación del sistema y llevan su propio botón de vidrio para volver.
- `PantallaMensajes` es la raíz de la pestaña Chat: esa sí tiene su propio `NavigationStack`.
- Quien empuja una pantalla le aplica `.cubreBarraPestanas()` (ver
  `Pantallas/Principal/ControlBarraPestanas.swift`). Dentro de tu módulo, hazlo en tus propios `push`.
- Servicios vía `@Environment(Dependencias.self)`; pestaña activa vía `@Environment(EstadoApp.self)`.
- Estados de primera clase: carga (esqueletos / `CargadorInfinito`), vacío (`EstadoVacio`), error con
  reintento (`Aviso`), módulo no disponible, acción bloqueada por permiso.
- `#Preview` con `.conDatosDeMuestra()`.
- Accesibilidad: etiquetas en botones de solo icono, objetivos de 44 pt, Dynamic Type sin recortes.

## Reglas

- Solo escribe en las carpetas que te asigna tu encargo. Si la capa de datos común, el sistema de
  diseño u otra pantalla tiene un fallo o le falta algo, NO lo cambies: resuélvelo en tu carpeta e infórmalo.
- Sin paquetes de terceros (la única excepción aprobada es WebRTC, para `Datos/Portal/Medios/`). Sin UIKit salvo que SwiftUI no alcance.
- No inventes contratos: cada endpoint, parámetro y campo debe salir del código del portal web.
  Donde tengas que suponer algo, anótalo para el informe.
- Nunca simules una función que no existe. Si algo no se puede hacer de verdad en esta pasada,
  muestra un mensaje claro ("Disponible próximamente en iPhone") en vez de un botón muerto o datos falsos.
- Verifica con comprobación de tipos de todo el módulo (rápido, sin Xcode), con entorno limpio
  porque este shell exporta variables de conda que rompen las herramientas de Apple:

  ```
  cd /Users/enger/Desktop/code/STV/TaxPro-Milage/ios-native && \
  env -i HOME="$HOME" USER="$USER" PATH="/usr/bin:/bin:/usr/sbin:/sbin" \
  xcrun --sdk iphonesimulator swiftc -typecheck -target arm64-apple-ios17.0-simulator \
  $(find TaxoffixMileage -name '*.swift')
  ```

  Otros agentes editan otras carpetas a la vez: verás errores en archivos ajenos y tipos que aún no
  existen; ignóralos, pero tus archivos deben quedar sin errores. Si el comando aborta con
  "input file was modified during the build", copia las fuentes a una carpeta temporal y comprueba ahí.
- NO ejecutes xcodebuild, xcodegen, simuladores ni pruebas (la Mac está muy cargada y las
  compilaciones chocarían). Nada de comandos git que cambien estado.

## Informe final (breve)

Archivos escritos · superficie pública de tu servicio (métodos y estado) · estados y acciones
implementados · qué del portal web no portaste y por qué · contratos supuestos · fallos o carencias
que encontraste fuera de tus carpetas · si tus archivos pasan la comprobación de tipos.
