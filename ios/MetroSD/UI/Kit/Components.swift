import SwiftUI

/// Símbolo de la línea usando SF Symbols estándar de Apple (tren, teleférico o autobús)
struct LineGlyph: View {
    let lineId: String
    var size: CGFloat = 18

    private var symbolName: String {
        if lineId.hasPrefix("SIT_") || lineId.hasPrefix("OMSA_") { return "bus.fill" }
        if lineId.hasPrefix("T") { return "cablecar.fill" }
        return "tram.fill"
    }

    var body: some View {
        Image(systemName: symbolName)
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

/// Distintivo de línea: símbolo + código corto (L1, WC, O27, EBus…) en su color con contraste WCAG AA
struct LineBadge: View {
    let lineId: String
    var compact = false
    @EnvironmentObject private var app: AppState

    var body: some View {
        let line = app.red.line(lineId)
        let hex = line?.colorHex ?? "#64748B"
        let color = Color(hex: hex)
        let fg = Brand.badgeForeground(forHex: hex)
        let code = line?.shortCode ?? lineId
        let accessibleName = line.map { app.t($0.nameEs, $0.nameEn) } ?? lineId
        HStack(spacing: 4) {
            LineGlyph(lineId: lineId, size: compact ? 11 : 13)
            Text(code).font((compact ? Font.caption2 : .caption).weight(.bold)).monoCompat()
        }
        .foregroundStyle(fg)
        .padding(.horizontal, compact ? 6 : 8)
        .padding(.vertical, compact ? 2 : 4)
        .background(color, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibleName)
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
    @EnvironmentObject private var app: AppState
    @Environment(\.colorScheme) private var scheme

    private var ink: Color {
        guard selected else { return .primary }
        if let lineId, let line = app.red.line(lineId) {
            return Brand.badgeForeground(forHex: line.colorHex)
        }
        if tint == .accentColor && scheme == .dark { return .black }
        return .white
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let lineId { LineGlyph(lineId: lineId, size: 13) }
                else if let systemImage { Image(systemName: systemImage).font(.caption) }
                Text(title).font(.subheadline.weight(selected ? .semibold : .regular))
            }
            .foregroundStyle(ink)
            .padding(.horizontal, 15)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .adaptiveGlass(selected ? .regular.tint(tint).interactive() : .regular.interactive(), in: Capsule())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Fila de estación o parada para listas y buscadores
struct StationRow: View {
    let station: Station
    var trailing: String? = nil
    /// Accesible sin escalones verificado (Ley 5-13)
    var stepFree = false
    /// Muestra distintivo de tarjeta bancaria sin contacto
    var contactless = false
    @EnvironmentObject private var app: AppState
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let hex = app.red.line(station.lineId)?.colorHex ?? "#64748B"
        let fg = Brand.badgeForeground(forHex: hex)
        let code = app.red.line(station.lineId)?.shortCode ?? station.lineId
        let lineTitle = app.red.line(station.lineId).map { app.t($0.nameEs, $0.nameEn) } ?? station.lineId
        HStack(alignment: .center, spacing: Space.control) {
            ZStack {
                Circle().fill(Color(hex: hex).gradient)
                LineGlyph(lineId: station.lineId, size: 16).foregroundStyle(fg)
            }
            .frame(width: 40, height: 40)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(station.officialName).font(.body.weight(.semibold)).foregroundStyle(.primary)
                Text("\(code) · \(station.sector)").font(.caption).foregroundStyle(Brand.subtle)
                if let trailing {
                    Text(trailing).font(.caption.weight(.semibold)).foregroundStyle(.tint).monospacedDigit()
                }
                if typeSize.isAccessibilitySize && (stepFree || contactless) { amenities }
            }
            Spacer(minLength: 0)
            if !typeSize.isAccessibilitySize && (stepFree || contactless) { amenities }
        }
        .frame(minHeight: 56)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary(lineTitle: lineTitle))
    }

    private var amenities: some View {
        HStack(spacing: Space.xs) {
            if contactless {
                Image(systemName: "creditcard.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
            }
            if stepFree {
                Image(systemName: "figure.roll")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .accessibilityHidden(true)
            }
        }
    }

    private func accessibilitySummary(lineTitle: String) -> String {
        var parts = [station.officialName, lineTitle, station.sector]
        if let trailing { parts.append(trailing) }
        if contactless { parts.append(app.t("Acepta tarjeta bancaria", "Accepts bank card")) }
        if stepFree { parts.append(app.t("Sin escalones", "Step-free")) }
        return parts.joined(separator: ", ")
    }
}

/// Selector de estación con hoja buscable por nombre, sector, modo o lugar conocido (UASD, Zona Colonial…)
struct StationPicker: View {
    let title: String
    @Binding var selection: String
    @EnvironmentObject private var app: AppState
    @State private var showing = false

    private var selected: Station? { app.red.station(selection) }

    var body: some View {
        Button { showing = true } label: {
            HStack(spacing: Space.s) {
                VStack(alignment: .leading, spacing: 3) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Space.xs) {
                            Text(title).font(.caption).foregroundStyle(Brand.subtle)
                            if let st = selected { LineBadge(lineId: st.lineId, compact: true) }
                        }
                        Text(title).font(.caption).foregroundStyle(Brand.subtle)
                    }
                    Text(selected?.officialName ?? app.t("Elegir parada", "Choose a stop"))
                        .font(.body.weight(.semibold))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .frame(minHeight: 44)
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
    @State private var modeFilter: LineMode? = nil

    private var pinned: [Station] {
        app.pinnedStationIds.compactMap { app.red.station($0) }.filter { matchesMode($0) }
    }

    private func matchesMode(_ st: Station) -> Bool {
        guard let modeFilter else { return true }
        return app.red.line(st.lineId)?.mode == modeFilter
    }

    private var filtered: [Station] {
        StationSearch.results(for: query, in: app.red).filter { matchesMode($0) }
    }

    var body: some View {
        let matches = filtered
        NavigationStack {
            List {
                Section {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            GlassChip(title: app.t("Todas", "All"), selected: modeFilter == nil) {
                                Motion.run { modeFilter = nil }
                            }
                            ForEach(LineMode.allCases, id: \.self) { m in
                                GlassChip(title: m.shortLabel(app.lang), systemImage: m.symbol,
                                          selected: modeFilter == m, tint: modeColor(m)) {
                                    Motion.run { modeFilter = modeFilter == m ? nil : m }
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .scrollIndicators(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: Space.m, bottom: 0, trailing: Space.m))
                }
                if matches.isEmpty {
                    SearchEmptyView(text: query, hasFilters: modeFilter != nil) {
                        if modeFilter != nil { modeFilter = nil } else { query = "" }
                    }
                    .listRowBackground(Color.clear)
                } else if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    if !pinned.isEmpty {
                        Section(app.t("Estaciones fijadas", "Pinned stations")) {
                            ForEach(pinned) { st in row(st) }
                        }
                    }
                    ForEach(app.red.lines.filter { modeFilter == nil || $0.mode == modeFilter }) { line in
                        let stations = matches.filter { $0.lineId == line.id }
                        if !stations.isEmpty {
                            Section(app.t(line.nameEs, line.nameEn)) {
                                ForEach(stations) { st in row(st) }
                            }
                        }
                    }
                } else {
                    ForEach(matches) { st in row(st) }
                }
            }
            .searchable(text: $query, prompt: app.t("Estación, parada o lugar (ej. UASD, BlueMall)", "Station, stop or place (e.g. UASD, BlueMall)"))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.t("Cerrar", "Close")) { dismiss() }
                }
            }
        }
    }

    private func modeColor(_ mode: LineMode) -> Color {
        switch mode {
        case .metro: Brand.metro
        case .teleferico: Brand.telefericoBlue
        case .corredorSit: Brand.sit
        case .omsa: Brand.omsa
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

/// Separa pasos numerados (bolitas + negritas), viñetas y párrafos sin alterar ChatMarkdown (GoldenTests)
enum ChatStepParser {
    enum Block: Equatable {
        case numberedStep(number: Int, tokens: [ChatToken])
        case bullet(tokens: [ChatToken])
        case paragraph(tokens: [ChatToken])
    }

    static func parse(_ raw: String) -> [Block] {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
        var blocks: [Block] = []
        for rawLine in normalized.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            if let step = extractNumberedStep(line) {
                let tokens = ChatMarkdown.parse(step.body).first ?? [.text(step.body)]
                blocks.append(.numberedStep(number: step.number, tokens: tokens))
            } else if let bulletBody = extractBullet(line) {
                let tokens = ChatMarkdown.parse(bulletBody).first ?? [.text(bulletBody)]
                blocks.append(.bullet(tokens: tokens))
            } else {
                let tokens = ChatMarkdown.parse(line).first ?? [.text(line)]
                blocks.append(.paragraph(tokens: tokens))
            }
        }
        return blocks
    }

    private static func extractNumberedStep(_ line: String) -> (number: Int, body: String)? {
        guard let re = try? NSRegularExpression(pattern: #"^(\d{1,2})\.\s+(.+)$"#),
              let m = re.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let r1 = Range(m.range(at: 1), in: line),
              let r2 = Range(m.range(at: 2), in: line),
              let num = Int(line[r1]) else { return nil }
        return (num, String(line[r2]))
    }

    private static func extractBullet(_ line: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: #"^(?:•|-|\*)\s+(.+)$"#),
              let m = re.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let r = Range(m.range(at: 1), in: line) else { return nil }
        return String(line[r])
    }
}

/// Párrafos del chat con pasos en bolitas numeradas y estilo negrita legible, viñetas y enlaces
struct MarkdownText: View {
    let text: String
    @ScaledMetric(relativeTo: .body) private var stepBadgeSize: CGFloat = 26

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            ForEach(Array(ChatStepParser.parse(text).enumerated()), id: \.offset) { _, block in
                switch block {
                case let .numberedStep(number, tokens):
                    HStack(alignment: .top, spacing: Space.s) {
                        Text("\(number)")
                            .font(.caption.weight(.heavy).monospacedDigit())
                            .foregroundStyle(.white)
                            .frame(width: stepBadgeSize, height: stepBadgeSize)
                            .background(
                                LinearGradient(colors: [Brand.metro, Brand.teal],
                                               startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: Circle()
                            )
                            .overlay { Circle().strokeBorder(.white.opacity(0.28), lineWidth: 1) }
                            .shadow(color: Brand.metro.opacity(0.24), radius: 3, y: 1)
                            .accessibilityHidden(true)
                        Text(attributed(tokens, boldStep: true))
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 3)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(number). \(plainText(tokens))")
                case let .bullet(tokens):
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                        Circle()
                            .fill(Brand.teal.gradient)
                            .frame(width: 7, height: 7)
                            .accessibilityHidden(true)
                        Text(attributed(tokens, boldStep: false))
                            .font(.subheadline)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, 4)
                case let .paragraph(tokens):
                    Text(attributed(tokens, boldStep: false))
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .textSelection(.enabled)
    }

    private func attributed(_ tokens: [ChatToken], boldStep: Bool) -> AttributedString {
        var out = AttributedString()
        for t in tokens {
            switch t {
            case .text(let s):
                out += styledPlain(s, boldStep: boldStep)
            case .bold(let s):
                var a = AttributedString(s)
                a.font = boldStep ? .body.weight(.heavy) : .body.weight(.bold)
                out += a
            case .link(let label, let url):
                var a = AttributedString(label)
                a.link = URL(string: url)
                a.underlineStyle = .single
                if boldStep { a.font = .body.weight(.semibold) }
                out += a
            }
        }
        return out
    }

    private func styledPlain(_ s: String, boldStep: Bool) -> AttributedString {
        guard s.contains("*"),
              let re = try? NSRegularExpression(pattern: #"\*([^*\n]+)\*"#) else {
            var a = AttributedString(s)
            if boldStep { a.font = .body.weight(.semibold) }
            return a
        }
        var out = AttributedString()
        var cursor = s.startIndex
        let matches = re.matches(in: s, range: NSRange(s.startIndex..., in: s))
        for m in matches {
            guard let full = Range(m.range, in: s), let inner = Range(m.range(at: 1), in: s) else { continue }
            if cursor < full.lowerBound {
                var head = AttributedString(String(s[cursor..<full.lowerBound]))
                if boldStep { head.font = .body.weight(.semibold) }
                out += head
            }
            var em = AttributedString(String(s[inner]))
            em.inlinePresentationIntent = .emphasized
            if boldStep { em.font = .body.weight(.semibold) }
            out += em
            cursor = full.upperBound
        }
        if cursor < s.endIndex {
            var tail = AttributedString(String(s[cursor...]))
            if boldStep { tail.font = .body.weight(.semibold) }
            out += tail
        }
        return out
    }

    private func plainText(_ tokens: [ChatToken]) -> String {
        tokens.map {
            switch $0 {
            case .text(let s), .bold(let s): s
            case .link(let l, _): l
            }
        }.joined()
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
