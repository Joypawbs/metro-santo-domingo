import SwiftUI

/// Planificador sin conexión: destinos frecuentes, origen y destino, opciones (sin escalones,
/// corredor SIT), tarifa con su regla, puerta a puerta, contactless, viaje en curso y favoritas.
struct RutaView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize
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
        Preset(id: "d", es: "Los Alcarrizos → Plaza Bandera", en: "Los Alcarrizos → Flag Square", from: "T2_LOS_ALCARRIZOS", to: "OMSA_LUP_PLAZA_BANDERA", bus: true),
        Preset(id: "e", es: "BlueMall → Zona Colonial", en: "BlueMall → Colonial Zone", from: "SIT_WC_BLUEMALL", to: "OMSA_EBUS_COLON", bus: true),
        Preset(id: "f", es: "La Feria → Ciudad Juan Bosch", en: "La Feria → Ciudad Juan Bosch", from: "L1_CENTRO_DE_LOS_HEROES", to: "OMSA_CJB_PARQUE", bus: true),
        Preset(id: "b", es: "Villa Mella → La Feria", en: "Villa Mella → La Feria", from: "L1_MAMA_TINGO", to: "L1_CENTRO_DE_LOS_HEROES", bus: false),
        Preset(id: "c", es: "Sabana Perdida → Megacentro", en: "Sabana Perdida → Megacentro", from: "T1_SABANA_PERDIDA", to: "L2_TRINA_DE_MOYA", bus: false),
    ]

    var body: some View {
        let route = app.currentRoute
        ScrollView {
            VStack(alignment: .leading, spacing: Space.group) {
                // Cerrado, cierre en menos de una hora o clima si el viaje usa el Teleférico
                ServiceBanner(lines: route?.linesUsed ?? [], includeWeather: true)
                if let trip = app.activeTrip {
                    activeTripCard(trip)
                }
                // Primer pantallazo: origen → destino → resumen grande → acciones. Atajos y recorrido, debajo.
                selector
                if app.originId == app.destinationId {
                    Label(app.t("El origen y el destino coinciden. Elige otra parada para calcular el viaje.",
                                "The start and end stops are the same. Choose a different stop to plan your trip."),
                          systemImage: "mappin.and.ellipse")
                        .font(.subheadline.weight(.medium))
                        .padding(Space.m)
                        .surface(Radius.card, tint: .accentColor)
                    shortcuts
                } else if let route {
                    summary(route)
                    shortcuts
                    // En "Más grande y claro" el recorrido largo se abre a pedido
                    if app.clearMode && !showTimeline {
                        let stopsLabel = route.orderedStations.count == 1
                            ? app.t("1 parada", "1 stop")
                            : app.t("\(route.orderedStations.count) paradas", "\(route.orderedStations.count) stops")
                        Button { Motion.run { showTimeline = true } } label: {
                            Label(app.t("Ver recorrido · \(stopsLabel)", "Show itinerary · \(stopsLabel)"), systemImage: "list.bullet")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .adaptiveGlassButton()
                    } else {
                        timeline(route)
                    }
                    saveBox
                } else {
                    EmptyStateView(app.t("Sin ruta disponible", "No route available"),
                                   systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                                   description: Text(app.requireStepFree
                                        ? app.t("No encontramos un trayecto con acceso sin escalones verificado. Prueba con otra parada.",
                                                "We couldn't find a verified step-free route. Try another stop.")
                                        : app.t("Prueba con otra parada o revisa las opciones de ruta.",
                                                "Try another stop or review your route options.")))
                    shortcuts
                }
                savedList
            }
            .padding(.horizontal, Space.gutter)
            .padding(.vertical, Space.m)
        }
        .background(Color(.systemGroupedBackground))
        .tabBarClearance()
        .task {
            // Si hay una opción activa, se ve abierta: nada queda escondido sin querer
            if app.requireStepFree || app.includeBusCorridor { showOptions = true }
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-desdeAqui") { await fromHere() }
            #endif
        }
        .navigationTitle(app.t("Planificar ruta", "Plan a route"))
        .toolbar { SettingsToolbarButton() }
    }

    // MARK: Viaje en curso

    private func activeTripCard(_ trip: ActiveTrip) -> some View {
        let st = trip.currentStation
        let shareText: String = {
            let vehicle: String
            if st.isOmsa { vehicle = app.t("el autobús OMSA", "the OMSA bus") }
            else if st.isSit { vehicle = app.t("el Corredor SIT", "the SIT Bus Corridor") }
            else if st.isTeleferico { vehicle = app.t("el Teleférico", "the Cable Car") }
            else { vehicle = app.t("el Metro", "the Metro") }
            let place = st.isBus ? app.t("la parada", "stop") : app.t("la estación", "station")
            if trip.remainingStops == 0 {
                return app.t("Llegué a \(place) \(st.officialName).", "I arrived at \(st.officialName) \(st.isBus ? "stop" : "station").")
            }
            return app.t(
                "Voy en \(vehicle) por \(place) \(st.officialName) rumbo a \(trip.route.destination.officialName), llego en aprox. \(max(1, trip.remainingMinutes)) min.",
                "I'm on \(vehicle) passing \(st.officialName) Heading to \(trip.route.destination.officialName), arriving in approx. \(max(1, trip.remainingMinutes)) min."
            )
        }()
        var waComponents = URLComponents(string: "https://wa.me/")!
        waComponents.queryItems = [URLQueryItem(name: "text", value: shareText)]

        return VStack(alignment: .leading, spacing: Space.s) {
            HStack {
                Label(app.t("Viaje en curso", "Active trip"), systemImage: "location.north.line.fill")
                    .font(.subheadline.bold())
                    .foregroundStyle(.tint)
                Spacer()
                Button(app.t("Terminar", "End")) { Motion.run { app.endTrip() } }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Brand.danger)
            }
            Text("\(trip.route.origin.officialName) → \(trip.route.destination.officialName)")
                .font(.caption).foregroundStyle(Brand.subtle)
            ProgressView(value: Double(trip.currentIndex), total: Double(max(1, trip.route.segments.count)))
                .tint(app.color(forLine: st.lineId))
                .accessibilityLabel(app.t("Progreso del viaje", "Trip progress"))

            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(st.isBus ? app.t("Parada actual", "Current stop") : app.t("Estación actual", "Current station"))
                        .font(.caption2).foregroundStyle(Brand.subtle)
                    Text(st.officialName).font(.headline)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(app.t("Falta", "Left")).font(.caption2).foregroundStyle(Brand.subtle)
                    Text(trip.remainingStops == 0
                         ? app.t("Destino", "Arrived")
                         : app.t("\(trip.remainingStops) par. · ~\(trip.remainingMinutes) min",
                                 "\(trip.remainingStops) st. · ~\(trip.remainingMinutes) min"))
                        .font(.subheadline.bold()).monospacedDigit()
                }
            }

            if trip.remainingStops == 0 {
                Label(app.t("¡Llegaste a tu destino!", "You arrived at your destination!"), systemImage: "checkmark.circle.fill")
                    .font(.footnote.weight(.semibold)).foregroundStyle(Brand.ok)
            } else if let xferStops = trip.stopsUntilNextTransfer, xferStops <= 2,
                      let xferIdx = trip.nextTransferStopIndex {
                let name = trip.route.orderedStations[xferIdx].officialName
                Label(xferStops == 0
                      ? app.t("Haz el transbordo ahora en \(name).", "Transfer now at \(name).")
                      : xferStops == 1
                        ? app.t("Transbordo en la próxima parada, \(name).", "Transfer at the next stop, \(name).")
                        : app.t("Transbordo en dos paradas, en \(name).", "Transfer in two stops at \(name)."),
                      systemImage: "arrow.triangle.swap")
                    .font(.footnote.weight(.semibold)).foregroundStyle(.tint)
            } else if trip.remainingStops <= 2 {
                Label(trip.remainingStops == 1
                      ? app.t("¡Prepárate! Bájate en la próxima parada: \(trip.route.destination.officialName).",
                              "Get ready! Get off at the next stop: \(trip.route.destination.officialName).")
                      : app.t("Faltan \(trip.remainingStops) paradas para llegar a \(trip.route.destination.officialName).",
                              "\(trip.remainingStops) stops left until \(trip.route.destination.officialName)."),
                      systemImage: "bell.badge.fill")
                    .font(.footnote.weight(.semibold)).foregroundStyle(Brand.warn)
            } else if let next = trip.nextStation {
                Text(app.t("Siguiente parada: \(next.officialName)", "Next stop: \(next.officialName)"))
                    .font(.footnote).foregroundStyle(Brand.subtle)
            }

            HStack(spacing: Space.s) {
                Button { Motion.run { app.advanceTrip() } } label: {
                    Label(trip.remainingStops == 0 ? app.t("Finalizar", "Finish") : app.t("Siguiente parada", "Next stop"),
                          systemImage: trip.remainingStops == 0 ? "checkmark" : "forward.fill")
                        .frame(maxWidth: .infinity)
                }
                .adaptiveGlassButton(prominent: true)

                Button { Task { await app.syncActiveTripWithLocation() } } label: {
                    Image(systemName: "scope")
                }
                .adaptiveGlassButton()
                .accessibilityLabel(app.t("Ubicarme en la ruta con GPS", "Locate on route with GPS"))

                if let url = waComponents.url {
                    Button { openURL(url) } label: {
                        Image(systemName: "message.fill")
                    }
                    .adaptiveGlassButton()
                    .tint(Color(hex: "#128C4A"))
                    .accessibilityLabel(app.t("Avisar por WhatsApp", "Share on WhatsApp"))
                }
            }
            .controlSize(.regular)
        }
        .padding(Space.m)
        .surface(Radius.panel, tint: .accentColor)
    }

    // MARK: Viaje en la mano

    private func fromHere() async {
        guard !locating else { return }
        locating = true
        defer { locating = false }
        let original = app.originId
        guard let res = await app.nearestToMeWithLocation(), app.originId == original,
              app.tab == .ruta, !Task.isCancelled else { return }
        let n = res.nearest
        Motion.run {
            app.originId = n.station.id
            app.originWalk = OriginWalk(stationId: n.station.id, distanceMeters: n.distanceMeters, walkingMinutes: n.walkingMinutes)
        }
        app.showToast(app.t("Origen: \(n.station.officialName) · \(n.walkingMinutes) min a pie",
                            "Origin: \(n.station.officialName) · \(n.walkingMinutes) min walk"))
    }

    /// Saldo anotado por debajo de la tarifa: se avisa antes de entrar. Es lo que la persona anotó,
    /// no el saldo real de la tarjeta, y así se dice.
    private func balanceWarning(card: WalletCard, fare: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Brand.warn)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(app.t("Saldo anotado: \(Money.rd(card.balanceDOP)) · el viaje cuesta \(fare)",
                           "Noted balance: \(Money.rd(card.balanceDOP)) · this trip costs \(fare)"))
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
                                      selected: s.matches(origin: app.originId, destination: app.destinationId, options: app.routeOptions),
                                      tint: editingShortcuts ? .orange : .accentColor) {
                                if editingShortcuts {
                                    app.updateShortcut(s)
                                } else {
                                    Motion.run { app.apply(s) }
                                }
                            }
                            .accessibilityHint(app.red.station(s.destinationId)?.officialName ?? "")
                        }
                        if !editingShortcuts {
                            ForEach(presets) { p in
                                GlassChip(title: app.t(p.es, p.en), systemImage: "arrow.triangle.turn.up.right.diamond",
                                          selected: app.originId == p.from && app.destinationId == p.to && app.includeBusCorridor == p.bus) {
                                    Motion.run {
                                        app.originId = p.from
                                        app.destinationId = p.to
                                        app.includeBusCorridor = p.bus
                                        app.originWalk = nil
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

    private var optionsLabel: String {
        var active: [String] = []
        if app.requireStepFree { active.append(app.t("Sin escalones", "Step-free")) }
        if app.includeBusCorridor { active.append(app.t("Autobús SIT / OMSA", "SIT / OMSA bus")) }
        return active.isEmpty ? app.t("Opciones de ruta", "Route options") : active.joined(separator: " · ")
    }

    private var selector: some View {
        VStack(spacing: Space.m) {
            HStack(spacing: Space.control) {
                VStack(spacing: Space.control) {
                    HStack(spacing: Space.control) {
                        Image(systemName: "circle.circle.fill")
                            .foregroundStyle(.tint)
                            .frame(width: 20).accessibilityHidden(true)
                        StationPicker(title: app.t("Origen", "From"), selection: Binding(
                            get: { app.originId },
                            set: { app.originId = $0; app.originWalk = nil }
                        ))
                    }
                    Divider().padding(.leading, 32)
                    HStack(spacing: Space.control) {
                        Image(systemName: "mappin.circle.fill")
                            .foregroundStyle(.red)
                            .frame(width: 20).accessibilityHidden(true)
                        StationPicker(title: app.t("Destino", "To"), selection: $app.destinationId)
                    }
                }
                Button {
                    Motion.run(Motion.snappy) {
                        (app.originId, app.destinationId) = (app.destinationId, app.originId)
                        app.originWalk = nil
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.body.weight(.semibold)).minTouchTarget()
                }
                .buttonStyle(.plain)
                .adaptiveGlass(.regular.interactive(), in: Circle())
                .accessibilityLabel(app.t("Invertir origen y destino", "Swap origin and destination"))
            }
            Divider()
            let layout = typeSize >= .xxLarge
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs))
                : AnyLayout(HStackLayout(spacing: Space.control))
            layout {
                Button { Task { await fromHere() } } label: {
                    Label(locating ? app.t("Buscando…", "Locating…") : app.t("Desde aquí", "From here"),
                          systemImage: "location.fill")
                        .frame(minHeight: 44)
                }
                .disabled(locating)
                .accessibilityHint(app.t("Usa la parada más cercana como origen", "Use the nearest stop as your origin"))
                if typeSize < .xxLarge { Spacer(minLength: 0) }
                Button { Motion.run(Motion.snappy) { showOptions.toggle() } } label: {
                    HStack(spacing: Space.xs) {
                        Label(app.t("Opciones", "Options"), systemImage: "slider.horizontal.3")
                        Image(systemName: "chevron.down")
                            .font(.caption.bold())
                            .rotationEffect(.degrees(showOptions ? 180 : 0))
                    }
                    .frame(minHeight: 44)
                }
                .accessibilityValue(showOptions ? app.t("Abiertas", "Expanded") : optionsLabel)
            }
            .font(.subheadline.weight(.semibold))
            .buttonStyle(.borderless)
            .padding(.vertical, -Space.s)
            if showOptions {
                Divider()
                routeToggles
            } else if app.requireStepFree || app.includeBusCorridor {
                Text(optionsLabel).font(.footnote.weight(.medium)).foregroundStyle(Brand.subtle)
            }
        }
        .padding(Space.l)
        .surface(Radius.panel)
    }

    @ViewBuilder private var routeToggles: some View {
        Toggle(isOn: $app.requireStepFree) {
            Label { VStack(alignment: .leading) {
                Text(app.t("Ruta sin escalones (Ley 5-13)", "Step-free route (Law 5-13)"))
                Text(app.t("Solo paradas con acceso verificado", "Only stops with verified access")).font(.caption).foregroundStyle(Brand.subtle)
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
        let now = app.now()
        let elevatorAlerts = r.orderedStations.filter { app.activeReport($0.id, now: now)?.elevatorIssue == true }
        let stopsText = r.orderedStations.count == 1
            ? app.t("1 parada", "1 stop")
            : app.t("\(r.orderedStations.count) paradas", "\(r.orderedStations.count) stops")
        return VStack(alignment: .leading, spacing: Space.l) {
            let metrics = typeSize >= .xxLarge
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Space.s))
            metrics {
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.t("Tarifa", "Fare")).font(.subheadline).foregroundStyle(Brand.subtle)
                    Text(r.farePrefix + Money.rd(r.fareDOP)).font(.system(.title, design: .rounded).bold()).contentTransition(.numericText())
                }
                if typeSize < .xxLarge { Spacer(minLength: 0) }
                VStack(alignment: typeSize >= .xxLarge ? .leading : .trailing, spacing: 2) {
                    Text(app.t("Duración aprox.", "Est. duration")).font(.subheadline).foregroundStyle(Brand.subtle)
                    Text("\(r.totalMinutes) min").font(.system(.title, design: .rounded).bold()).monospacedDigit().contentTransition(.numericText())
                }
            }
            HStack(spacing: 8) {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(r.linesUsed, id: \.self) { id in
                            if app.red.line(id) != nil { LineBadge(lineId: id) }
                            if id != r.linesUsed.last { Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary) }
                        }
                    }
                }
                .scrollIndicators(.hidden)
                Text(stopsText).font(.caption).foregroundStyle(Brand.subtle)
            }

            if let walk = app.originWalk, walk.stationId == r.origin.id {
                let totalDoor = walk.walkingMinutes + r.totalMinutes
                let etaMinutes = (DayClock.seconds(now) / 60 + totalDoor) % 1440
                let etaClock = Clock.display(DayClock.hhmm(minutes: etaMinutes))
                HStack(alignment: .center, spacing: Space.s) {
                    Image(systemName: "figure.walk.motion").foregroundStyle(.blue)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(app.t("Puerta a puerta: ~\(totalDoor) min · Llegada ~\(etaClock)",
                                   "Door to door: ~\(totalDoor) min · Arrival ~\(etaClock)"))
                            .font(.subheadline.weight(.semibold))
                        Text(app.t("\(walk.walkingMinutes) min a pie (\(walk.distanceMeters) m) + \(r.totalMinutes) min en red",
                                   "\(walk.walkingMinutes) min walk (\(walk.distanceMeters) m) + \(r.totalMinutes) min transit"))
                            .font(.caption).foregroundStyle(Brand.subtle)
                    }
                    Spacer()
                    Button(app.t("Caminata", "Walk")) {
                        app.walkingRequest = WalkingRequest(station: r.origin, from: nil)
                        app.tab = .mapa
                    }
                    .adaptiveGlassButton()
                    .font(.caption.weight(.semibold))
                }
            }

            if let card = app.selectedCard, card.type != .bank, card.balanceDOP < Double(r.fareDOP) {
                balanceWarning(card: card, fare: r.farePrefix + Money.rd(r.fareDOP))
            }

            if !elevatorAlerts.isEmpty {
                Label(app.t("Ascensor reportado con falla en: \(elevatorAlerts.map(\.officialName).joined(separator: ", "))",
                            "Elevator issue reported at: \(elevatorAlerts.map(\.officialName).joined(separator: ", "))"),
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Brand.warn)
            }

            let rowLayout = typeSize >= .xLarge
                ? AnyLayout(VStackLayout(spacing: Space.control))
                : AnyLayout(HStackLayout(spacing: Space.control))
            GlassGroup(spacing: 8) {
                rowLayout {
                    Button { app.showOnMap(r) } label: {
                        Label(app.t("Ver mapa", "View map"), systemImage: "map")
                            .frame(maxWidth: .infinity)
                    }
                    .adaptiveGlassButton(prominent: true)
                    if app.activeTrip?.route != r {
                        Button { Motion.run { app.startTrip(r) } } label: {
                            Label(app.t("Iniciar", "Start"), systemImage: "play.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .adaptiveGlassButton()
                        .accessibilityLabel(app.t("Iniciar viaje", "Start trip"))
                    }
                }
                .font(.subheadline.weight(.semibold))
                .controlSize(.large)
            }
            Divider()
            rowLayout {
                if r.requires90MinTimer {
                    Button { app.startWindow() } label: {
                        Label(app.t("Iniciar \(app.windowMinutes) min", "Start \(app.windowMinutes) min"), systemImage: "timer")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
                Button {
                    app.ask(app.t("Explícame la ruta de \(r.origin.officialName) a \(r.destination.officialName): transbordos, tarifa y consejos.",
                                  "Explain the route from \(r.origin.officialName) to \(r.destination.officialName): transfers, fare and tips."))
                } label: {
                    Label(app.t("Explicar ruta", "Explain route"), systemImage: "sparkles")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .font(.subheadline.weight(.semibold))
            .buttonStyle(.borderless)
            .padding(.vertical, -Space.s)

            if r.partialFare {
                Text(r.fareExplanation(app.lang)).font(.footnote.weight(.medium))
            }
            fareDetails(r)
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
                    Text("\(alt.farePrefix + Money.rd(alt.fareDOP)) · ~\(alt.totalMinutes) min").bold()
                }
                .font(.footnote)
                .foregroundStyle(Brand.subtle)
            }
        }
        .padding(Space.l)
        .surface(Radius.panel)
    }

    private func fareDetails(_ route: TransitRoute) -> some View {
        let contactless = app.acceptsContactless(route.origin.id)
        return DisclosureGroup {
            VStack(alignment: .leading, spacing: Space.control) {
                Text(contactless
                     ? app.t("En \(route.origin.officialName) puedes pagar con Apple Pay o tarjeta bancaria sin contacto.",
                             "At \(route.origin.officialName) you can pay with Apple Pay or a contactless bank card.")
                     : app.t("En \(route.origin.officialName) usa tarjeta Metro/SIT o boleto.",
                             "At \(route.origin.officialName) use a Metro/SIT card or ticket."))
                if route.requires90MinTimer {
                    Text(app.t("Usa la misma tarjeta en los transbordos SIT.", "Use the same card for SIT transfers."))
                }
                if !route.partialFare { Text(route.fareExplanation(app.lang)) }
            }
            .font(.footnote).foregroundStyle(Brand.subtle)
            .padding(.top, Space.s)
        } label: {
            Label(app.t("Tarifa y formas de pago", "Fare and payment options"), systemImage: "creditcard")
                .font(.subheadline.weight(.medium))
                .frame(minHeight: 44)
        }
    }

    private func timeline(_ r: TransitRoute) -> some View {
        let now = app.now()
        let milestoneNumbers: [Int: Int] = {
            var map: [Int: Int] = [:]
            guard !r.orderedStations.isEmpty else { return map }
            var n = 1
            map[0] = n; n += 1
            for i in 1..<r.orderedStations.count {
                let isTransferArrival = i - 1 < r.segments.count && r.segments[i - 1].isTransfer
                let isLast = i == r.orderedStations.count - 1
                if isTransferArrival || isLast {
                    map[i] = n
                    n += 1
                }
            }
            return map
        }()

        return VStack(alignment: .leading, spacing: 0) {
            SectionHeader(app.t("Recorrido", "Itinerary")).padding(.bottom, Space.s)
            ForEach(Array(r.orderedStations.enumerated()), id: \.offset) { i, st in
                let seg = i > 0 ? r.segments[i - 1] : nil
                if let seg, seg.isTransfer {
                    TransferCallout(from: seg.from, to: seg.to, segment: seg)
                }
                let hasElevatorAlert = app.activeReport(st.id, now: now)?.elevatorIssue == true
                let stepNum = milestoneNumbers[i]
                let isTransferArrival = seg?.isTransfer == true
                let isLast = i == r.orderedStations.count - 1
                HStack(alignment: .top, spacing: Space.s) {
                    VStack(spacing: 0) {
                        Rectangle().fill(i == 0 ? .clear : app.color(forLine: st.lineId)).frame(width: 4, height: 8)
                        if let stepNum {
                            Text("\(stepNum)")
                                .font(.caption2.weight(.heavy).monospacedDigit())
                                .foregroundStyle(Brand.badgeForeground(forHex: app.red.line(st.lineId)?.colorHex ?? "#64748B"))
                                .frame(width: 22, height: 22)
                                .background(app.color(forLine: st.lineId), in: Circle())
                                .overlay { Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1) }
                        } else {
                            Circle()
                                .fill(Color(.systemBackground))
                                .overlay { Circle().stroke(app.color(forLine: st.lineId), lineWidth: 3) }
                                .frame(width: 12, height: 12)
                        }
                        Rectangle().fill(isLast ? .clear : app.color(forLine: st.lineId)).frame(width: 4)
                            .frame(minHeight: 18)
                    }
                    .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(st.officialName)
                            .font(stepNum != nil ? .body.bold() : .subheadline)
                        if i == 0 {
                            Text(app.t("Abordaje", "Boarding")).font(.caption.weight(.medium)).foregroundStyle(Brand.subtle)
                        } else if isLast {
                            Text(app.t("Llegada", "Arrival")).font(.caption.weight(.medium)).foregroundStyle(Brand.subtle)
                        } else if isTransferArrival {
                            Text(app.t("Continúa por \(app.red.line(st.lineId)?.shortCode ?? st.lineId)",
                                       "Continue on \(app.red.line(st.lineId)?.shortCode ?? st.lineId)"))
                                .font(.caption.weight(.medium)).foregroundStyle(Brand.subtle)
                        }
                        if hasElevatorAlert {
                            Label(app.t("Ascensor reportado", "Elevator alert"), systemImage: "exclamationmark.triangle.fill")
                                .font(.caption2.weight(.semibold)).foregroundStyle(Brand.warn)
                        }
                    }
                    .padding(.top, 5)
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
                        } label: { Image(systemName: "trash").minTouchTarget() }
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
        let info = Self.info(from: from, to: to, segment: segment, lang: app.lang)
        let isBus = segment.transferType == .busCorridor
        let mins = String(format: "%g", segment.minutes)
        HStack(spacing: Space.s) {
            Image(systemName: isBus ? "bus.fill" : (info.free ? "arrow.triangle.swap" : "arrow.left.arrow.right.circle"))
                .foregroundStyle(isBus ? Brand.warn : (info.free ? Brand.ok : Brand.warn))
            VStack(alignment: .leading, spacing: 2) {
                Text(info.title).font(.subheadline.bold())
                Text(info.subtitle).font(.caption).foregroundStyle(Brand.subtle)
                Text(isBus ? app.t("\(mins) min en autobús", "\(mins) min by bus")
                           : app.t("\(mins) min caminando", "\(mins) min walk"))
                    .font(.caption2).foregroundStyle(Brand.subtle)
            }
        }
        .padding(.vertical, Space.xs)
        .padding(.leading, Space.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .leading) {
            Capsule().fill(isBus ? Brand.warn : (info.free ? Brand.ok : Brand.warn)).frame(width: 3)
        }
        .padding(.leading, 26)
        .padding(.vertical, 4)
    }

    /// Mismo criterio que getTransferBadgeInfo de la web, corrigiendo L2↔L2C y corredores
    static func info(from a: Station, to b: Station, segment: RouteSegment? = nil, lang: Lang) -> (title: String, subtitle: String, free: Bool) {
        let pair = "\(a.lineId)->\(b.lineId)"
        if segment?.transferType == .busCorridor {
            let name = segment?.corridorName ?? lang.pick("Corredor OMSA / SIT", "OMSA / SIT corridor")
            return (name,
                    lang.pick("Valida al entrar. Hasta dos transbordos en 90 min",
                              "Validate on entry. Up to two transfers in 90 min"), true)
        }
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
        if ["L2->L2C", "L2C->L2"].contains(pair) {
            return (lang.pick("Continuación L2 ↔ L2C · María Montez (Km 9)", "L2 ↔ L2C link · María Montez (Km 9)"),
                    lang.pick("Conexión directa \(a.lineId) → \(b.lineId) sin salir de torniquetes (RD$20)",
                              "Direct connection \(a.lineId) → \(b.lineId) inside gates (RD$20)"), true)
        }
        if ["T2->L2C", "L2C->T2"].contains(pair) || a.officialName.contains("Alcarrizos") || a.officialName.contains("Pablo Adón") {
            return (lang.pick("Transbordo SIT · Los Alcarrizos", "SIT transfer · Los Alcarrizos"),
                    lang.pick("Enlace \(a.lineId) → \(b.lineId) cubierto dentro de la ventana integrada de 90 min",
                              "Link \(a.lineId) → \(b.lineId) covered within the 90-min integrated window"), true)
        }
        return (lang.pick("Transbordo en \(a.officialName)", "Transfer at \(a.officialName)"),
                lang.pick("Cambia de \(a.lineId) a \(b.lineId)", "Switch from \(a.lineId) to \(b.lineId)"), false)
    }
}
