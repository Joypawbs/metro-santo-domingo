import SwiftUI
import MapKit

/// Ficha de una estación: fila estimada y reportes, referencias, accesibilidad (Ley 5-13),
/// conexiones SIT, compartir llegada por WhatsApp, ruta a pie y validar con el GPS.
struct StationSheet: View {
    let station: Station
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var validating = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    header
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
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(app.t("Cerrar", "Close"), systemImage: "xmark") { dismiss() }
                }
            }
        }
        // Un poco más alta que .medium: caben el encabezado, la fila y sus botones encima del pie fijo
        .presentationDetents([.fraction(0.6), .large])
        .backgroundInteractionCompat()
    }

    private var line: Line? { app.red.line(station.lineId) }

    private var header: some View {
        HStack(alignment: .top, spacing: Space.m) {
            ZStack {
                Circle().fill(app.color(forLine: station.lineId).gradient)
                LineGlyph(lineId: station.lineId, size: 26).foregroundStyle(.white)
            }
            .frame(width: 54, height: 54)
            VStack(alignment: .leading, spacing: 4) {
                Text(station.officialName).font(.title2.bold())
                Text(station.sector).font(.subheadline).foregroundStyle(.secondary)
                HStack(spacing: Space.s) {
                    LineBadge(lineId: station.lineId)
                    VerificationTag(status: station.verificationStatus)
                }
                if station.operationalStatus != .operational {
                    Label(app.t("En pruebas o por fases", "In testing or phased"), systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.semibold)).foregroundStyle(Brand.warn)
                }
                if let line { Text(app.t(line.nameEs, line.nameEn)).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }

    // MARK: ¿Cómo está la fila?

    private var crowd: some View {
        TimelineView(.periodic(from: .now, by: 60)) { ctx in
            let report = app.activeReport(station.id, now: ctx.date)
            let info = Commuter.crowd(at: station, now: ctx.date, report: report)
            let color: Color = switch info.level { case .fluido: Brand.ok; case .moderado: Brand.warn; case .horaPico: Brand.danger }
            VStack(alignment: .leading, spacing: Space.s) {
                SectionHeader(app.t("¿Cómo está la fila?", "Queue status"),
                              subtitle: info.isCommunityReported ? app.t("Según tu reporte", "From your report")
                                                                 : app.t("Estimación por hora (no es en vivo)", "Hourly estimate (not live)"),
                              color: color)
                HStack {
                    Gauge(value: Double(CrowdLevel.allCases.firstIndex(of: info.level)! + 1), in: 0...3) {
                        EmptyView()
                    } currentValueLabel: {
                        Image(systemName: "person.3.fill")
                    }
                    .gaugeStyle(.accessoryCircularCapacity)
                    .tint(color)
                    VStack(alignment: .leading) {
                        Text(app.t(info.labelEs, info.labelEn)).font(.headline)
                        Text(app.t("Espera aprox. \(info.waitMinutesEst)", "Approx. wait \(info.waitMinutesEst)"))
                            .font(.subheadline).foregroundStyle(.secondary)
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
                        reportButton(info.elevatorIssue ? app.t("Ascensor bien", "Elevator OK") : app.t("Ascensor", "Elevator"),
                                     "arrow.up.arrow.down.square") {
                            app.report(station.id, elevatorIssue: !info.elevatorIssue)
                        }
                    }
                }
                Text(app.t("Tus reportes se guardan solo en este teléfono y valen 45 minutos.",
                           "Your reports stay on this phone and last 45 minutes."))
                    .font(.caption).foregroundStyle(.secondary)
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
            .frame(maxWidth: .infinity, minHeight: 52)
        }
        .adaptiveGlassButton()
        .buttonBorderShape(.roundedRectangle(radius: Radius.small))
    }

    private var whatsAppButton: some View {
        let share = Commuter.whatsAppArrival(station, route: app.currentRoute, lang: app.lang)
        return Button {
            openURL(share.url)
        } label: {
            Label(app.t("Avisar llegada por WhatsApp", "Share arrival on WhatsApp"), systemImage: "message.fill")
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity)
        }
        .adaptiveGlassButton(prominent: true)
        .tint(Color(hex: "#128C4A")) // verde oscuro: texto blanco a 4.9:1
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
        let share = Commuter.whatsAppArrival(station, route: app.currentRoute, lang: app.lang)
        return VStack(spacing: Space.s) {
            HStack(spacing: Space.s) {
                ShareLink(item: share.text) {
                    Label(app.t("Compartir", "Share"), systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                }
                Button {
                    app.walkingTarget = nil
                    app.walkingTarget = station
                    dismiss()
                } label: {
                    Label(app.t("Ruta a pie", "Walk route"), systemImage: "figure.walk").frame(maxWidth: .infinity)
                }
            }
            .adaptiveGlassButton()

            HStack(spacing: Space.s) {
                Button {
                    app.originId = station.id
                    app.tab = .ruta
                    dismiss()
                } label: { Label(app.t("Salir de aquí", "Start here"), systemImage: "circle.circle").frame(maxWidth: .infinity) }
                Button {
                    app.destinationId = station.id
                    app.tab = .ruta
                    dismiss()
                } label: { Label(app.t("Ir aquí", "Go here"), systemImage: "mappin.circle").frame(maxWidth: .infinity) }
            }
            .adaptiveGlassButton()

            HStack(spacing: Space.s) {
                Button {
                    dismiss()
                    app.ask(app.t("Háblame de la estación \(station.officialName) (\(station.lineId)): accesibilidad, conexiones y qué hay cerca.",
                                  "Tell me about \(station.officialName) station (\(station.lineId)): accessibility, connections and what's nearby."))
                } label: { Label(app.t("Preguntar IA", "Ask AI"), systemImage: "sparkles").frame(maxWidth: .infinity) }
                Button { Task { await validate() } } label: {
                    Group {
                        if validating { ProgressView() } else {
                            Label(app.t("Validar GPS", "Validate GPS"), systemImage: "scope")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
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
                .foregroundStyle(a.stepFreeVerified ? Brand.ok : .secondary)
            Text(app.t(a.statusNoteEs, a.statusNoteEn)).font(.caption).foregroundStyle(.secondary)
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
                    Text("\(transferLabel(c.transferType)) · \(Int(c.walkingMinutes)) min \(app.t("a pie", "walk"))")
                        .font(.caption).foregroundStyle(.secondary)
                    Text(app.t(c.notesEs, c.notesEn)).font(.caption).foregroundStyle(.secondary)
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
        .foregroundStyle(.secondary)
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
