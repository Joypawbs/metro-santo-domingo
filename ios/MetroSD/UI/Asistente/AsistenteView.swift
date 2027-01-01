import SwiftUI
import UIKit

/// Asistente: Gemini con búsqueda o Maps cuando hay clave, y el motor local sin conexión siempre
/// como respaldo. Dictado en español o inglés y lectura en voz por burbuja.
struct AsistenteView: View {
    @EnvironmentObject private var app: AppState
    @State private var input = ""
    @State private var requestID: UUID?
    private var thinking: Bool { requestID != nil }
    @State private var pendingConsentPrompt: String? = nil
    @State private var showCloudConsent = false
    @StateObject private var speaker = Speaker()
    @StateObject private var dictation = Dictation()
    @FocusState private var focused: Bool

    private struct QuickPrompt {
        let symbol: String
        let tint: Color
        let text: String
    }

    private var quick: [QuickPrompt] {
        [QuickPrompt(symbol: "location.fill", tint: Brand.metro,
                     text: app.t("Desde donde estoy, ¿cómo llego a la UASD?", "From where I am, how do I get to UASD?")),
         QuickPrompt(symbol: "bus.fill", tint: Brand.sit,
                     text: app.t("¿Cómo voy de BlueMall a la Zona Colonial?", "How do I get from BlueMall to Zona Colonial?")),
         QuickPrompt(symbol: "arrow.triangle.branch", tint: Brand.teal,
                     text: app.t("¿Cómo llego de Los Alcarrizos a la Plaza de la Bandera?", "How do I get from Los Alcarrizos to Plaza de la Bandera?")),
         QuickPrompt(symbol: "creditcard.fill", tint: Brand.omsa,
                     text: app.t("¿Cómo funciona la tarifa integrada de RD$35 en 90 minutos?", "How does the RD$35 integrated 90-minute fare work?")),
         QuickPrompt(symbol: "clock.fill", tint: .indigo,
                     text: app.t("¿Cuáles son los horarios de Metro, SIT y OMSA?", "What are the Metro, SIT and OMSA operating hours?"))]
    }

    private static let chatEnd = "fin-del-chat"

    var body: some View {
        let messages = app.chat
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Space.m) {
                    intro
                    ForEach(Array(messages.enumerated()), id: \.element.id) { index, msg in
                        let previousPrompt = index > 0 && messages[index - 1].fromUser ? messages[index - 1].text : nil
                        Bubble(message: msg, speaker: speaker, retryPrompt: previousPrompt) { prompt in
                            Task { await send(prompt) }
                        }
                        .id(msg.id)
                    }
                    if thinking {
                        HStack(spacing: Space.s) {
                            ProgressView()
                            Text(app.t("Preparando tu guía paso a paso…", "Preparing your step-by-step guide…"))
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                        }
                        .padding(.horizontal, Space.m)
                        .padding(.vertical, Space.s)
                        .adaptiveGlass(.regular, in: Capsule())
                        .id("thinking")
                    }
                    // Final real del chat: la última línea de la respuesta
                    Color.clear.frame(height: 1).id(Self.chatEnd).accessibilityHidden(true)
                }
                .padding(.horizontal, Space.gutter)
                .padding(.vertical, Space.m)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChangeCompat(of: app.chat.count) { _ in
                if app.chat.isEmpty {
                    requestID = nil
                    speaker.stop()
                    return
                }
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
        .background(Color(.systemGroupedBackground))
        .modifier(ScrolledToEndForCI())
        .navigationTitle(app.t("Asistente", "Assistant"))
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) { modeMenu }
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
        .task(id: thinking ? nil : app.pendingQuestion) {
            if !thinking, let q = app.pendingQuestion {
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

    // MARK: Bienvenida y sugerencias

    private var intro: some View {
        VStack(alignment: .leading, spacing: Space.group) {
            if app.chat.isEmpty {
                HStack(spacing: Space.m) {
                    MetroGlassBadge(size: 54)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(app.t("¿Adónde quieres ir?", "Where are you headed?"))
                            .font(.title2.bold())
                        Text(app.t("Rutas, tarifas y horarios, incluso sin conexión.",
                                   "Routes, fares and schedules, even offline."))
                            .font(.subheadline).foregroundStyle(Brand.subtle)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, Space.xs)

                VStack(spacing: 0) {
                    ForEach(quick, id: \.text) { q in
                        Button { Task { await send(q.text) } } label: {
                            HStack(spacing: Space.control) {
                                Image(systemName: q.symbol)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(q.tint)
                                    .frame(width: 36, height: 36)
                                    .background(q.tint.opacity(0.12), in: Circle())
                                    .accessibilityHidden(true)
                                Text(q.text).font(.subheadline.weight(.medium))
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                                Image(systemName: "arrow.up.forward")
                                    .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                            .padding(.vertical, Space.m)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if q.text != quick.last?.text { Divider().padding(.leading, 48) }
                    }
                }
                .padding(.horizontal, Space.m)
                .surface(Radius.panel)
            }
            DataFreshnessLabel(compact: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var modeMenu: some View {
        Menu {
            Picker(app.t("Modo del asistente", "Assistant mode"), selection: $app.assistantMode) {
                ForEach(AssistantMode.allCases, id: \.self) { mode in
                    Label(mode.label(app.lang), systemImage: mode.symbol).tag(mode)
                }
            }
        } label: {
            HStack(spacing: Space.xs) {
                Image(systemName: app.assistantMode.symbol)
                Text(app.assistantMode.label(app.lang)).font(.subheadline.weight(.semibold))
                Image(systemName: "chevron.down").font(.caption2.bold())
            }
        }
        .accessibilityLabel(app.t("Modo del asistente", "Assistant mode"))
        .accessibilityValue(app.assistantMode.label(app.lang))
    }

    // MARK: Caja de texto

    private var composer: some View {
        GlassGroup(spacing: 8) {
            HStack(alignment: .bottom, spacing: Space.s) {
                Button { Task { await dictation.toggle(lang: app.lang) } } label: {
                    Image(systemName: dictation.isRecording ? "stop.fill" : "mic.fill")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .pulseCompat(dictation.isRecording)
                }
                .buttonStyle(.plain)
                .adaptiveGlass(dictation.isRecording ? .regular.tint(.red).interactive() : .regular.interactive(), in: Circle())
                .accessibilityLabel(dictation.isRecording ? app.t("Detener dictado", "Stop dictation") : app.t("Dictar", "Dictate"))

                TextField(app.t("Escribe tu pregunta", "Ask a question"), text: $input, axis: .vertical)
                    .lineLimit(1...4)
                    .focused($focused)
                    .padding(.horizontal, Space.m)
                    .padding(.vertical, 12)
                    .frame(minHeight: 44)
                    .adaptiveGlass(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

                Button { Task { await send(input) } } label: {
                    Image(systemName: "arrow.up").font(.body.weight(.bold)).frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
                .adaptiveGlass(.regular.tint(Brand.metro).interactive(), in: Circle())
                .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || thinking)
                .accessibilityLabel(app.t("Enviar", "Send"))
            }
        }
        .padding(.horizontal, Space.gutter)
        .padding(.top, Space.s)
        .padding(.bottom, Space.s + BottomBars.floatingSIT(active: app.timerStartedAt != nil))
        .background {
            if #available(iOS 26, *) {
                // El borde de desplazamiento mantiene el texto separado de los controles.
                Color.clear
            } else {
                Rectangle().fill(.bar).ignoresSafeArea(edges: .bottom)
            }
        }
    }

    private func send(_ raw: String, forceLocal: Bool = false) async {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !thinking else { return }
        if !forceLocal, Gemini.isAvailable, !app.aiCloudConsent {
            pendingConsentPrompt = text
            showCloudConsent = true
            return
        }
        if dictation.isRecording { dictation.stop() }
        input = ""
        focused = false
        let history = app.chat.map { Gemini.Turn(fromUser: $0.fromUser, text: $0.text) }
        let question = ChatMessage(fromUser: true, text: text)
        let mode = app.assistantMode
        let stepFree = app.requireStepFree
        let lang = app.lang
        requestID = question.id
        app.chat.append(question)
        defer {
            if requestID == question.id { requestID = nil }
        }
        // La ubicación se pide solo al usarla: en modo Mapas o si la pregunta sale "desde donde estoy",
        // en cualquier modo. Sin permiso no se inventan coordenadas (Mapas usa su punto de referencia).
        var coords: Coordinates?
        var nearest: NearestStation?
        if mode == .maps || HereRouting.mentionsHere(text),
           let loc = await LocationProvider.shared.current() {
            coords = Coordinates(lat: loc.coordinate.latitude, lng: loc.coordinate.longitude)
            nearest = TransitEngine.nearestStation(lat: loc.coordinate.latitude, lng: loc.coordinate.longitude,
                                                   in: app.red, onlyStepFree: stepFree)
        }
        // Borrar el chat o los datos mientras se espera el GPS invalida también la consulta.
        guard app.chat.last?.id == question.id else { return }
        let reply = await Gemini.chat(text, history: history, mode: mode, location: coords,
                                      nearest: nearest, lang: lang, requireStepFree: stepFree,
                                      allowCloud: !forceLocal && app.aiCloudConsent, red: app.red)
        guard app.chat.last?.id == question.id else { return }
        app.chat.append(ChatMessage(
            fromUser: false,
            text: reply.text,
            links: reply.links,
            routeStationIds: reply.route.map { [$0.origin.id, $0.destination.id] },
            routeIncludeBusCorridor: reply.route?.externalBusCorridorUsed,
            routeRequireStepFree: stepFree,
            source: reply.source,
            fallback: reply.fallback
        ))
    }
}

/// Burbuja del chat. Las respuestas traen pasos en bolitas y negrita, ruta sugerida, copiar, reintentar y voz.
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
                Text(app.t("Guía local", "Local guide") + (message.fallback.map { " · " + $0.label(app.lang) } ?? ""))
            } icon: { Image(systemName: "internaldrive") }
            .font(.caption2.weight(.medium)).foregroundStyle(Brand.subtle)
        } else {
            Label("Movilízate RD IA · Gemini", systemImage: "sparkles")
                .font(.caption2.weight(.medium))
                .foregroundStyle(Brand.subtle)
        }
    }

    var body: some View {
        if message.fromUser {
            HStack {
                Spacer(minLength: 48)
                Text(message.text)
                    .padding(.horizontal, Space.m).padding(.vertical, Space.s)
                    .foregroundStyle(.white)
                    .background(
                        LinearGradient(colors: [Brand.metro, Brand.teal], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    )
            }
        } else {
            let options = RouteOptions(requireStepFree: message.routeRequireStepFree ?? false,
                                       includeBusCorridor: message.routeIncludeBusCorridor ?? false)
            VStack(alignment: .leading, spacing: Space.s) {
                HStack(spacing: 6) {
                    Image(systemName: message.source == "local" ? "checkmark.shield.fill" : "sparkles")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Brand.teal)
                    Text(message.source == "local" ? app.t("Guía verificada", "Verified guide") : "Movilízate RD IA")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Brand.subtle)
                    Spacer()
                }

                MarkdownText(text: PendingNote.humanized(message.text, lang: app.lang))

                if let ids = message.routeStationIds, ids.count == 2,
                   let r = TransitEngine.route(from: ids[0], to: ids[1], options: options, in: app.red) {
                    Button { app.showOnMap(r) } label: {
                        HStack(spacing: Space.s) {
                            Image(systemName: "map.fill")
                                .foregroundStyle(.tint)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(r.origin.officialName) → \(r.destination.officialName)")
                                    .font(.subheadline.bold()).lineLimit(1)
                                Text("\(r.farePrefix + Money.rd(r.fareDOP)) · ~\(r.totalMinutes) min · \(r.linesUsed.joined(separator: " → "))")
                                    .font(.caption).foregroundStyle(Brand.subtle).lineLimit(1)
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
                HStack(spacing: Space.s) {
                    sourceLabel
                    Spacer()
                    if canRetry, let prompt = retryPrompt {
                        Button { onRetry(prompt) } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.secondary.opacity(0.12), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(app.t("Reintentar con Gemini", "Retry with Gemini"))
                    }
                    Button {
                        UIPasteboard.general.string = message.text
                        app.showToast(app.t("Respuesta copiada", "Answer copied"))
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.secondary.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(app.t("Copiar respuesta", "Copy answer"))
                    Button { Task { await speaker.toggle(message.text, id: message.id.uuidString, lang: app.lang, allowCloud: app.aiCloudConsent) } } label: {
                        Image(systemName: isSpeakingThis ? "stop.circle.fill" : "speaker.wave.2.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(isSpeakingThis ? Brand.danger : .primary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.secondary.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(app.t("Escuchar respuesta", "Listen to answer"))
                }
            }
            .padding(Space.m)
            .surface()
            .padding(.trailing, Space.m)
        }
    }
}
