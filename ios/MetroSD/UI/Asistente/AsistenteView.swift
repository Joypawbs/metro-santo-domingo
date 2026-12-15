import SwiftUI
import UIKit

/// Asistente: Gemini con búsqueda o Maps cuando hay clave, y el motor local sin conexión siempre
/// como respaldo. Dictado en español o inglés y lectura en voz por burbuja.
struct AsistenteView: View {
    @EnvironmentObject private var app: AppState
    @State private var input = ""
    @State private var thinking = false
    @State private var pendingConsentPrompt: String? = nil
    @State private var showCloudConsent = false
    @StateObject private var speaker = Speaker()
    @StateObject private var dictation = Dictation()
    @FocusState private var focused: Bool

    private var quick: [String] {
        [app.t("Desde donde estoy, ¿cómo llego a la UASD?", "From where I am, how do I get to UASD?"),
         app.t("¿Cuánto cuesta el pasaje integrado?", "How much is the integrated fare?"),
         app.t("¿Cómo voy de Los Alcarrizos a la UASD?", "How do I get from Los Alcarrizos to UASD?"),
         app.t("¿A qué hora cierra el Metro?", "When does the Metro close?"),
         app.t("¿Qué estaciones tienen ascensor?", "Which stations have elevators?")]
    }

    private static let chatEnd = "fin-del-chat"

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Space.m) {
                    intro
                    ForEach(Array(app.chat.enumerated()), id: \.element.id) { index, msg in
                        let previousPrompt = index > 0 && app.chat[index - 1].fromUser ? app.chat[index - 1].text : nil
                        Bubble(message: msg, speaker: speaker, retryPrompt: previousPrompt) { prompt in
                            Task { await send(prompt) }
                        }
                        .id(msg.id)
                    }
                    if thinking {
                        HStack(spacing: Space.s) {
                            ProgressView()
                            Text(app.t("Consultando…", "Thinking…")).font(.subheadline).foregroundStyle(Brand.subtle)
                        }
                        .id("thinking")
                    }
                    // Final real del chat: la última línea de la respuesta
                    Color.clear.frame(height: 1).id(Self.chatEnd).accessibilityHidden(true)
                }
                .padding(Space.m)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChangeCompat(of: app.chat.count) { _ in
                // Normalmente se lee la respuesta desde su inicio; en las capturas (-alFinal) se baja
                // al final para comprobar que la última línea queda sobre el campo de texto
                if ScrolledToEndForCI.on { proxy.scrollTo(Self.chatEnd, anchor: .bottom) }
                else if let last = app.chat.last { Motion.run { proxy.scrollTo(last.id, anchor: .top) } }
            }
            .onChangeCompat(of: thinking) { now in if now { Motion.run { proxy.scrollTo("thinking", anchor: .bottom) } } }
        }
        // Un solo margen inferior: el campo de texto (que ya trae su aire) más la Ventana SIT flotante
        // de iOS 16–26.0. Sin tabBarClearance aquí: sumaría una segunda banda vacía.
        .safeAreaInset(edge: .bottom, spacing: 0) { composer }
        .modifier(ScrolledToEndForCI())
        .navigationTitle(app.t("Asistente", "Assistant"))
        .toolbar {
            SettingsToolbarButton()
            if !app.chat.isEmpty {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(app.t("Borrar chat", "Clear chat"), systemImage: "trash") {
                        speaker.stop()
                        Motion.run { app.chat = [] }
                    }
                }
            }
        }
        .task(id: app.pendingQuestion) {
            if let q = app.pendingQuestion {
                // Borrar la pregunta cambia el id de este .task y SwiftUI lo cancela (y con él la
                // petición a Gemini: NSURLErrorDomain -999). Por eso se envía en una tarea aparte.
                app.pendingQuestion = nil
                Task { await send(q) }
            }
        }
        .onChangeCompat(of: dictation.text) { t in if !t.isEmpty { input = t } }
        .onChangeCompat(of: dictation.error) { err in if let err { app.showToast(err) } }
        .onDisappear {
            dictation.stop()
            speaker.stop()
        }
        .alert(app.t("Usar asistente en la nube (Gemini)", "Use cloud assistant (Gemini)"), isPresented: $showCloudConsent) {
            Button(app.t("Aceptar y enviar", "Accept & send")) {
                app.aiCloudConsent = true
                if let prompt = pendingConsentPrompt {
                    pendingConsentPrompt = nil
                    Task { await send(prompt, forceLocal: false) }
                }
            }
            Button(app.t("Solo motor local", "Offline engine only")) {
                if let prompt = pendingConsentPrompt {
                    pendingConsentPrompt = nil
                    Task { await send(prompt, forceLocal: true) }
                }
            }
            Button(app.t("Cancelar", "Cancel"), role: .cancel) {
                pendingConsentPrompt = nil
            }
        } message: {
            Text(app.t("Tus preguntas (y tu ubicación solo si usas Mapas o preguntas «desde donde estoy») se envían a Google Gemini mediante un proxy anónimo. También puedes usar solo el motor local sin conexión. Puedes cambiar esto en Ajustes → Privacidad.",
                       "Your questions (and your location only if you use Maps or ask “from where I am”) are sent to Google Gemini via an anonymous proxy. You can also use the offline local engine only. Change this anytime in Settings → Privacy."))
        }
    }

    // MARK: Encabezado: modos y preguntas rápidas

    private var intro: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.s) {
                MetroGlassBadge(size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.t("Asistente independiente", "Independent assistant")).font(.headline)
                    // Promete solo lo que puede cumplir: si Gemini no responde, lo dice cada burbuja
                    Text(Gemini.isAvailable ? app.t("Gemini con datos de OPRET y FITRAM · si no responde, contesta el motor local",
                                                    "Gemini with OPRET and FITRAM data · if it doesn’t answer, the local engine does")
                                            : app.t("Solo motor local en esta instalación (sin asistente en la nube) · rutas y tarifas sin conexión",
                                                    "Local engine only in this install (no cloud assistant) · offline routes and fares"))
                        .font(.caption).foregroundStyle(Brand.subtle)
                    // Fecha de los datos que usa el asistente (aviso si pasaron más de 60 días)
                    DataFreshnessLabel(compact: true)
                }
            }
            ScrollView(.horizontal) {
                GlassGroup(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(AssistantMode.allCases, id: \.self) { m in
                            GlassChip(title: m.label(app.lang), systemImage: m.symbol, selected: app.assistantMode == m) {
                                Motion.run(Motion.snappy) { app.assistantMode = m }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .padding(.trailing, Space.xl)
                }
            }
            .scrollIndicators(.hidden)
            .chipRowFade()
            if app.chat.isEmpty {
                VStack(alignment: .leading, spacing: Space.s) {
                    ForEach(quick, id: \.self) { q in
                        Button { Task { await send(q) } } label: {
                            HStack {
                                Text(q).font(.subheadline).multilineTextAlignment(.leading)
                                Spacer()
                                Image(systemName: "arrow.up.circle").foregroundStyle(.tint)
                            }
                            .padding(Space.m)
                            .surface(Radius.small)
                        }
                        .pressable()
                        .foregroundStyle(.primary)
                    }
                }
            }
        }
    }

    // MARK: Caja de texto

    private var composer: some View {
        GlassGroup(spacing: 10) {
            HStack(spacing: 10) {
                Button { Task { await dictation.toggle(lang: app.lang) } } label: {
                    Image(systemName: dictation.isRecording ? "stop.fill" : "mic.fill")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .pulseCompat(dictation.isRecording)
                }
                .buttonStyle(.plain)
                .adaptiveGlass(dictation.isRecording ? .regular.tint(.red).interactive() : .regular.interactive(), in: Circle())
                .accessibilityLabel(dictation.isRecording ? app.t("Detener dictado", "Stop dictation") : app.t("Dictar", "Dictate"))

                TextField(app.t("Pregunta sobre rutas, tarifas, horarios…", "Ask about routes, fares, hours…"), text: $input, axis: .vertical)
                    .lineLimit(1...4)
                    .focused($focused)
                    .padding(.horizontal, Space.m)
                    .padding(.vertical, 12)
                    .adaptiveGlass(.regular.interactive(), in: RoundedRectangle(cornerRadius: 22, style: .continuous))

                Button { Task { await send(input) } } label: {
                    Image(systemName: "arrow.up").font(.body.weight(.bold)).frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
                .adaptiveGlass(.regular.tint(.accentColor).interactive(), in: Circle())
                .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || thinking)
                .accessibilityLabel(app.t("Enviar", "Send"))
            }
        }
        .padding(.horizontal, Space.m)
        .padding(.top, Space.s)
        .padding(.bottom, Space.s + BottomBars.floatingSIT(active: app.timerStartedAt != nil))
        // Fondo de barra que baja hasta el borde: el chat no se lee a través del campo de texto,
        // de la Ventana SIT ni de la barra de pestañas (el texto pasa por debajo, no se mezcla)
        .background(.bar, ignoresSafeAreaEdges: .bottom)
        .overlay(alignment: .top) { Divider() }
    }

    private func send(_ raw: String, forceLocal: Bool = false) async {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !thinking else { return }
        if !forceLocal, Gemini.isAvailable, !app.aiCloudConsent {
            pendingConsentPrompt = text
            showCloudConsent = true
            return
        }
        if dictation.isRecording { await dictation.toggle(lang: app.lang) }
        input = ""
        focused = false
        let history = app.chat.map { Gemini.Turn(fromUser: $0.fromUser, text: $0.text) }
        app.chat.append(ChatMessage(fromUser: true, text: text))
        thinking = true
        // La ubicación se pide solo al usarla: en modo Mapas o si la pregunta sale "desde donde estoy",
        // en cualquier modo. Sin permiso no se inventan coordenadas (Mapas usa su punto de referencia).
        var coords: Coordinates?
        var nearest: NearestStation?
        if app.assistantMode == .maps || HereRouting.mentionsHere(text),
           let loc = await LocationProvider.shared.current() {
            coords = Coordinates(lat: loc.coordinate.latitude, lng: loc.coordinate.longitude)
            nearest = TransitEngine.nearestStation(lat: loc.coordinate.latitude, lng: loc.coordinate.longitude,
                                                   in: app.red, onlyStepFree: app.requireStepFree)
        }
        let reply = await Gemini.chat(text, history: history, mode: app.assistantMode, location: coords,
                                      nearest: nearest, lang: app.lang, requireStepFree: app.requireStepFree,
                                      allowCloud: !forceLocal && app.aiCloudConsent, red: app.red)
        thinking = false
        app.chat.append(ChatMessage(
            fromUser: false,
            text: reply.text,
            links: reply.links,
            routeStationIds: reply.route.map { [$0.origin.id, $0.destination.id] },
            routeIncludeBusCorridor: reply.route?.externalBusCorridorUsed,
            routeRequireStepFree: app.requireStepFree,
            source: reply.source,
            fallback: reply.fallback
        ))
    }
}

/// Burbuja del chat. Las respuestas traen enlaces de fuentes, la ruta que se detectó, copiar, reintentar y audio.
private struct Bubble: View {
    let message: ChatMessage
    @ObservedObject var speaker: Speaker
    let retryPrompt: String?
    let onRetry: (String) -> Void
    @EnvironmentObject private var app: AppState

    private var isSpeakingThis: Bool { speaker.speakingId == message.id.uuidString }

    private var canRetry: Bool {
        guard let reason = message.fallback, retryPrompt != nil else { return false }
        return [.busy, .offline, .error, .limited, .empty].contains(reason)
    }

    /// Quién respondió y, si fue el motor local, por qué (sin exponer la clave)
    @ViewBuilder private var sourceLabel: some View {
        if message.source == "local" {
            Label {
                Text(app.t("Motor local", "Local engine") + (message.fallback.map { " · " + $0.label(app.lang) } ?? ""))
            } icon: { Image(systemName: "internaldrive") }
            .font(.caption2).foregroundStyle(Brand.subtle)
        } else {
            Label("Gemini", systemImage: "sparkles").font(.caption2).foregroundStyle(Brand.subtle)
        }
    }

    var body: some View {
        if message.fromUser {
            HStack {
                Spacer(minLength: 48)
                Text(message.text)
                    .padding(.horizontal, Space.m).padding(.vertical, Space.s)
                    .foregroundStyle(.white)
                    .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            }
        } else {
            let options = RouteOptions(requireStepFree: message.routeRequireStepFree ?? false,
                                       includeBusCorridor: message.routeIncludeBusCorridor ?? false)
            VStack(alignment: .leading, spacing: Space.s) {
                MarkdownText(text: PendingNote.humanized(message.text, lang: app.lang))
                if let ids = message.routeStationIds, ids.count == 2,
                   let r = TransitEngine.route(from: ids[0], to: ids[1], options: options, in: app.red) {
                    Button { app.showOnMap(r) } label: {
                        HStack(spacing: Space.s) {
                            Image(systemName: "map")
                            VStack(alignment: .leading, spacing: 0) {
                                Text("\(r.origin.officialName) → \(r.destination.officialName)").font(.subheadline.bold()).lineLimit(1)
                                Text("\(Money.rd(r.fareDOP)) · ~\(r.totalMinutes) min").font(.caption).foregroundStyle(Brand.subtle)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption)
                        }
                        .padding(Space.s)
                        .surface(Radius.small, tint: .accentColor)
                    }
                    .pressable()
                    .foregroundStyle(.primary)
                }
                if !message.links.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 6) {
                            ForEach(message.links, id: \.self) { l in
                                if let url = URL(string: l.uri) {
                                    Link(destination: url) {
                                        Label(l.title, systemImage: "link").font(.caption).lineLimit(1)
                                    }
                                    .adaptiveGlassButton()
                                }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
                HStack(spacing: Space.m) {
                    sourceLabel
                    Spacer()
                    if canRetry, let prompt = retryPrompt {
                        Button { onRetry(prompt) } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(app.t("Reintentar con Gemini", "Retry with Gemini"))
                    }
                    Button {
                        UIPasteboard.general.string = message.text
                        app.showToast(app.t("Respuesta copiada", "Answer copied"))
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(app.t("Copiar respuesta", "Copy answer"))
                    Button { Task { await speaker.toggle(message.text, id: message.id.uuidString, lang: app.lang, allowCloud: app.aiCloudConsent) } } label: {
                        Image(systemName: isSpeakingThis ? "stop.circle" : "speaker.wave.2")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(app.t("Escuchar respuesta", "Listen to answer"))
                }
            }
            .padding(Space.m)
            .surface()
            .padding(.trailing, Space.l)
        }
    }
}
