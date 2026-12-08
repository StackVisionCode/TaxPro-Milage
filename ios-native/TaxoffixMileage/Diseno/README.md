# Diseno — sistema de diseño de Taxoffix Mileage (SwiftUI, iOS 17+)

Traducción a SwiftUI del sistema v2 "glass / cielo" (`src/theme/v2.scss` y `milage.pen`).
Solo SwiftUI + Foundation; no depende de la capa de datos.

## Antes de empezar

- **Solo modo claro.** Pon `.preferredColorScheme(.light)` en la raíz de la app.
- **Fuentes.** `Inter-Regular`, `Inter-Medium`, `Inter-SemiBold`, `Inter-Bold` deben estar en el paquete y en `UIAppFonts` (Info.plist). Si faltan, SwiftUI usa la fuente del sistema.
- **Recursos** (catálogo de imágenes): `sky` (nubes), `infinity-3d-tilt` (esquina de la tarjeta de vidrio), `infinity-3d` (fondo de llamadas).
- Nunca escribas hexadecimales, tamaños de fuente o radios sueltos en una pantalla: usa `Paleta`, `Font.…` y `Medidas`.
- Los altos son mínimos (`minHeight`): el texto crece con Dynamic Type. Los botones solo de icono piden siempre una `etiqueta` para VoiceOver.

## Esqueleto de una pantalla

```swift
ScrollView {
    VStack(alignment: .leading, spacing: Medidas.separacion) {
        EncabezadoPagina("Historial", subtitulo: "4 viajes en los últimos 7 días") {
            BotonVidrio(simbolo: "slider.horizontal.3", etiqueta: "Filtros") { }
        }
        HStack(spacing: Medidas.separacionCorta) {
            TarjetaCifra("Millas", valor: "49.4", tono: .cielo)
            TarjetaCifra("Viajes", valor: "4", tono: .lila)
            TarjetaCifra("Deducción", valor: "$33.10", tono: .menta)
        }
        VStack(spacing: Medidas.separacionSeccion) {
            EncabezadoSeccion("Hoy")
            ListaTarjeta {
                FilaLista("Negocios", subtitulo: "Hoy, 8:15 AM · 24 min",
                          mosaico: Mosaico(simbolo: "briefcase"), valor: "12.48 mi", nota: "$8.36") { }
            }
        }
    }
    .padding(.horizontal, Medidas.margen)
    .padding(.top, 12)
}
.fondoCielo()
```

## Archivos y tipos

### `Colores.swift`

| Tipo | Qué es |
|---|---|
| `Color.init(hex:opacidad:)` | Color desde un hexadecimal RGB. |
| `Paleta` | Todos los colores: `fondo`, `tarjeta`, `linea`, `tinta`, `apagado`, `sub`, `primario`, `primarioSuave`, `primarioClaro`, `verde`, `rojo`, `verdeVivo`, `cieloArriba`, `cieloMedio`, pasteles (`menta`/`mentaTinta`, `lila`/`lilaTinta`, `cielo`/`cieloTinta`, `mantequilla`/`mantequillaTinta`, `rosa`/`rosaTinta`), `pestanaInactiva`, `flecha`, `agarre`, `esqueleto`, `sombra`, `cargadorTrazo`, `cargadorCabeza`, `accesoClaro`/`accesoMedio`/`accesoFondo`, `llamadaAzulArriba`, `llamadaOscuro`. |
| `TonoPastel` | `.cielo, .menta, .lila, .mantequilla, .rosa, .neutro` con `fondo`, `tinta` y `tintaMosaico`. |

```swift
Text("Activo").foregroundStyle(TonoPastel.menta.tinta).background(TonoPastel.menta.fondo)
```

### `Tipografia.swift`

| Estilo | Tamaño / peso | Modificador completo (fuente + tracking + color) |
|---|---|---|
| `.tituloPagina` | 30 medium | `.estiloTituloPagina()` (tracking −1, encabezado) |
| `.tituloSeccion` | 20 semibold | `.estiloTituloSeccion()` (tracking −0.4, encabezado) |
| `.tituloHoja` | 18 medium | `.estiloTituloHoja()` (tracking −0.3) |
| `.cifraGrande` | 32 medium | `.estiloCifraGrande()` (tracking −1, dígitos fijos) |
| `.cifra` | 22 semibold | `.estiloCifra()` (tracking −0.5, dígitos fijos) |
| `.cuerpo` / `.cuerpoFuerte` | 16 regular / semibold | — |
| `.detalle` / `.detalleFuerte` | 13 regular / 14 medium | `.estiloDetalle()` (apagado) / `.estiloSubtitulo()` (sub) |
| `.etiqueta` | 12 medium | — |
| `.boton` / `.pildora` | 16 / 14 semibold | — |
| `.pestana` | 11 semibold | — |

`Font.inter(_ tamano:, _ peso: PesoInter = .regular, relativa: Font.TextStyle = .body)` para casos fuera de escala. `PesoInter`: `.regular, .medio, .seminegrita, .negrita`. Todos los modificadores `estilo…` aceptan `color:`.

```swift
Text("$1,248.50").estiloCifraGrande()
Text("Hoy, 8:15 AM").font(.detalle).foregroundStyle(Paleta.apagado)
```

### `Medidas.swift`

`Medidas`: `margen` 20, `separacion` 20, `separacionSeccion` 10, `separacionCorta` 8, `rellenoTarjeta` 16, `rellenoVidrio` 20, `sangriaTitulo` 4, `radioTarjeta` 24, `radioVidrio` 28, `radioHoja` 32, `radioCampo` 20, `radioMosaico` 14, `radioAviso` 16, `radioInsignia` 12, `tactil` 44, `altoBoton` 56, `altoBotonPequeno` 50, `altoChip` 40, `altoCampo` 56, `altoCampoSobreAzul` 54, `altoBusqueda` 48, `altoBarraPestanas` 62, `ladoMosaico` 44, `ladoMosaicoAjuste` 40, `infinitoTarjeta` 150×96.

### `FondoCielo.swift`

| Tipo | Qué es |
|---|---|
| `FondoCielo(nubes: Bool = true)` | Fondo a pantalla completa: cielo arriba fundido al gris. |
| `.fondoCielo(nubes: Bool = true)` | Modificador que lo pone detrás de la pantalla. |
| `.fondoLienzo()` | Fondo gris liso, sin cielo. |
| `CieloHeroe(alto: CGFloat = 240, nubes: Bool = false)` | Franja de cielo que se desvanece a transparente; va encima de un mapa. |

```swift
ZStack(alignment: .top) { Mapa(); CieloHeroe(); encabezado }
```

### `Vidrio.swift`

| Modificador | Qué hace |
|---|---|
| `.vidrio(_ forma:, relleno: Double = 0.72, filo: Double = 0.8, sombra: Bool = false)` | Superficie de vidrio (desenfoque + blanco + filo) con cualquier `InsettableShape`. |
| `.vidrioSobreAzul(_ forma:, relleno: Double = 0.2, filo: Double = 0.3)` | Vidrio para fondos azules u oscuros. |

```swift
Label("GPS activo", systemImage: "circle.fill").font(.pildora)
    .padding(.horizontal, 16).frame(minHeight: 40).vidrio(Capsule())
```

### `Botones.swift`

| Tipo | Qué es |
|---|---|
| `BotonPrimario(_ titulo:, simbolo: String? = nil, variante: VarianteBoton = .primario, tamano: TamanoBoton = .normal, cargando: Bool = false, anchoCompleto: Bool = true, accion:)` | Píldora de 56 pt (50 con `.pequeno`). `cargando` muestra el infinito y bloquea los toques. |
| `VarianteBoton` | `.primario, .fantasma, .suave, .peligro, .sobreAzul`. |
| `TamanoBoton` | `.normal` (56), `.pequeno` (50). |
| `EstiloBotonPrimario(_ variante: = .primario, tamano: = .normal, anchoCompleto: = true)` | El mismo aspecto como `ButtonStyle`. |
| `BotonVidrio(simbolo:, etiqueta:, sobreAzul: Bool = false, accion:)` | Círculo de vidrio de 44 pt con icono. |
| `BotonVidrio(_ titulo:, simbolo: String? = nil, simboloAlFinal: Bool = true, sobreAzul: Bool = false, accion:)` | Píldora de vidrio con texto. |
| `EstiloBotonVidrio(conTexto: Bool = false, sobreAzul: Bool = false)` | El vidrio como `ButtonStyle`. |
| `BotonRedondo(simbolo:, etiqueta:, lado: CGFloat = 44, fondo: Color = Paleta.primario, color: Color = .white, accion:)` | Círculo relleno (el "+" del inicio, colgar/aceptar llamada). |
| `EstiloPresionable()` | `ButtonStyle` mínimo para elementos tocables a medida. |

```swift
BotonPrimario("Iniciar recorrido", simbolo: "play") { iniciar() }
BotonPrimario("Iniciar sesión", variante: .fantasma, cargando: entrando) { entrar() }
    .disabled(!formularioValido)
HStack(spacing: Medidas.separacionCorta) {
    BotonPrimario("Cancelar", variante: .suave, tamano: .pequeno) { }
    BotonPrimario("Guardar", tamano: .pequeno) { }
}
BotonVidrio(simbolo: "bell", etiqueta: "Notificaciones") { }
BotonVidrio("Recorrido", simbolo: "arrow.up.right") { }
BotonRedondo(simbolo: "plus", etiqueta: "Iniciar recorrido") { }
```

### `Chips.swift`

| Tipo | Qué es |
|---|---|
| `Chip(_ titulo:, simbolo: String? = nil, seleccionado: Bool, accion:)` | Píldora de filtro de 40 pt. |
| `FilaDeChips(_ opciones: [Valor], seleccion: Binding<Valor>, margen: CGFloat = Medidas.margen, simbolo: (Valor) -> String? = { _ in nil }, titulo: (Valor) -> String)` | Fila desplazable ligada a una selección (`Valor: Hashable`). |
| `Insignia(_ texto:, tono: TonoPastel = .cielo, simbolo: String? = nil)` | Etiqueta pastel pequeña. |

```swift
FilaDeChips(Periodo.allCases, seleccion: $periodo) { $0.titulo }
    .padding(.horizontal, -Medidas.margen)   // si el padre ya tiene margen: la fila sangra hasta el borde
Insignia("Activo", tono: .menta)
```

### `Tarjetas.swift`

| Tipo | Qué es |
|---|---|
| `Tarjeta(relleno: CGFloat = 16) { … }` | Tarjeta blanca de radio 24. |
| `TarjetaVidrio(infinito: Bool = false, relleno: CGFloat = 20) { contenido }` | Tarjeta de vidrio de radio 28. |
| `TarjetaVidrio(infinito:, relleno:) { encabezado } contenido: { … }` | Con encabezado: comparte la franja superior con el infinito 3D; el contenido empieza debajo. |
| `InfinitoDecorativo(tamano: CGSize = Medidas.infinitoTarjeta)` | El infinito 3D inclinado, por si hay que colocarlo a mano. |
| `TarjetaCifra(_ etiqueta:, valor:, tono: TonoPastel = .neutro, simbolo: String? = nil)` | Tarjeta pastel con etiqueta y cifra. |
| `HojaBlanca(agarre: Bool = true, separacion: CGFloat = 16, sombra: Bool = false) { … }` | Hoja blanca con esquinas superiores de 32 y agarre; ya aplica el margen lateral. |

```swift
TarjetaVidrio(infinito: true) {
    Text("Millas 2026").font(.pildora)
} contenido: {
    Text("Tu deducción estimada").estiloSubtitulo()
    Text("$1,248.50").estiloCifraGrande()
}

VStack(spacing: 0) {
    Spacer()
    HojaBlanca(sombra: true) {
        Text("Propósito del viaje").estiloTituloHoja()
        BotonPrimario("Iniciar recorrido", simbolo: "play") { }
    }
}
```

### `Filas.swift`

| Tipo | Qué es |
|---|---|
| `Mosaico(simbolo:, tono: TonoPastel = .cielo, forma: FormaMosaico = .redondeado, lado: CGFloat = 44)` | Cuadro pastel con SF Symbol. |
| `Mosaico(iniciales:, tono:, forma:, lado:)` | Cuadro pastel con iniciales. `Mosaico.iniciales(de: "Marta Peña")` → `"MP"`. |
| `FormaMosaico` | `.redondeado` (radio 14), `.circular`. |
| `FilaLista(_ titulo:, subtitulo: String? = nil, mosaico: Mosaico? = nil, valor: String? = nil, nota: String? = nil, tonoNota: TonoNota = .verde, flecha: Bool = false, accion: (() -> Void)? = nil)` | Fila estándar. Con `accion` es un botón. |
| `TonoNota` | `.verde, .primario, .peligro, .apagado`. |
| `FilaAjuste(_ titulo:, descripcion: String? = nil, simbolo:, tono: TonoPastel = .neutro) { final }` | Fila de ajuste con contenido libre al final (`Menu`, `Picker`…). |
| `FilaAjuste(_:descripcion:simbolo:tono:valor:flecha:accion:)` | Con valor de texto; con `accion` es un botón y muestra flecha. |
| `FilaAjuste(_:descripcion:simbolo:tono:activo:)` | Con interruptor (`Binding<Bool>`). |
| `FilaAjuste(_:descripcion:simbolo:tono:accion:)` | Sin nada al final. |
| `ValorAjuste(_ texto:, flecha: Bool = true)`, `InterruptorAjuste(_ activo:, etiqueta:)`, `FlechaFila()` | Piezas del extremo derecho, por si montas una fila propia. |
| `ListaTarjeta(enTarjeta: Bool = true) { filas }` | Tarjeta blanca que apila filas con líneas entre ellas. `enTarjeta: false` para usarla dentro de una `HojaBlanca`. |
| `.separadorDeFila()` | Para que una fila propia dibuje su línea dentro de `ListaTarjeta`. |

```swift
ListaTarjeta {
    ForEach(viajes) { v in
        FilaLista(v.titulo, subtitulo: v.detalle, mosaico: Mosaico(simbolo: "briefcase"),
                  valor: v.millas, nota: v.deduccion) { abrir(v) }
    }
}
ListaTarjeta {
    FilaAjuste("Auto-stop", simbolo: "timer", valor: "5 min") { elegir() }
    FilaAjuste("Detectar conducción", simbolo: "car", activo: $detectar)
    FilaAjuste("Versión", simbolo: "info.circle", valor: "1.0.0")
}
```

### `CampoTexto.swift`

| Tipo | Qué es |
|---|---|
| `CampoTexto(_ marcador:, texto: Binding<String>, simbolo: String? = nil, seguro: Bool = false, estilo: EstiloCampo = .blanco)` | Campo de 56 pt blanco (radio 20) o `.sobreAzul` (píldora translúcida de 54 pt). `seguro` añade el ojo. |
| `EstiloCampo` | `.blanco`, `.sobreAzul`. |
| `CampoBusqueda(_ marcador: String = "Buscar", texto: Binding<String>)` | Buscador en píldora blanca de 48 pt. |

```swift
CampoTexto("Correo electrónico", texto: $correo, simbolo: "envelope", estilo: .sobreAzul)
    .keyboardType(.emailAddress).textContentType(.username)
    .textInputAutocapitalization(.never).autocorrectionDisabled()
CampoTexto("Contraseña", texto: $clave, simbolo: "lock", seguro: true, estilo: .sobreAzul)
    .textContentType(.password).submitLabel(.go).onSubmit { entrar() }
```

### `Encabezados.swift`

| Tipo | Qué es |
|---|---|
| `EncabezadoPagina(_ titulo:, subtitulo: String? = nil, subtituloArriba: Bool = false) { final }` | Título de pantalla + subtítulo + hueco a la derecha (el cierre `final` es opcional). |
| `EncabezadoSeccion(_ titulo:, tituloAccion: String? = nil, simboloAccion: String? = nil, accion: (() -> Void)? = nil)` | Título de sección con enlace opcional. |

```swift
EncabezadoPagina("Mi perfil", subtitulo: "Tu cuenta, vehículos y tracking") {
    BotonVidrio(simbolo: "gearshape", etiqueta: "Ajustes") { }
}
EncabezadoSeccion("Vehículos", tituloAccion: "Agregar", simboloAccion: "plus") { agregar() }
```

### `CargadorInfinito.swift`

| Tipo | Qué es |
|---|---|
| `CargadorInfinito(tamano: CGFloat = 72, claro: Bool = false, etiqueta: String = "Cargando")` | El infinito animado (1.6 s por vuelta). `claro` para fondos azules. Quieto con "Reducir movimiento". |
| `FormaInfinito` | El trazo como `Shape` (proporción 2:1). |
| `PantallaCarga(_ mensaje: String = "Cargando…")` | Cargador centrado con texto, a pantalla completa. |

```swift
if cargando { CargadorInfinito(tamano: 32) }
```

### `BarraPestanas.swift`

| Tipo | Qué es |
|---|---|
| `ElementoPestana` | Protocolo (`Hashable`) con `titulo` e `icono` (nombre de la imagen de plantilla en `Assets.xcassets`; la pestaña activa usa el mismo icono, sin variante rellena). |
| `PestanaPrincipal` | `.inicio, .historial, .tracking, .chat, .mas` con los iconos `tab-*` (ya cumple `ElementoPestana`, `CaseIterable`, `Identifiable`). |
| `BarraPestanas(seleccion: Binding<P>, insignias: [P: Int] = [:], alRepetir: ((P) -> Void)? = nil)` | Barra con todos los casos de un `enum` `CaseIterable`. |
| `BarraPestanas(_ pestanas: [P], seleccion:, insignias:, alRepetir:)` | Barra con una lista concreta. |

```swift
@State private var pestana = PestanaPrincipal.inicio

Group {
    switch pestana {
    case .inicio: PantallaInicio()
    // …
    }
}
.frame(maxWidth: .infinity, maxHeight: .infinity)
.safeAreaInset(edge: .bottom, spacing: 0) {
    BarraPestanas(seleccion: $pestana, insignias: [.chat: sinLeer])
}
```

### `Estados.swift`

| Tipo | Qué es |
|---|---|
| `EstadoVacio(simbolo:, titulo:, mensaje: String? = nil, tituloAccion: String? = nil, accion: (() -> Void)? = nil)` | Lista sin datos. |
| `Aviso(_ mensaje:, tipo: TipoAviso = .error, simbolo: String? = nil)` | Banda de error (rosa) o información (cielo). |
| `TipoAviso` | `.error`, `.info`. |
| `Esqueleto(alto: CGFloat = 72, ancho: CGFloat? = nil, radio: CGFloat = 24)` | Bloque gris de carga. |

```swift
if let error { Aviso(error) }
if cargando { Esqueleto() } else if viajes.isEmpty {
    EstadoVacio(simbolo: "car", titulo: "Sin viajes todavía", mensaje: "Inicia tu primer recorrido.")
}
```

### `FondoInfinito.swift`

| Tipo | Qué es |
|---|---|
| `FondoInfinito(_ tono: TonoFondoInfinito = .azul, decorado: Bool = true)` | Fondo de llamadas con el infinito 3D gigante recortado. |
| `TonoFondoInfinito` | `.azul` (llamada en curso), `.oscuro` (llamada entrante). |

```swift
contenidoLlamada
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background { FondoInfinito(.oscuro) }
```

### `LemaAnimado.swift`

| Tipo | Qué es |
|---|---|
| `LemaAnimado(palabras: [String] = ["Registra", "Deduce", "Ahorra"], tamano: CGFloat = 42, separacion: CGFloat = 15, intervalo: Double = 1)` | Pila animada de palabras del acceso. Propiedad `alto` (tres filas). |
| `FondoAcceso(inicioAzul: CGFloat = 190, tamanoLema: CGFloat = 42)` | Blanco que se funde en azul; `inicioAzul` = puntos desde arriba de la pantalla hasta justo encima de la tercera fila del lema. |

```swift
ZStack(alignment: .top) {
    FondoAcceso(inicioAzul: 215)
    VStack(alignment: .leading, spacing: 16) {
        LemaAnimado().padding(.leading, 16).padding(.top, 48)   // 40 pt desde el borde
        Spacer()
        CampoTexto("Correo electrónico", texto: $correo, simbolo: "envelope", estilo: .sobreAzul)
        BotonPrimario("Iniciar sesión", simbolo: "arrow.right.to.line", variante: .fantasma, cargando: entrando) { }
        BotonPrimario("Usar Face ID", simbolo: "faceid", variante: .sobreAzul) { }
    }
    .padding(.horizontal, 24)
}
```

## Comprobar que compila

```sh
env -u CC -u CXX -u LD -u AR -u CPP -u OBJC -u NM -u RANLIB -u STRIP -u LIBTOOL -u CFLAGS -u CPPFLAGS -u LDFLAGS -u CXXFLAGS -u SDKROOT \
  PATH="/usr/bin:/bin:/usr/sbin:/sbin" xcrun --sdk iphonesimulator swiftc -typecheck \
  -target arm64-apple-ios17.0-simulator $(find Diseno -name '*.swift')
```
