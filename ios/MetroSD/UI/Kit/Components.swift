import SwiftUI

/// Símbolo de la línea usando SF Symbols estándar de Apple (tren o teleférico)
struct LineGlyph: View {
    let lineId: String
    var size: CGFloat = 18

    var body: some View {
        Image(systemName: lineId.hasPrefix("T") ? "cablecar.fill" : "tram.fill")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Emblema propio de Movilízate RD
struct MetroGlassBadge: View {
    var size: CGFloat = 40

    var body: some View {
        Image("AppLogo")
            .resizable()
            .scaledToFill()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                    .strokeBorder(.white.opacity(0.25), lineWidth: 0.75)
            }
            .shadow(color: .black.opacity(0.14), radius: 4, y: 2)
            .accessibilityLabel("Movilízate RD")
    }
}

/// Distintivo de línea: símbolo + código (L1, L2, T1…) en su color
struct LineBadge: View {
    let lineId: String
    var compact = false
    @EnvironmentObject private var app: AppState

    var body: some View {
        let color = app.color(forLine: lineId)
        HStack(spacing: 4) {
            LineGlyph(lineId: lineId, size: compact ? 11 : 13)
            Text(lineId).font((compact ? Font.caption2 : .caption).weight(.bold)).monoCompat()
        }
        .foregroundStyle(.white)
        .padding(.horizontal, compact ? 6 : 8)
        .padding(.vertical, compact ? 2 : 4)
        .background(color.gradient, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lineId.hasPrefix("T") ? "Teleférico \(lineId)" : "Metro \(lineId)")
    }
}

/// Estado de verificación del dato (VERIFIED / TODO_VERIFICAR / validar)
struct VerificationTag: View {
    let status: VerificationStatus
    @EnvironmentObject private var app: AppState

    var body: some View {
        let (text, icon, color): (String, String, Color) = switch status {
        case .verified: (app.t("Verificado", "Verified"), "checkmark.seal.fill", Brand.ok)
        case .highlighted: (app.t("Validar", "To validate"), "scope", .blue)
        case .toVerify: (app.t("Por verificar", "To verify"), "questionmark.circle.fill", Brand.warn)
        }
        Label(text, systemImage: icon)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .labelStyle(.titleAndIcon)
    }
}

/// Chip seleccionable de vidrio (filtros de línea, modos del asistente)
struct GlassChip: View {
    let title: String
    var systemImage: String? = nil
    var lineId: String? = nil
    let selected: Bool
    var tint: Color = .accentColor
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let lineId { LineGlyph(lineId: lineId, size: 13) }
                else if let systemImage { Image(systemName: systemImage).font(.caption) }
                Text(title).font(.subheadline.weight(selected ? .semibold : .regular))
            }
            .foregroundStyle(selected ? .white : .primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
        .adaptiveGlass(selected ? .regular.tint(tint).interactive() : .regular.interactive(), in: Capsule())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Fila de estación para listas y buscadores
struct StationRow: View {
    let station: Station
    var trailing: String? = nil
    /// Accesible sin escalones verificado (Ley 5-13)
    var stepFree = false
    /// Muestra distintivo de tarjeta bancaria sin contacto
    var contactless = false
    @EnvironmentObject private var app: AppState

    var body: some View {
        HStack(spacing: Space.s) {
            ZStack {
                Circle().fill(app.color(forLine: station.lineId).gradient)
                LineGlyph(lineId: station.lineId, size: 16).foregroundStyle(.white)
            }
            .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(station.officialName).font(.body.weight(.semibold)).foregroundStyle(.primary)
                Text("\(station.lineId) · \(station.sector)").font(.caption).foregroundStyle(Brand.subtle).lineLimit(1)
            }
            Spacer(minLength: 0)
            if let trailing { Text(trailing).font(.caption).foregroundStyle(Brand.subtle).monospacedDigit() }
            if contactless {
                Image(systemName: "creditcard.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(hex: "#0F5C8C"))
                    .accessibilityLabel(app.t("Acepta tarjeta bancaria", "Accepts bank card"))
            }
            if stepFree {
                Image(systemName: "figure.roll")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .accessibilityLabel(app.t("Sin escalones", "Step-free"))
            }
        }
        .contentShape(Rectangle())
    }
}

/// Selector de estación con hoja buscable por nombre, sector o lugar conocido (UASD, Megacentro…)
struct StationPicker: View {
    let title: String
    @Binding var selection: String
    @EnvironmentObject private var app: AppState
    @State private var showing = false

    private var selected: Station? { app.red.station(selection) }

    var body: some View {
        Button { showing = true } label: {
            HStack(spacing: Space.s) {
                Text(title).foregroundStyle(.primary)
                Spacer(minLength: Space.s)
                if let st = selected {
                    LineBadge(lineId: st.lineId, compact: true)
                    Text(st.officialName)
                        .foregroundStyle(Brand.subtle)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showing) {
            SearchableStationPickerSheet(title: title, selection: $selection)
        }
    }
}

private struct SearchableStationPickerSheet: View {
    let title: String
    @Binding var selection: String
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var pinned: [Station] {
        app.pinnedStationIds.compactMap { app.red.station($0) }
    }

    private var filtered: [Station] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let matched = SiriAnswers.stations(matching: trimmed, in: app.red)
        let q = foldForSearch(trimmed)
        let extra = app.red.stations.filter { st in
            !matched.contains(where: { $0.id == st.id }) &&
            (foldForSearch(st.officialName).contains(q) || foldForSearch(st.sector).contains(q) || foldForSearch(st.lineId).contains(q))
        }
        return matched + extra
    }

    var body: some View {
        NavigationStack {
            List {
                if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    if !pinned.isEmpty {
                        Section(app.t("Estaciones fijadas", "Pinned stations")) {
                            ForEach(pinned) { st in row(st) }
                        }
                    }
                    ForEach(app.red.lines) { line in
                        let stations = app.red.stations.filter { $0.lineId == line.id }
                        if !stations.isEmpty {
                            Section(app.t(line.nameEs, line.nameEn)) {
                                ForEach(stations) { st in row(st) }
                            }
                        }
                    }
                } else {
                    ForEach(filtered) { st in row(st) }
                }
            }
            .overlay {
                if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && filtered.isEmpty {
                    SearchEmptyView(text: query)
                }
            }
            .searchable(text: $query, prompt: app.t("Estación, sector o lugar (ej. UASD)", "Station, area or place (e.g. UASD)"))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.t("Cerrar", "Close")) { dismiss() }
                }
            }
        }
    }

    private func row(_ st: Station) -> some View {
        Button {
            selection = st.id
            dismiss()
        } label: {
            HStack(spacing: Space.s) {
                StationRow(station: st, stepFree: st.accessibility.stepFreeVerified,
                           contactless: app.acceptsContactless(st.id))
                if st.id == selection {
                    Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(.tint)
                }
            }
        }
        .foregroundStyle(.primary)
    }
}

/// Párrafos del chat con negritas y enlaces (ChatMarkdown)
struct MarkdownText: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            ForEach(Array(ChatMarkdown.parse(text).enumerated()), id: \.offset) { _, tokens in
                Text(attributed(tokens))
            }
        }
        .textSelection(.enabled)
    }

    private func attributed(_ tokens: [ChatToken]) -> AttributedString {
        var out = AttributedString()
        for t in tokens {
            switch t {
            case .text(let s): out += AttributedString(s)
            case .bold(let s):
                var a = AttributedString(s)
                a.inlinePresentationIntent = .stronglyEmphasized
                out += a
            case .link(let label, let url):
                var a = AttributedString(label)
                a.link = URL(string: url)
                a.underlineStyle = .single
                out += a
            }
        }
        return out
    }
}

// MARK: - Datos pendientes de verificar

/// Los datos de la red marcan lo no confirmado con "TODO_VERIFICAR" dentro del texto. Aquí solo
/// se separa para mostrarlo: el texto limpio por un lado y el detalle pendiente por otro.
/// Los datos (y las pruebas de paridad con la web) no cambian.
enum PendingNote {
    static let token = "TODO_VERIFICAR"

    static func split(_ raw: String) -> (text: String, pending: String?) {
        guard raw.contains(token) else { return (raw, nil) }
        var text = raw
        var pending = ""
        // 1) "… (TODO_VERIFICAR: detalle)" o "(TODO_VERIFICAR detalle)"
        if let m = firstMatch(#"\s*\(TODO_VERIFICAR:?\s*([^)]*)\)"#, in: text) {
            pending = m.group; text = m.removed
        // 2) "(Santo Domingo Oeste / Haina — TODO_VERIFICAR)": solo la marca, sin detalle
        } else if let m = firstMatch(#"\s*[—–-]\s*TODO_VERIFICAR\b"#, in: text) {
            text = m.removed
        // 3) "TODO_VERIFICAR: detalle" hasta el final
        } else if let m = firstMatch(#"TODO_VERIFICAR:?\s*(.*)$"#, in: text) {
            pending = m.group; text = m.removed
        }
        text = text.replacingOccurrences(of: #"\s+([.,;])"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\.{2,}"#, with: ".", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if text == "." { text = "" }
        return (text, pending.trimmingCharacters(in: .whitespaces))
    }

    /// Para textos largos (respuesta del motor local): la marca se lee como "por verificar"
    static func humanized(_ s: String, lang: Lang) -> String {
        s.replacingOccurrences(of: "`\(token)`", with: token)
         .replacingOccurrences(of: token, with: lang.pick("por verificar", "to verify"))
    }

    private static func firstMatch(_ pattern: String, in s: String) -> (group: String, removed: String)? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              let whole = Range(m.range, in: s) else { return nil }
        var group = ""
        if m.numberOfRanges > 1, let g = Range(m.range(at: 1), in: s) { group = String(s[g]) }
        var removed = s
        removed.removeSubrange(whole)
        return (group, removed)
    }
}

/// Texto de datos con su marca "Por verificar" (en vez de mostrar TODO_VERIFICAR crudo)
struct NoteText: View {
    let raw: String
    var font: Font = .caption
    @EnvironmentObject private var app: AppState

    var body: some View {
        let note = PendingNote.split(raw)
        VStack(alignment: .leading, spacing: 2) {
            if !note.text.isEmpty { Text(note.text) }
            if let pending = note.pending {
                Label {
                    Text(pending.isEmpty ? app.t("Por verificar", "To verify")
                                         : app.t("Por verificar: \(pending)", "To verify: \(pending)"))
                } icon: {
                    Image(systemName: "questionmark.circle.fill").foregroundStyle(Brand.warn)
                }
            }
        }
        .font(font)
        .foregroundStyle(Brand.subtle)
    }
}
