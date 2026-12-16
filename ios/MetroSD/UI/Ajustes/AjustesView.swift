import SwiftUI

struct AjustesView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var refreshing = false

    var body: some View {
        Form {
            Section {
                VStack(spacing: Space.m) {
                    Image("AppLogo")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 76, height: 76)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(.white.opacity(0.25), lineWidth: 0.75)
                        }
                        .shadow(color: .black.opacity(0.14), radius: 8, y: 3)
                        .accessibilityHidden(true)
                    Text("Movilízate RD").font(.title2.bold())
                    Text(app.t("Guía independiente de movilidad urbana en Santo Domingo. No es una app oficial ni está afiliada a OPRET, FITRAM ni al Gobierno dominicano.",
                               "Independent urban transit guide for Santo Domingo. Not an official app and not affiliated with OPRET, FITRAM, or the Dominican Government."))
                        .font(.footnote).foregroundStyle(Brand.subtle).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, Space.s)
            }

            Section(app.t("Preferencias", "Preferences")) {
                Picker(app.t("Idioma", "Language"), selection: $app.lang) {
                    Text("Español").tag(Lang.es)
                    Text("English").tag(Lang.en)
                }
                Picker(app.t("Apariencia", "Appearance"), selection: $app.theme) {
                    Text(app.t("Sistema", "System")).tag(ThemeChoice.system)
                    Text(app.t("Claro", "Light")).tag(ThemeChoice.light)
                    Text(app.t("Oscuro", "Dark")).tag(ThemeChoice.dark)
                }
                Toggle(isOn: $app.clearMode) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.t("Más grande y claro", "Larger and clearer")).font(.body.weight(.semibold))
                            Text(app.t("Texto al 130 % o más y la ruta con lo esencial primero",
                                       "Text at 130 % or more and routes with the essentials first"))
                                .font(.caption).foregroundStyle(Brand.subtle)
                        }
                    } icon: { Image(systemName: "textformat.size") }
                }
                Picker(app.t("Tamaño del texto", "Text size"), selection: $app.textScale) {
                    Text("100 %").tag(TextScale.normal)
                    Text("115 %").tag(TextScale.large)
                    Text("130 %").tag(TextScale.xlarge)
                }
            }

            Section {
                Picker(selection: $app.widgetStationId) {
                    Text(app.t("Origen de tu ruta favorita", "Origin of your favorite route")).tag(String?.none)
                    ForEach(app.red.stations) { st in
                        Text("\(st.officialName) · \(st.lineId)").tag(String?.some(st.id))
                    }
                } label: {
                    Label(app.t("Estación del último tren", "Last-train station"), systemImage: "tram.fill")
                }
                .pickerStyle(.navigationLink)
            } header: {
                Text(app.t("Widgets", "Widgets"))
            } footer: {
                Text(app.t("Los widgets de la pantalla de inicio y bloqueada muestran tu ruta favorita con su tarifa, la ventana SIT y el último tren desde esta estación. Durante la ventana SIT también verás la cuenta regresiva en la pantalla bloqueada y en la Dynamic Island.",
                           "Home and Lock Screen widgets show your favorite route with its fare, the SIT window and the last train from this station. During the SIT window you'll also see the countdown on the Lock Screen and in the Dynamic Island."))
            }

            Section(app.t("Datos", "Data")) {
                NavigationLink { TransparenciaView(showDone: false) } label: {
                    Label(app.t("Transparencia de datos", "Data transparency"), systemImage: "checkmark.shield")
                }
                NavigationLink { PrivacidadView(showDone: false) } label: {
                    Label(app.t("Privacidad", "Privacy"), systemImage: "hand.raised")
                }
                LabeledContent(app.t("Servicio verificado", "Service verified"),
                               value: DataFreshness.display(app.service.verifiedAt, lang: app.lang))
                LabeledContent(app.t("Versión de datos", "Data version"), value: app.service.version)
                LabeledContent(app.t("Red verificada", "Network verified"),
                               value: DataFreshness.display(app.red.lastVerifiedDate, lang: app.lang))
                LabeledContent(app.t("Estaciones", "Stations"), value: "\(app.red.stations.count)")
                LabeledContent(app.t("Asistente", "Assistant"),
                               value: Gemini.isAvailable ? "Gemini" : app.t("Solo sin conexión", "Offline only"))
                Button {
                    Task { await checkUpdates() }
                } label: {
                    HStack {
                        Label(app.t("Buscar actualizaciones ahora", "Check for updates now"), systemImage: "arrow.clockwise")
                        Spacer()
                        if refreshing { ProgressView() }
                    }
                }
                .disabled(refreshing)
                if app.networkUpdateReady {
                    Label(app.t("Nueva red descargada: se aplicará al reiniciar la app.",
                                "New network downloaded: applies on next launch."),
                          systemImage: "sparkles")
                        .font(.caption).foregroundStyle(Brand.ok)
                }
            }

            Section {
                Text(app.t("Horarios, tarifas y coordenadas vienen de publicaciones de OPRET y FITRAM. Si algo no coincide con lo que ves en la estación, manda la información oficial.",
                           "Hours, fares and coordinates come from OPRET and FITRAM publications. If something differs from what you see at the station, the official information wins."))
                    .font(.footnote).foregroundStyle(Brand.subtle)
            }
        }
        .navigationTitle(app.t("Ajustes", "Settings"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button(app.t("Listo", "Done")) { dismiss() } } }
    }

    private func checkUpdates() async {
        refreshing = true
        defer { refreshing = false }
        let res = await ServiceSync.refresh(app, force: true)
        switch res {
        case .updated:
            app.showToast(app.t("Datos actualizados (\(app.service.version))", "Data updated (\(app.service.version))"))
        case .upToDate:
            app.showToast(app.t("Tus datos ya están al día", "Your data is already up to date"))
        case .failed:
            app.showToast(app.t("Sin conexión para comprobar actualizaciones", "Offline — couldn't check updates"))
        case .skipped:
            break
        }
    }
}

/// Transparencia: de dónde sale cada dato y qué falta por verificar
struct TransparenciaView: View {
    var showDone = true
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var inspectingStation: Station?

    private var pending: [Station] { app.red.stations.filter { $0.verificationStatus == .toVerify } }
    private var highlighted: [Station] { app.red.stations.filter { $0.isHighlightedForValidation == true } }

    var body: some View {
        List {
            Section {
                DataFreshnessLabel()
            }
            Section(app.t("Fuentes oficiales", "Official sources")) {
                ForEach(app.red.officialSources, id: \.self) { s in
                    if let url = URL(string: s), url.scheme != nil { Link(s, destination: url).font(.footnote) }
                    else { Text(s).font(.footnote) }
                }
                LabeledContent(app.t("Entidades", "Agencies"), value: app.red.managingEntities.joined(separator: ", "))
                LabeledContent(app.t("Esquema", "Schema"), value: app.red.schemaVersion)
            }
            // El recorrido de las líneas en el mapa sale de OpenStreetMap (licencia ODbL, pide atribución)
            Section {
                Link(destination: URL(string: "https://www.openstreetmap.org/copyright")!) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.t("Trazado de las líneas: © colaboradores de OpenStreetMap",
                                       "Line paths: © OpenStreetMap contributors")).font(.footnote)
                            Text(app.t("Vías, cables y calles de OSM (ODbL)\(Trazados.bundled.map { " · \($0.generado)" } ?? "")",
                                       "Tracks, cables and streets from OSM (ODbL)\(Trazados.bundled.map { " · \($0.generado)" } ?? "")"))
                                .font(.caption2).foregroundStyle(Brand.subtle)
                        }
                        Spacer()
                        Image(systemName: "arrow.up.right.square").font(.caption).foregroundStyle(Brand.subtle)
                    }
                }
            } header: {
                Text(app.t("Mapa", "Map"))
            } footer: {
                Text(app.t("Las estaciones salen de los datos oficiales; el recorrido entre ellas es aproximado.",
                           "Stations come from official data; the path between them is approximate."))
            }
            Section(app.t("Fuentes de servicio (\(app.service.sources.count))", "Service sources (\(app.service.sources.count))")) {
                ForEach(app.service.sources) { src in
                    if let url = URL(string: src.url) {
                        Link(destination: url) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(src.title).font(.footnote)
                                    Text("\(src.date) · " + (src.official ? app.t("Oficial", "Official") : app.t("Prensa / referencia", "Press / reference")))
                                        .font(.caption2).foregroundStyle(Brand.subtle)
                                }
                                Spacer()
                                Image(systemName: "arrow.up.right.square").font(.caption).foregroundStyle(Brand.subtle)
                            }
                        }
                    }
                }
            }
            Section {
                ForEach(highlighted) { st in
                    let v = app.validations.first { $0.stationId == st.id }
                    Button { inspectingStation = st } label: {
                        StationRow(station: st, trailing: v.map { "\($0.distanceMeters) m" } ?? app.t("Sin validar", "Not checked"))
                    }
                    .foregroundStyle(.primary)
                }
            } header: {
                Text(app.t("Estaciones a validar en sitio", "Stations to check on site"))
            } footer: {
                Text(app.t("Abre la ficha estando en la estación y toca «Validar GPS». Coinciden si estás a 150 m o menos.",
                           "Open the station while there and tap “Validate GPS”. It matches within 150 m."))
            }
            Section(app.t("Por verificar (\(pending.count))", "To verify (\(pending.count))")) {
                if pending.isEmpty {
                    Text(app.t("Todo verificado.", "Everything verified.")).foregroundStyle(Brand.subtle)
                }
                ForEach(pending) { st in
                    Button { inspectingStation = st } label: {
                        StationRow(station: st)
                    }
                    .foregroundStyle(.primary)
                }
            }
        }
        .sheet(item: $inspectingStation) { st in
            StationSheet(station: st)
        }
        .navigationTitle(app.t("Transparencia", "Transparency"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showDone {
                ToolbarItem(placement: .confirmationAction) { Button(app.t("Listo", "Done")) { dismiss() } }
            }
        }
    }
}

struct PrivacidadView: View {
    var showDone = true
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var confirmErase = false

    var body: some View {
        List {
            Section {
                row("iphone", app.t("Todo se guarda en este teléfono", "Everything stays on this phone"),
                    app.t("Rutas, tarjetas, reportes y chat viven en el almacenamiento local. No hay cuentas ni nube.",
                          "Routes, cards, reports and chat live in local storage. No accounts, no cloud."))
                row("location", app.t("Ubicación solo al pedirla", "Location only on request"),
                    app.t("Se usa para la estación más cercana, la ruta a pie, validar coordenadas, el modo Mapas del asistente y las preguntas «desde donde estoy». Con Gemini, las coordenadas de esa pregunta se envían a Google.",
                          "Used for nearest station, walking route, validating coordinates, the assistant's Maps mode and “from where I am” questions. With Gemini, the coordinates for that question are sent to Google."))
                row("sparkles", app.t("Asistente y actualizaciones", "Assistant & updates"),
                    app.t("Cuando hay proxy configurado, tus preguntas viajan a un Cloudflare Worker con un identificador aleatorio anónimo (sin cuenta ni clave en la app) hacia Gemini. Al abrir, la app también puede consultar horarios y datos oficiales en GitHub.",
                          "When a proxy is configured, your questions go through a Cloudflare Worker with an anonymous random ID (no account or key in the app) to Gemini. On launch, the app may also check GitHub for updated service schedules."))
                row("mic", app.t("Dictado", "Dictation"),
                    app.t("El reconocimiento de voz lo hace Apple y solo mientras grabas.", "Speech recognition is done by Apple, only while recording."))
            }
            if Gemini.isAvailable {
                Section {
                    Toggle(isOn: $app.aiCloudConsent) {
                        Label(app.t("Asistente en la nube (Gemini)", "Cloud assistant (Gemini)"), systemImage: "cloud")
                    }
                } footer: {
                    Text(app.t("Si está desactivado, todas tus preguntas se responden localmente sin salir de tu teléfono.",
                               "When turned off, all questions are answered locally without leaving your phone."))
                }
            }
            if let policyURL = URL(string: "https://github.com/Joypawbs/metro-santo-domingo/blob/main/docs/privacidad.md") {
                Section {
                    Link(destination: policyURL) {
                        Label(app.t("Política de privacidad completa", "Full privacy policy"), systemImage: "doc.text")
                    }
                }
            }
            Section {
                Button(app.t("Borrar todos mis datos", "Erase all my data"), role: .destructive) { confirmErase = true }
            }
        }
        .navigationTitle(app.t("Privacidad", "Privacy"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showDone {
                ToolbarItem(placement: .confirmationAction) { Button(app.t("Listo", "Done")) { dismiss() } }
            }
        }
        .confirmationDialog(app.t("¿Borrar todo?", "Erase everything?"), isPresented: $confirmErase, titleVisibility: .visible) {
            Button(app.t("Borrar", "Erase"), role: .destructive) {
                app.eraseAll()
                dismiss()
            }
        } message: {
            Text(app.t("Se borran tarjetas, rutas guardadas, reportes, validaciones y el chat. No se puede deshacer.",
                       "Cards, saved routes, reports, checks and chat are erased. This can't be undone."))
        }
    }

    private func row(_ symbol: String, _ title: String, _ body: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.bold())
                Text(body).font(.caption).foregroundStyle(Brand.subtle)
            }
        } icon: { Image(systemName: symbol).foregroundStyle(.tint) }
    }
}
