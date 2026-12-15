import SwiftUI
import MapKit

/// Ficha de una estación: fila estimada y reportes, referencias, accesibilidad (Ley 5-13),
/// conexiones SIT, avisos activos, fijar favorita, compartir llegada por WhatsApp, ruta a pie y validar con el GPS.
struct StationSheet: View {
    let station: Station
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var validating = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    header
                    StationLiveCard(station: station)
                    stationNotices
                    if app.acceptsContactless(station.id) { ContactlessCard() }
                    crowd
                    actions
                    urban
                    accessibility
                    if !station.connections.isEmpty { connections }
                    dataSource
                }
                .padding(Space.m)
            }
            // Fijo al pie de la hoja: siempre completo, también con la hoja a media altura
            .safeAreaInset(edge: .bottom, spacing: 0) { whatsAppButton }
            .toolbar(.hidden, for: .navigationBar)
        }
        // A media altura caben el encabezado, la fila y sus tres reportes encima del pie fijo
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .backgroundInteractionCompat()
    }

    private var line: Line? { app.red.line(station.lineId) }

    private var header: some View {
        let pinned = app.isPinned(station.id)
        let badgeFg = Brand.badgeForeground(forHex: line?.colorHex ?? "#64748B")
        return HStack(alignment: .top, spacing: Space.s) {
            ZStack {
                Circle().fill(app.color(forLine: station.lineId).gradient)
                LineGlyph(lineId: station.lineId, size: 22).foregroundStyle(badgeFg)
            }
            .frame(width: 44, height: 44)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(station.officialName).font(.title3.bold()).fixedSize(horizontal: false, vertical: true)
                Text(line.map { "\(station.sector) · \(app.t($0.nameEs, $0.nameEn))" } ?? station.sector)
                    .font(.subheadline).foregroundStyle(Brand.subtle)
                HStack(spacing: Space.s) {
                    LineBadge(lineId: station.lineId)
                    if app.acceptsContactless(station.id) { ContactlessBadge(compact: true) }
                    VerificationTag(status: station.verificationStatus)
                }
                if station.operationalStatus != .operational {
                    Label(app.t("En pruebas o por fases", "In testing or phased"), systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.semibold)).foregroundStyle(Brand.warn)
                }
            }
            Spacer(minLength: 0)
            Button { Motion.run(Motion.snappy) { app.togglePin(station.id) } } label: {
                Image(systemName: pinned ? "star.fill" : "star")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(pinned ? .yellow : .primary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .adaptiveGlass(.regular.interactive(), in: Circle())
            .accessibilityLabel(pinned ? app.t("Quitar estación fijada", "Unpin station")
                                       : app.t("Fijar estación", "Pin station"))

            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .adaptiveGlass(.regular.interactive(), in: Circle())
            .accessibilityLabel(app.t("Cerrar", "Close"))
        }
    }

    @ViewBuilder private var stationNotices: some View {
        let notices = LiveService.activeNotices(app.service, lines: [station.lineId], stationId: station.id, at: app.now())
        if !notices.isEmpty {
            VStack(alignment: .leading, spacing: Space.s) {
                ForEach(notices) { n in
                    let color: Color = switch n.severity {
                    case .closure: Brand.danger
                    case .warning: Brand.warn
                    case .info: .accentColor
                    }
                    let icon = n.severity == .closure ? "exclamationmark.octagon.fill"
                        : (n.severity == .warning ? "exclamationmark.triangle.fill" : "info.circle.fill")
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                        Image(systemName: icon).foregroundStyle(color)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.t(n.titleEs, n.titleEn)).font(.subheadline.weight(.semibold))
                            Text(app.t(n.bodyEs, n.bodyEn)).font(.caption).foregroundStyle(Brand.subtle)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(Space.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .surface(tint: color)
                }
            }
        }
    }

    // MARK: ¿Cómo está la fila?

    private var crowd: some View {
        TimelineView(.periodic(from: .now, by: 60)) { ctx in
            let now = app.now(ctx.date)
            let report = app.activeReport(station.id, now: now)
            let info = Commuter.crowd(at: station, now: now, report: report)
            let color: Color = switch info.level { case .fluido: Brand.ok; case .moderado: Brand.warn; case .horaPico: Brand.danger }
            VStack(alignment: .leading, spacing: Space.s) {
                HStack(spacing: Space.s) {
                    Gauge(value: Double(CrowdLevel.allCases.firstIndex(of: info.level)! + 1), in: 0...3) {
                        EmptyView()
                    } currentValueLabel: {
                        Image(systemName: "person.3.fill")
                    }
                    .gaugeStyle(.accessoryCircularCapacity)
                    .tint(color)
                    .scaleEffect(0.85)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.t("Fila: \(info.labelEs)", "Queue: \(info.labelEn)")).font(.headline)
                        Text(app.t("Espera aprox. \(info.waitMinutesEst)", "Approx. wait \(info.waitMinutesEst)"))
                            .font(.subheadline).foregroundStyle(Brand.subtle)
                    }
                    Spacer()
                }
                if info.elevatorIssue {
                    Label(app.t("Reportaste un problema con el ascensor", "You reported an elevator problem"), systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline).foregroundStyle(Brand.warn)
                }
                GlassGroup(spacing: 8) {
                    HStack(spacing: 8) {
                        reportButton(app.t("Fila fluida", "Smooth"), "hand.thumbsup") { app.report(station.id, crowd: .fluido) }
                        reportButton(app.t("Fila larga", "Long queue"), "person.3") { app.report(station.id, crowd: .horaPico) }
                        if station.accessibility.hasElevator {
                            reportButton(info.elevatorIssue ? app.t("Ascensor bien", "Elevator OK") : app.t("Ascensor", "Elevator"),
                                         "arrow.up.arrow.down.square") {
                                app.report(station.id, elevatorIssue: !info.elevatorIssue)
                            }
                        }
                    }
                }
                Text(info.isCommunityReported
                     ? app.t("Según tu reporte. Se guarda solo en este teléfono y vale 45 minutos.",
                             "From your report. Stored only on this phone for 45 minutes.")
                     : app.t("Estimación por hora, no es en vivo. Tus reportes se guardan solo en este teléfono y valen 45 minutos.",
                             "Hourly estimate, not live. Your reports stay on this phone for 45 minutes."))
                    .font(.caption).foregroundStyle(Brand.subtle)
            }
            .padding(Space.m)
            .surface()
        }
    }

    /// Botón de reporte: el texto va completo bajo el ícono (en una fila de tres no cabe al lado)
    private func reportButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.body.weight(.semibold))
                Text(title).font(.footnote.weight(.medium)).multilineTextAlignment(.center).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 48)
        }
        .adaptiveGlassButton()
        .buttonBorderShape(.roundedRectangle(radius: Radius.small))
    }

    private var relevantRouteForWhatsApp: TransitRoute? {
        if let trip = app.activeTrip,
           trip.route.orderedStations.contains(where: { $0.id == station.id }) {
            return trip.route
        }
        if let route = app.currentRoute,
           route.orderedStations.contains(where: { $0.id == station.id }) {
            return route
        }
        return nil
    }

    private var whatsAppButton: some View {
        let share = Commuter.whatsAppArrival(station, route: relevantRouteForWhatsApp, lang: app.lang)
        // Una sola fila fija: WhatsApp y, al lado, Compartir y Ruta a pie (usables a media altura)
        return HStack(spacing: Space.s) {
            Button {
                openURL(share.url)
            } label: {
                // Etiqueta corta: cabe entera en pantallas estrechas; VoiceOver lee la frase completa
                Label("WhatsApp", systemImage: "message.fill")
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .frame(maxWidth: .infinity)
            }
            .adaptiveGlassButton(prominent: true)
            .tint(Color(hex: "#128C4A")) // verde oscuro: texto blanco a 4.9:1
            .accessibilityLabel(app.t("Avisar llegada por WhatsApp", "Share arrival on WhatsApp"))

            ShareLink(item: share.text) {
                Image(systemName: "square.and.arrow.up").font(.body.weight(.semibold)).frame(width: 28)
            }
            .adaptiveGlassButton()
            .accessibilityLabel(app.t("Compartir", "Share"))

            Button {
                app.tab = .mapa
                app.walkingRequest = WalkingRequest(station: station, from: nil)
                dismiss()
            } label: {
                Image(systemName: "figure.walk").font(.body.weight(.semibold)).frame(width: 28)
            }
            .adaptiveGlassButton()
            .accessibilityLabel(app.t("Ruta a pie", "Walk route"))
        }
        .controlSize(.large)
        .padding(.horizontal, Space.m)
        .padding(.vertical, Space.s)
        // Fondo de barra: lo que pasa por debajo se ve como desplazamiento, no como algo tapado
        .frame(maxWidth: .infinity)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    // MARK: Acciones

    private var actions: some View {
        // Compartir y Ruta a pie están en el pie fijo (siempre a mano)
        let rowLayout = (app.clearMode || typeSize.isAccessibilitySize)
            ? AnyLayout(VStackLayout(spacing: Space.s))
            : AnyLayout(HStackLayout(spacing: Space.s))
        let placeWord = station.isBus ? app.t("la parada", "stop") : app.t("la estación", "station")
        return VStack(spacing: Space.s) {
            rowLayout {
                Button {
                    app.originId = station.id
                    app.originWalk = nil
                    app.tab = .ruta
                    dismiss()
                } label: { Label(app.t("Salir de aquí", "Start here"), systemImage: "circle.circle").frame(maxWidth: .infinity, minHeight: 44) }
                Button {
                    app.destinationId = station.id
                    app.tab = .ruta
                    dismiss()
                } label: { Label(app.t("Ir aquí", "Go here"), systemImage: "mappin.circle").frame(maxWidth: .infinity, minHeight: 44) }
            }
            .adaptiveGlassButton()

            rowLayout {
                Button {
                    dismiss()
                    app.ask(app.t("Háblame de \(placeWord) \(station.officialName) (\(station.lineId)): accesibilidad, conexiones y qué hay cerca.",
                                  "Tell me about \(station.officialName) \(placeWord) (\(station.lineId)): accessibility, connections and what's nearby."))
                } label: { Label(app.t("Preguntar IA", "Ask AI"), systemImage: "sparkles").frame(maxWidth: .infinity, minHeight: 44) }
                Button { Task { await validate() } } label: {
                    Group {
                        if validating { ProgressView() } else {
                            Label(app.t("Validar GPS", "Validate GPS"), systemImage: "scope")
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .adaptiveGlassButton()

            Button {
                let item = MKMapItem(placemark: MKPlacemark(coordinate: station.clCoordinate))
                item.name = station.officialName
                item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
            } label: {
                Label(app.t("Abrir en Mapas (a pie)", "Open in Maps (walking)"), systemImage: "arrow.triangle.turn.up.right.diamond")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .adaptiveGlassButton()
        }
    }

    private var urban: some View {
        let ctx = Commuter.urbanContext(station)
        return VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader(app.t("Qué hay cerca", "What's nearby"))
            ForEach(ctx.landmarks, id: \.self) { Label($0, systemImage: "building.2") }
            ForEach(ctx.corridors, id: \.self) { Label($0, systemImage: "bus") }
        }
        .font(.subheadline)
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
    }

    private var accessibility: some View {
        let a = station.accessibility
        return VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader(app.t("Accesibilidad (Ley 5-13)", "Accessibility (Law 5-13)"), color: .blue)
            HStack(spacing: Space.m) {
                feature(a.hasElevator, app.t("Ascensor", "Elevator"), "arrow.up.arrow.down.square")
                feature(a.hasRamp, app.t("Rampa", "Ramp"), "figure.roll")
                feature(a.hasTactilePaving, app.t("Guía táctil", "Tactile"), "hand.point.up.braille")
            }
            Label(a.stepFreeVerified ? app.t("Acceso sin escalones verificado", "Step-free access verified")
                                     : app.t("Acceso sin escalones no verificado", "Step-free access not verified"),
                  systemImage: a.stepFreeVerified ? "checkmark.circle.fill" : "xmark.circle")
                .foregroundStyle(a.stepFreeVerified ? Brand.ok : Brand.subtle)
            NoteText(raw: app.t(a.statusNoteEs, a.statusNoteEn))
            VerificationTag(status: a.verificationStatus)
        }
        .font(.subheadline)
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
    }

    private func feature(_ on: Bool, _ title: String, _ symbol: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.title3)
            Text(title).font(.caption2)
        }
        .foregroundStyle(on ? Color.accentColor : Color.secondary.opacity(0.5))
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(on ? app.t("sí", "yes") : app.t("no", "no"))")
    }

    private var connections: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader(app.t("Conexiones", "Connections"))
            ForEach(Array(station.connections.enumerated()), id: \.offset) { _, c in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        if app.red.line(c.targetLineId) != nil { LineBadge(lineId: c.targetLineId, compact: true) }
                        Text(c.corridorName ?? app.t("Transbordo a \(c.targetLineId)", "Transfer to \(c.targetLineId)"))
                            .font(.subheadline.weight(.semibold))
                    }
                    let minsText = String(format: "%g", c.walkingMinutes)
                    let modeText = c.transferType == .busCorridor ? app.t("min en autobús", "min by bus") : app.t("min a pie", "min walk")
                    Text("\(transferLabel(c.transferType)) · \(minsText) \(modeText)")
                        .font(.caption).foregroundStyle(Brand.subtle)
                    NoteText(raw: app.t(c.notesEs, c.notesEn))
                }
            }
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
    }

    private func transferLabel(_ t: TransferType) -> String {
        switch t {
        case .internalFree: app.t("Gratis, sin salir", "Free, inside gates")
        case .integratedTurnstile: app.t("Torniquete SIT", "SIT turnstile")
        case .busCorridor: app.t("Corredor OMSA / SIT", "OMSA / SIT corridor")
        }
    }

    private var dataSource: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(String(format: "%.5f, %.5f", station.coordinates.lat, station.coordinates.lng)).monoCompat()
            Text(app.t("A \(String(format: "%.1f", station.distanceToTrackMeters)) m de la vía · ", "\(String(format: "%.1f", station.distanceToTrackMeters)) m from track · ") + station.coordinateSource)
            if let v = app.validations.first(where: { $0.stationId == station.id }) {
                Label(app.t("Tu validación: \(v.distanceMeters) m de la coordenada publicada", "Your check: \(v.distanceMeters) m from published point"),
                      systemImage: v.isConsistent ? "checkmark.seal" : "exclamationmark.triangle")
                    .foregroundStyle(v.isConsistent ? Brand.ok : Brand.warn)
            }
        }
        .font(.caption)
        .foregroundStyle(Brand.subtle)
    }

    // MARK: Validar con GPS

    private func validate() async {
        validating = true
        defer { validating = false }
        guard let loc = await LocationProvider.shared.current() else {
            app.showToast(app.t("Activa la ubicación para validar", "Turn on location to validate"))
            return
        }
        let d = TransitEngine.haversineMeters(loc.coordinate.latitude, loc.coordinate.longitude,
                                              station.coordinates.lat, station.coordinates.lng)
        app.validations.insert(StationValidation(stationId: station.id, distanceMeters: d, notes: ""), at: 0)
        app.showToast(d <= 150 ? app.t("Coinciden: estás a \(d) m de la coordenada", "Matches: you're \(d) m from the point")
                               : app.t("Estás a \(d) m: valida desde la estación", "You're \(d) m away: validate from the station"))
    }
}
