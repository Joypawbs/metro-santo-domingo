import SwiftUI

/// Planificador sin conexión: destinos frecuentes, origen y destino, opciones (sin escalones,
/// corredor SIT), tarifa con su regla, comparación, línea de tiempo con transbordos y favoritas.
struct RutaView: View {
    @EnvironmentObject private var app: AppState
    @State private var editingShortcuts = false
    @State private var locating = false
    @State private var showOptions = false
    @State private var showTimeline = false
    @State private var label = ""

    private struct Preset: Identifiable {
        let id: String
        let es: String
        let en: String
        let from: String
        let to: String
        let bus: Bool
    }
    private let presets = [
        Preset(id: "a", es: "Los Alcarrizos → UASD", en: "Los Alcarrizos → UASD", from: "T2_LOS_ALCARRIZOS", to: "L1_AMIN_ABEL", bus: false),
        Preset(id: "b", es: "Villa Mella → La Feria", en: "Villa Mella → La Feria", from: "L1_MAMA_TINGO", to: "L1_CENTRO_DE_LOS_HEROES", bus: false),
        Preset(id: "c", es: "Sabana Perdida → Megacentro", en: "Sabana Perdida → Megacentro", from: "T1_SABANA_PERDIDA", to: "L2_TRINA_DE_MOYA", bus: false),
        Preset(id: "d", es: "Los Alcarrizos → Plaza Bandera", en: "Los Alcarrizos → Flag Square", from: "T2_LOS_ALCARRIZOS", to: "L2_MARIA_MONTEZ", bus: true),
    ]

    var body: some View {
        let route = app.currentRoute
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                // Cerrado, cierre en menos de una hora o clima si el viaje usa el Teleférico
                ServiceBanner(lines: route?.linesUsed ?? [], includeWeather: true)
                // Primer pantallazo: origen → destino → resumen grande → acciones. Atajos y recorrido, debajo.
                selector
                if let route {
                    summary(route)
                    shortcuts
                    // En "Más grande y claro" el recorrido largo se abre a pedido
                    if app.clearMode && !showTimeline {
                        Button { Motion.run { showTimeline = true } } label: {
                            Label(app.t("Ver recorrido · \(route.orderedStations.count) paradas",
                                        "Show itinerary · \(route.orderedStations.count) stops"), systemImage: "list.bullet")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .adaptiveGlassButton()
                    } else {
                        timeline(route)
                    }
                    saveBox
                } else {
                    shortcuts
                    EmptyStateView(app.t("Sin ruta posible", "No route found"), systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                                           description: Text(app.t("Prueba sin la opción «sin escalones» o con otras estaciones.",
                                                                   "Try without the step-free option or with other stations.")))
                }
                savedList
            }
            .padding(Space.m)
        }
        .tabBarClearance()
        .task {
            // Si hay una opción activa, se ve abierta: nada queda escondido sin querer
            if app.requireStepFree || app.includeBusCorridor { showOptions = true }
            if ProcessInfo.processInfo.arguments.contains("-desdeAqui") { await fromHere() }
        }
        .navigationTitle(app.t("Planificar ruta", "Plan a route"))
        .toolbar { SettingsToolbarButton() }
    }

    // MARK: Viaje en la mano

    private func fromHere() async {
        locating = true
        defer { locating = false }
        guard let n = await app.nearestToMe() else { return }
        Motion.run { app.originId = n.station.id }
        app.showToast(app.t("Origen: \(n.station.officialName) · \(n.walkingMinutes) min a pie",
                            "Origin: \(n.station.officialName) · \(n.walkingMinutes) min walk"))
    }

    /// Saldo anotado por debajo de la tarifa: se avisa antes de entrar. Es lo que la persona anotó,
    /// no el saldo real de la tarjeta, y así se dice.
    private func balanceWarning(card: WalletCard, fare: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Brand.warn)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(app.t("Saldo anotado: \(Money.rd(card.balanceDOP)) · el viaje cuesta \(Money.rd(fare))",
                           "Noted balance: \(Money.rd(card.balanceDOP)) · this trip costs \(Money.rd(fare))"))
                    .font(.subheadline.weight(.semibold))
                Text(app.t("Según lo que anotaste en \(card.title). Recarga antes del torniquete si hace falta.",
                           "Based on what you noted for \(card.title). Top up before the turnstile if needed."))
                    .font(.footnote).foregroundStyle(Brand.subtle)
                Button(app.t("Ir a Billetera", "Go to Wallet")) { app.tab = .billetera }
                    .font(.footnote.weight(.semibold))
            }
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: Destinos frecuentes

    private var shortcuts: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack {
                Text(editingShortcuts ? app.t("Toca un atajo para guardar ahí la ruta actual", "Tap a shortcut to save the current route there")
                                      : app.t("Atajos · un toque, sin conexión", "Shortcuts · one tap, offline"))
                    .font(.footnote.weight(.medium)).foregroundStyle(Brand.subtle)
                Spacer()
                Button(editingShortcuts ? app.t("Listo", "Done") : app.t("Editar", "Edit")) {
                    Motion.run(Motion.snappy) { editingShortcuts.toggle() }
                }
                .font(.footnote.weight(.semibold))
            }
            ScrollView(.horizontal) {
                GlassGroup(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(app.shortcuts) { s in
                            GlassChip(title: app.t(s.labelEs, s.labelEn), systemImage: s.symbol,
                                      selected: app.originId == s.originId && app.destinationId == s.destinationId,
                                      tint: editingShortcuts ? .orange : .accentColor) {
                                if editingShortcuts {
                                    if let i = app.shortcuts.firstIndex(where: { $0.id == s.id }) {
                                        app.shortcuts[i].originId = app.originId
                                        app.shortcuts[i].destinationId = app.destinationId
                                    }
                                    app.showToast(app.t("\(s.labelEs) actualizado", "\(s.labelEn) updated"))
                                } else {
                                    Motion.run { app.originId = s.originId; app.destinationId = s.destinationId }
                                }
                            }
                            .accessibilityHint(app.red.station(s.destinationId)?.officialName ?? "")
                        }
                        if !editingShortcuts {
                            ForEach(presets) { p in
                                GlassChip(title: app.t(p.es, p.en), systemImage: "arrow.triangle.turn.up.right.diamond",
                                          selected: app.originId == p.from && app.destinationId == p.to) {
                                    Motion.run {
                                        app.originId = p.from
                                        app.destinationId = p.to
                                        app.includeBusCorridor = p.bus
                                    }
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .padding(.trailing, Space.xl)
                }
            }
            .scrollIndicators(.hidden)
            .chipRowFade()
        }
    }

    // MARK: Origen y destino

    private var selector: some View {
        return VStack(alignment: .leading, spacing: Space.m) {
            VStack(spacing: 0) {
                HStack {
                    VStack(spacing: 0) {
                        StationPicker(title: app.t("Origen", "From"), selection: $app.originId)
                        Divider().padding(.vertical, Space.s)
                        StationPicker(title: app.t("Destino", "To"), selection: $app.destinationId)
                    }
                    Button {
                        Motion.run(Motion.snappy) { (app.originId, app.destinationId) = (app.destinationId, app.originId) }
                    } label: { Image(systemName: "arrow.up.arrow.down").font(.body.weight(.semibold)) }
                    .adaptiveGlassButton()
                    .accessibilityLabel(app.t("Invertir origen y destino", "Swap origin and destination"))
                }
                // Un toque: origen = estación más cercana (junto al origen, donde se busca)
                Button { Task { await fromHere() } } label: {
                    Label(locating ? app.t("Buscando tu estación…", "Finding your station…")
                                   : app.t("Desde aquí · estación más cercana", "From here · nearest station"),
                          systemImage: "location.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .disabled(locating)
                .accessibilityHint(app.t("Usa tu ubicación para poner como origen la estación más cercana",
                                         "Uses your location to set the nearest station as origin"))
                Divider().padding(.vertical, Space.xs)
                // Opciones avanzadas plegadas: siguen a un toque, sin competir con el resumen
                DisclosureGroup(isExpanded: $showOptions) {
                    VStack(spacing: Space.s) { routeToggles }.padding(.top, Space.s)
                } label: {
                    Label(app.t("Opciones: sin escalones (Ley 5-13), corredor SIT", "Options: step-free (Law 5-13), SIT corridor"),
                          systemImage: "slider.horizontal.3")
                        .font(.subheadline).foregroundStyle(.primary)
                }
            }
            .padding(Space.m)
            .surface(Radius.panel)
        }
    }

    @ViewBuilder private var routeToggles: some View {
                Toggle(isOn: $app.requireStepFree) {
                    Label { VStack(alignment: .leading) {
                        Text(app.t("Ruta sin escalones (Ley 5-13)", "Step-free route (Law 5-13)"))
                        Text(app.t("Prioriza ascensores y rampas", "Prioritizes elevators & ramps")).font(.caption).foregroundStyle(Brand.subtle)
                    } } icon: { Image(systemName: "figure.roll") }
                }
                Toggle(isOn: $app.includeBusCorridor) {
                    Label { VStack(alignment: .leading) {
                        Text(app.t("Corredor de autobús SIT / OMSA", "SIT / OMSA bus corridor"))
                        Text(app.t("Combina con autobús (tarifa integrada)", "Combine with bus (integrated fare)")).font(.caption).foregroundStyle(Brand.subtle)
                    } } icon: { Image(systemName: "bus.fill") }
                }
    }

    // MARK: Resultado

    private func summary(_ r: TransitRoute) -> some View {
        let alt = TransitEngine.route(from: app.originId, to: app.destinationId,
                                      options: RouteOptions(requireStepFree: app.requireStepFree, includeBusCorridor: !app.includeBusCorridor),
                                      in: app.red)
        return VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.t("Tarifa", "Fare")).font(.caption).foregroundStyle(Brand.subtle)
                    Text(Money.rd(r.fareDOP)).font(.system(.largeTitle, design: .rounded).bold()).contentTransition(.numericText())
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(app.t("Tiempo", "Time")).font(.caption).foregroundStyle(Brand.subtle)
                    Text("~\(r.totalMinutes) min").font(.title2.bold()).monospacedDigit().contentTransition(.numericText())
                }
            }
            HStack(spacing: 6) {
                ForEach(r.linesUsed, id: \.self) { id in
                    if app.red.line(id) != nil { LineBadge(lineId: id) }
                    if id != r.linesUsed.last { Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary) }
                }
                Spacer()
                Text(app.t("\(r.orderedStations.count) paradas", "\(r.orderedStations.count) stops")).font(.caption).foregroundStyle(Brand.subtle)
            }
            if let card = app.selectedCard, card.balanceDOP < Double(r.fareDOP) {
                balanceWarning(card: card, fare: r.fareDOP)
            }
            // Acciones justo después de las líneas: se ven sin bajar (antes quedaban bajo la barra
            // de pestañas, detrás de la explicación de tarifa). Principal a todo el ancho; las otras debajo
            GlassGroup(spacing: 8) {
                VStack(spacing: 8) {
                    Button { app.showOnMap(r) } label: {
                        Label(app.t("Ver en el mapa", "View on map"), systemImage: "map").frame(maxWidth: .infinity)
                    }
                    .adaptiveGlassButton(prominent: true)
                    .controlSize(.large)
                    HStack(spacing: 8) {
                        if r.requires90MinTimer {
                            Button { app.startWindow() } label: {
                                Label(app.t("Iniciar 90 min", "Start 90 min"), systemImage: "timer").frame(maxWidth: .infinity)
                            }
                            .adaptiveGlassButton()
                        }
                        Button {
                            app.ask(app.t("Explícame la ruta de \(r.origin.officialName) a \(r.destination.officialName): transbordos, tarifa y consejos.",
                                          "Explain the route from \(r.origin.officialName) to \(r.destination.officialName): transfers, fare and tips."))
                        } label: {
                            Label(app.t("Explicar con IA", "Explain with AI"), systemImage: "sparkles").frame(maxWidth: .infinity)
                        }
                        .adaptiveGlassButton()
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .controlSize(.large) // objetivos táctiles de 44 pt o más
                }
            }
            Text(r.fareExplanation(app.lang)).font(.footnote).foregroundStyle(Brand.subtle)
            if !r.corridorNames.isEmpty {
                Label(r.corridorNames.joined(separator: " · "), systemImage: "bus").font(.footnote)
            }
            if r.hasPhasedOrTestingStations {
                Label(app.t("Incluye estaciones en pruebas o por fases (por verificar).", "Includes stations in testing or phased (to verify)."),
                      systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(Brand.warn)
            }
            if app.requireStepFree {
                Label(r.isFullyStepFree ? app.t("Toda la ruta es sin escalones", "Whole route is step-free")
                                        : app.t("Hay estaciones sin acceso a nivel verificado", "Some stations lack verified step-free access"),
                      systemImage: "figure.roll").font(.footnote).foregroundStyle(r.isFullyStepFree ? Brand.ok : Brand.warn)
            }
            if let alt, alt.fareDOP != r.fareDOP || alt.totalMinutes != r.totalMinutes {
                HStack {
                    Image(systemName: "arrow.left.arrow.right")
                    Text(app.includeBusCorridor ? app.t("Sin corredor:", "Without corridor:") : app.t("Con corredor:", "With corridor:"))
                    Text("\(Money.rd(alt.fareDOP)) · ~\(alt.totalMinutes) min").bold()
                }
                .font(.footnote)
                .foregroundStyle(Brand.subtle)
            }
        }
        .padding(Space.m)
        .surface(Radius.panel, tint: .accentColor)
    }

    private func timeline(_ r: TransitRoute) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(app.t("Recorrido", "Itinerary")).padding(.bottom, Space.s)
            ForEach(Array(r.orderedStations.enumerated()), id: \.offset) { i, st in
                let seg = i > 0 ? r.segments[i - 1] : nil
                if let seg, seg.isTransfer {
                    TransferCallout(from: seg.from, to: seg.to, segment: seg)
                }
                HStack(alignment: .top, spacing: Space.s) {
                    VStack(spacing: 0) {
                        Rectangle().fill(i == 0 ? .clear : app.color(forLine: st.lineId)).frame(width: 4, height: 10)
                        Circle()
                            .fill(i == 0 || i == r.orderedStations.count - 1 ? app.color(forLine: st.lineId) : Color(.systemBackground))
                            .overlay { Circle().stroke(app.color(forLine: st.lineId), lineWidth: 3) }
                            .frame(width: 14, height: 14)
                        Rectangle().fill(i == r.orderedStations.count - 1 ? .clear : app.color(forLine: st.lineId)).frame(width: 4)
                            .frame(minHeight: 18)
                    }
                    .frame(width: 16)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(st.officialName).font(i == 0 || i == r.orderedStations.count - 1 ? .body.bold() : .subheadline)
                        if i == 0 { Text(app.t("Abordaje", "Boarding")).font(.caption).foregroundStyle(Brand.subtle) }
                        if i == r.orderedStations.count - 1 { Text(app.t("Llegada", "Arrival")).font(.caption).foregroundStyle(Brand.subtle) }
                    }
                    .padding(.top, 6)
                    Spacer()
                    LineBadge(lineId: st.lineId, compact: true).padding(.top, 6)
                }
            }
        }
        .padding(Space.m)
        .surface()
    }

    private var saveBox: some View {
        HStack(spacing: Space.s) {
            TextField(app.t("Nombre (ej. Casa → UASD)", "Label (Home → UASD)"), text: $label)
                .textFieldStyle(.roundedBorder)
                .submitLabel(.done)
                .onSubmit(save)
            Button(app.t("Guardar", "Save"), systemImage: "bookmark", action: save)
                .adaptiveGlassButton(prominent: true)
        }
    }

    private func save() {
        app.saveCurrentRoute(label: label)
        label = ""
    }

    @ViewBuilder private var savedList: some View {
        if !app.savedRoutes.isEmpty {
            VStack(alignment: .leading, spacing: Space.s) {
                SectionHeader(app.t("Rutas guardadas", "Saved routes"), subtitle: app.t("En este teléfono", "On this phone"))
                ForEach(app.savedRoutes) { s in
                    HStack {
                        Button { Motion.run { app.apply(s) } } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.label).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                Text("\(app.red.station(s.originId)?.officialName ?? "?") → \(app.red.station(s.destinationId)?.officialName ?? "?")")
                                    .font(.caption).foregroundStyle(Brand.subtle)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        Button(role: .destructive) {
                            Motion.run { app.savedRoutes.removeAll { $0.id == s.id } }
                        } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(app.t("Borrar \(s.label)", "Delete \(s.label)"))
                    }
                    .padding(Space.m)
                    .surface(Radius.small)
                }
            }
        }
    }
}

/// Aviso de transbordo en la línea de tiempo (gratis por túnel/pasarela, SIT o corredor)
/// También lo usa el itinerario del mapa (RouteItinerary) para nombrar los cambios igual que aquí
struct TransferCallout: View {
    let from: Station
    let to: Station
    let segment: RouteSegment
    @EnvironmentObject private var app: AppState

    var body: some View {
        let info = Self.info(from: from, to: to, lang: app.lang)
        HStack(spacing: Space.s) {
            Image(systemName: info.free ? "arrow.triangle.swap" : "arrow.left.arrow.right.circle")
                .foregroundStyle(info.free ? Brand.ok : Brand.warn)
            VStack(alignment: .leading, spacing: 2) {
                Text(info.title).font(.subheadline.bold())
                Text(info.subtitle).font(.caption).foregroundStyle(Brand.subtle)
                Text(app.t("\(String(format: "%g", segment.minutes)) min caminando", "\(String(format: "%g", segment.minutes)) min walk"))
                    .font(.caption2).foregroundStyle(Brand.subtle)
            }
        }
        .padding(.vertical, Space.xs)
        .padding(.leading, Space.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .leading) {
            Capsule().fill(info.free ? Brand.ok : Brand.warn).frame(width: 3)
        }
        .padding(.leading, 26)
        .padding(.vertical, 4)
    }

    /// Mismo criterio que getTransferBadgeInfo de la web
    static func info(from a: Station, to b: Station, lang: Lang) -> (title: String, subtitle: String, free: Bool) {
        let pair = "\(a.lineId)->\(b.lineId)"
        if ["L1->L2", "L2->L1"].contains(pair) || a.officialName.contains("Juan Pablo Duarte") {
            return (lang.pick("Transbordo gratuito · Juan Pablo Duarte", "Free transfer · Juan Pablo Duarte"),
                    lang.pick("Cambio interno \(a.lineId) → \(b.lineId) sin salir de torniquetes (RD$0 adicional)",
                              "Internal transfer \(a.lineId) → \(b.lineId) inside gates (RD$0 extra)"), true)
        }
        if ["L2->T1", "T1->L2"].contains(pair) || a.officialName.contains("Eduardo Brito") || a.officialName.contains("Gualey") {
            return (lang.pick("Transbordo gratuito · Eduardo Brito / Gualey", "Free transfer · Eduardo Brito / Gualey"),
                    lang.pick("Conexión integrada \(a.lineId) ↔ \(b.lineId) incluida en tu pasaje",
                              "Integrated transfer \(a.lineId) ↔ \(b.lineId) included in fare"), true)
        }
        if ["T2->L2C", "L2C->T2", "L2C->L2", "L2->L2C"].contains(pair) || a.officialName.contains("Alcarrizos") || a.officialName.contains("Pablo Adón") {
            return (lang.pick("Transbordo SIT · Los Alcarrizos", "SIT transfer · Los Alcarrizos"),
                    lang.pick("Enlace \(a.lineId) → \(b.lineId) cubierto dentro de la ventana integrada de 90 min",
                              "Link \(a.lineId) → \(b.lineId) covered within the 90-min integrated window"), true)
        }
        return (lang.pick("Transbordo en \(a.officialName)", "Transfer at \(a.officialName)"),
                lang.pick("Cambia de \(a.lineId) a \(b.lineId)", "Switch from \(a.lineId) to \(b.lineId)"), false)
    }
}
