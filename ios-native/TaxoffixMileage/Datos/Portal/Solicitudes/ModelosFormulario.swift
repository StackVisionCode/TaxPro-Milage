import Foundation

// Esquema v1 de los formularios (`shared/data-collection/engine/form-definition.model.ts`).

/// `FormDefinition`.
struct DefinicionFormulario: Codable {
    struct Ajustes: Codable {
        var showProgress: Bool?
    }

    var schemaVersion: Int?
    var title: String?
    var description: TextoEnriquecido?
    var purpose: String?
    /// `singlePage` o `wizard`.
    var presentation: String?
    var settings: Ajustes?
    var pages: [PaginaFormulario]

    var esAsistente: Bool { presentation != "singlePage" }
    var muestraProgreso: Bool { settings?.showProgress != false }
}

/// `FormPage`.
struct PaginaFormulario: Codable, Identifiable {
    var id: String
    var title: String?
    var description: TextoEnriquecido?
    var visibleWhen: CondicionFormulario?
    var sections: [SeccionFormulario]
}

/// `FormSection`. Con `repeat` es un repetidor: sus respuestas viven en `values[section.id].rows`.
struct SeccionFormulario: Codable, Identifiable {
    var id: String
    var title: String?
    var description: TextoEnriquecido?
    var visibleWhen: CondicionFormulario?
    var `repeat`: RepeticionFormulario?
    var components: [ComponenteFormulario]
}

/// `FormRepeat`.
struct RepeticionFormulario: Codable {
    var minRows: Int
    var maxRows: Int
    var addLabel: String?
    var rowLabel: String?
}

/// `FormStyle`. En el iPhone todos los campos van a ancho completo; solo se respeta la alineación del texto.
struct EstiloFormulario: Codable {
    var width: String?
    var align: String?
    var textSize: String?
    var textColor: String?
    var background: String?
    var spacingTop: Int?
    var spacingBottom: Int?
}

/// `FormComponent`.
struct ComponenteFormulario: Codable, Identifiable {
    var id: String
    var type: String
    var key: String?
    var label: String?
    var help: TextoEnriquecido?
    var required: Bool?
    var requiredWhen: CondicionFormulario?
    var visibleWhen: CondicionFormulario?
    var style: EstiloFormulario?
    var props: [String: ValorJSON]?

    /// Los 15 tipos que guardan una respuesta; el resto son de diseño o de cumplimiento.
    static let tiposDeEntrada: Set<String> = [
        "text", "textarea", "number", "currency", "date", "email", "phone", "select", "radio",
        "checkboxGroup", "yesNo", "checkbox", "file", "address", "taxId",
    ]
    var esEntrada: Bool { Self.tiposDeEntrada.contains(type) }

    // Lectura de `props`, igual que `properties.ts`
    func texto(_ nombre: String) -> String? { props?[nombre]?.fTexto }
    func numero(_ nombre: String) -> Double? { props?[nombre]?.fNumero }
    func entero(_ nombre: String, _ porDefecto: Int) -> Int {
        guard let n = props?[nombre]?.fNumero, n.rounded() == n, abs(n) <= 2_147_483_647 else { return porDefecto }
        return Int(n)
    }
    func booleano(_ nombre: String, _ porDefecto: Bool) -> Bool { props?[nombre]?.fBool ?? porDefecto }
    func enriquecido(_ nombre: String) -> TextoEnriquecido? {
        guard let valor = props?[nombre], valor.fObjeto != nil else { return nil }
        return TextoEnriquecido(json: valor)
    }
    /// `options` de select, radio y checkboxGroup.
    var opciones: [OpcionFormulario] {
        (props?["options"]?.fLista ?? []).compactMap { opcion in
            guard let valor = opcion["value"]?.fTexto, let etiqueta = opcion["label"]?.fTexto else { return nil }
            return OpcionFormulario(value: valor, label: etiqueta)
        }
    }
    var valoresDeOpciones: Set<String> { Set((props?["options"]?.fLista ?? []).compactMap { $0["value"]?.fTexto }) }
}

struct OpcionFormulario: Identifiable, Equatable {
    var value: String
    var label: String
    var id: String { value }
}

/// `Condition`: exactamente una de `all`, `any`, `not`, `field` o `rows`.
final class CondicionFormulario: Codable {
    var all: [CondicionFormulario]?
    var any: [CondicionFormulario]?
    var not: CondicionFormulario?
    var field: String?
    var rows: String?
    var op: String?
    var value: ValorJSON?
}

/// `FormAnswers`.
struct RespuestasFormulario: Codable, Equatable {
    var schemaVersion: Int
    var values: [String: ValorJSON]

    init(schemaVersion: Int = 1, values: [String: ValorJSON] = [:]) {
        self.schemaVersion = schemaVersion
        self.values = values
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        values = try c.decodeIfPresent([String: ValorJSON].self, forKey: .values) ?? [:]
    }
}

/// `RepeaterRow`.
struct FilaRepetidor: Identifiable, Equatable {
    var rowId: String
    var values: [String: ValorJSON]
    var id: String { rowId }

    var json: ValorJSON { .objeto(["rowId": .texto(rowId), "values": .objeto(values)]) }
}

// MARK: - Texto enriquecido

/// `RichTextDocument`.
struct TextoEnriquecido: Codable {
    var type: String?
    var blocks: [BloqueTexto]

    init(blocks: [BloqueTexto]) {
        type = "doc"
        self.blocks = blocks
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decodeIfPresent(String.self, forKey: .type)
        blocks = try c.decodeIfPresent([BloqueTexto].self, forKey: .blocks) ?? []
    }

    /// Desde un valor suelto de `props` (callout, heading, paragraph, instrucciones).
    init?(json: ValorJSON) {
        guard let datos = try? JSONEncoder().encode(json),
              let documento = try? JSONDecoder().decode(TextoEnriquecido.self, from: datos) else { return nil }
        self = documento
    }

    /// `richTextPlainText`.
    var textoPlano: String {
        blocks.flatMap { bloque in
            [TrozoTexto.plano(bloque.children)] + (bloque.items ?? []).map { TrozoTexto.plano($0) }
        }.filter { !$0.isEmpty }.joined(separator: " ")
    }
}

/// `RichTextBlock`: `paragraph`, `heading` (nivel 2 o 3), `bulletList` u `orderedList`.
struct BloqueTexto: Codable {
    var type: String
    var level: Int?
    var align: String?
    var font: String?
    var children: [TrozoTexto]?
    var items: [[TrozoTexto]]?
}

/// `RichTextInline`: `text` o `link` (solo https).
struct TrozoTexto: Codable {
    var type: String
    var text: String?
    var href: String?
    var marks: [String]?
    var color: String?
    var children: [TrozoTexto]?

    static func plano(_ trozos: [TrozoTexto]?) -> String {
        (trozos ?? []).map { ($0.text ?? "") + plano($0.children) }.joined()
    }
}

// MARK: - Lectura de `ValorJSON`

extension ValorJSON {
    var fTexto: String? { if case .texto(let t) = self { return t } else { return nil } }
    var fBool: Bool? { if case .booleano(let b) = self { return b } else { return nil } }
    var fNumero: Double? { if case .numero(let n) = self { return n } else { return nil } }
    var fLista: [ValorJSON]? { if case .lista(let l) = self { return l } else { return nil } }
    var fObjeto: [String: ValorJSON]? { if case .objeto(let o) = self { return o } else { return nil } }
    var fEsNulo: Bool { if case .nulo = self { return true } else { return false } }
}
