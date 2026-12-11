import SwiftUI
import WidgetKit

/// Capa de la galería de widgets para las capturas del CI (-galeria inicio | bloqueo | isla).
/// El simulador no deja agregar widgets ni bloquear la pantalla por línea de comandos: la galería
/// dibuja las mismas vistas de la extensión (ios/Shared) con los datos reales de la app.
struct WidgetGalleryOverlay: View {
    var body: some View {
        #if DEBUG
        if let kind = LaunchArgs().value("-galeria") { WidgetGalleryView(kind: kind) }
        #endif
    }
}

#if DEBUG
private struct WidgetGalleryView: View {
    @EnvironmentObject private var app: AppState
    let kind: String

    var body: some View {
        let snapshot = app.widgetSnapshot()
        ZStack {
            LinearGradient(colors: [Color(hex: "#0B166F"), Color(hex: "#244098"), Color(hex: "#B3262F")],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
            switch kind {
            case "bloqueo": LockScreenGallery(snapshot: snapshot)
            case "isla": IslandGallery(snapshot: snapshot)
            default: HomeScreenGallery(snapshot: snapshot)
            }
        }
        .environment(\.colorScheme, kind == "inicio" ? (app.theme.scheme ?? .light) : .dark)
    }
}

private struct GalleryCaption: View {
    let text: String
    var body: some View {
        Text(text).font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Tarjeta del tamaño de un widget de iPhone de 6,3" (pequeño 170 pt, mediano 364 × 170 pt)
private struct HomeWidget<Content: View>: View {
    var width: CGFloat = 170
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(16)
            .frame(width: width, height: 170)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
    }
}

private struct HomeScreenGallery: View {
    let snapshot: WidgetSnapshot
    var body: some View {
        let now = Date()
        VStack(spacing: 14) {
            GalleryCaption(text: "Widgets · pantalla de inicio")
            HStack(spacing: 22) {
                HomeWidget { FavoriteRouteWidgetView(snapshot: snapshot, family: .systemSmall) }
                HomeWidget { SITWindowWidgetView(snapshot: snapshot, date: now, family: .systemSmall) }
            }
            HomeWidget(width: 362) { FavoriteRouteWidgetView(snapshot: snapshot, family: .systemMedium) }
            HStack(spacing: 22) {
                HomeWidget { LastTrainWidgetView(snapshot: snapshot, date: now, family: .systemSmall) }
                HomeWidget { LastTrainWidgetView(snapshot: snapshot, date: Self.lateNight(now), family: .systemSmall) }
            }
            GalleryCaption(text: "Último tren ahora y a la 1:00 AM (cerrado)")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    /// 1:00 AM de Santo Domingo del día siguiente: muestra el estado "cerrado"
    static func lateNight(_ now: Date) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = BuiltInHours.timeZone
        let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) ?? now
        return tomorrow.addingTimeInterval(3600)
    }
}

private struct LockScreenGallery: View {
    let snapshot: WidgetSnapshot
    var body: some View {
        let now = Date()
        VStack(spacing: 12) {
            VStack(spacing: 0) {
                LastTrainWidgetView(snapshot: snapshot, date: now, family: .accessoryInline)
                    .font(.subheadline.weight(.semibold))
                // Como el reloj de la pantalla bloqueada: hora y minutos, sin a. m. / p. m.
                Text(Self.lockClock.string(from: now)).font(.system(size: 84, weight: .bold, design: .rounded))
            }
            .foregroundStyle(.white)
            HStack(spacing: 10) {
                accessory(width: 160) { SITWindowWidgetView(snapshot: snapshot, date: now, family: .accessoryRectangular) }
                accessory(width: 72) { SITWindowWidgetView(snapshot: snapshot, date: now, family: .accessoryCircular) }
                accessory(width: 72) { LastTrainWidgetView(snapshot: snapshot, date: now, family: .accessoryCircular) }
            }
            HStack(spacing: 10) {
                accessory(width: 160) { FavoriteRouteWidgetView(snapshot: snapshot, family: .accessoryRectangular) }
                accessory(width: 160) { LastTrainWidgetView(snapshot: snapshot, date: now, family: .accessoryRectangular) }
            }
            Spacer(minLength: 0)
            GalleryCaption(text: "Live Activity · ventana SIT en la pantalla bloqueada")
            if let w = snapshot.window {
                SITLiveActivityView(window: w, stage: w.stage(at: now), lang: snapshot.lang)
                    .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            } else {
                Text("Sin ventana SIT activa (usa -ventana)").foregroundStyle(.white)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 20)
        .padding(.bottom, 12)
    }

    private static let lockClock: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "h:mm"
        return f
    }()

    private func accessory<C: View>(width: CGFloat, @ViewBuilder _ content: () -> C) -> some View {
        content()
            .foregroundStyle(.white)
            .padding(6)
            .frame(width: width, height: 72)
            .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: width > 80 ? 14 : 36, style: .continuous))
    }
}

private struct IslandGallery: View {
    let snapshot: WidgetSnapshot
    var body: some View {
        let now = Date()
        let base = snapshot.window ?? WidgetSnapshot.preview(now: now).window!
        // La misma ventana en tres momentos: normal, aviso de 15 min y aviso de 5 min
        let stages: [(String, SITWindowInfo)] = [
            ("Normal", base),
            ("Aviso 15 min", shifted(base, remaining: 12 * 60 + 30, now: now)),
            ("Aviso 5 min", shifted(base, remaining: 3 * 60 + 10, now: now)),
        ]
        VStack(spacing: 14) {
            GalleryCaption(text: "Dynamic Island · expandida")
            expanded(base, stage: base.stage(at: now))
            GalleryCaption(text: "Dynamic Island · compacta (avisos de 15 y 5 min)")
            ForEach(Array(stages.enumerated()), id: \.offset) { _, item in
                HStack {
                    compact(item.1, stage: item.1.stage(at: now))
                    Text(item.0).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
                }
            }
            GalleryCaption(text: "Dynamic Island · mínima (con otra actividad)")
            HStack(spacing: 8) {
                Capsule().fill(.black).frame(width: 150, height: 37)
                SITIsland.Minimal(window: base, stage: base.stage(at: now))
                    .frame(width: 37, height: 37)
                    .background(.black, in: Circle())
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private func shifted(_ w: SITWindowInfo, remaining: Int, now: Date) -> SITWindowInfo {
        var copy = w
        copy.startedAt = now.addingTimeInterval(Double(remaining - w.windowMinutes * 60))
        copy.transfersUsed = max(w.transfersUsed, 2)
        return copy
    }

    private func compact(_ w: SITWindowInfo, stage: SITStage) -> some View {
        HStack(spacing: 0) {
            SITIsland.CompactLeading(stage: stage).padding(.leading, 14)
            Spacer(minLength: 110)
            SITIsland.CompactTrailing(window: w, stage: stage).padding(.trailing, 14)
        }
        .frame(width: 250, height: 37)
        .background(.black, in: Capsule())
    }

    private func expanded(_ w: SITWindowInfo, stage: SITStage) -> some View {
        VStack(spacing: 10) {
            HStack(alignment: .top) {
                SITIsland.ExpandedLeading(window: w, stage: stage, lang: snapshot.lang)
                Spacer()
                SITIsland.ExpandedTrailing(window: w, stage: stage)
            }
            SITIsland.ExpandedBottom(window: w, stage: stage, lang: snapshot.lang)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .frame(width: 370)
        .background(.black, in: RoundedRectangle(cornerRadius: 44, style: .continuous))
    }
}
#endif
