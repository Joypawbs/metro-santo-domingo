import SwiftUI

struct AjustesView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                VStack(spacing: Space.m) {
                    HStack(spacing: Space.l) {
                        MetroGlassBadge(size: 64)
                        Image("TelefericoT").resizable().renderingMode(.template).scaledToFit()
                            .foregroundStyle(.white)
                            .padding(14)
                            .frame(width: 64, height: 64)
                            .adaptiveGlass(.regular.tint(Brand.telefericoBlue.opacity(0.85)), in: Circle())
                            .accessibilityLabel(app.t("Teleférico", "Cable Car"))
                    }
                    Text("Metro SD").font(.title2.bold())
                    Text(app.t("Proyecto independiente. No es una app oficial de OPRET, FITRAM ni del Gobierno dominicano. Los logos se usan solo para identificar el sistema de transporte.",
                               "Independent project. Not an official app of OPRET, FITRAM or the Dominican Government. Logos are used only to identify the transit system."))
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
                Button { app.sheet = nil; Task { try? await Task.sleep(for: .milliseconds(350)); app.sheet = .transparency } } label: {
                    Label(app.t("Transparencia de datos", "Data transparency"), systemImage: "checkmark.shield")
                }
                Button { app.sheet = nil; Task { try? await Task.sleep(for: .milliseconds(350)); app.sheet = .privacy } } label: {
                    Label(app.t("Privacidad", "Privacy"), systemImage: "hand.raised")
                }
                LabeledContent(app.t("Red verificada", "Network verified"), value: app.red.lastVerifiedDate)
                LabeledContent(app.t("Estaciones", "Stations"), value: "\(app.red.stations.count)")
                LabeledContent(app.t("Asistente", "Assistant"),
                               value: Gemini.isAvailable ? "Gemini" : app.t("Solo sin conexión", "Offline only"))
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
}

/// Transparencia: de dónde sale cada dato y qué falta por verificar
struct TransparenciaView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    private var pending: [Station] { app.red.stations.filter { $0.verificationStatus == .toVerify } }
    private var highlighted: [Station] { app.red.stations.filter { $0.isHighlightedForValidation == true } }

    var body: some View {
        List {
            Section(app.t("Fuentes oficiales", "Official sources")) {
                ForEach(app.red.officialSources, id: \.self) { s in
                    if let url = URL(string: s), url.scheme != nil { Link(s, destination: url).font(.footnote) }
                    else { Text(s).font(.footnote) }
                }
                LabeledContent(app.t("Entidades", "Agencies"), value: app.red.managingEntities.joined(separator: ", "))
                LabeledContent(app.t("Esquema", "Schema"), value: app.red.schemaVersion)
            }
            Section {
                ForEach(highlighted) { st in
                    let v = app.validations.first { $0.stationId == st.id }
                    Button { app.sheet = .station(st.id) } label: {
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
                    StationRow(station: st)
                }
            }
        }
        .navigationTitle(app.t("Transparencia", "Transparency"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button(app.t("Listo", "Done")) { dismiss() } } }
    }
}

struct PrivacidadView: View {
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
                row("sparkles", app.t("Asistente", "Assistant"),
                    app.t("Tus preguntas se envían a Gemini (Google) para responder. Sin clave, todo se responde en el teléfono.",
                          "Your questions go to Gemini (Google) to be answered. Without a key, everything is answered on the phone."))
                row("mic", app.t("Dictado", "Dictation"),
                    app.t("El reconocimiento de voz lo hace Apple y solo mientras grabas.", "Speech recognition is done by Apple, only while recording."))
            }
            Section {
                Button(app.t("Borrar todos mis datos", "Erase all my data"), role: .destructive) { confirmErase = true }
            }
        }
        .navigationTitle(app.t("Privacidad", "Privacy"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button(app.t("Listo", "Done")) { dismiss() } } }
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
