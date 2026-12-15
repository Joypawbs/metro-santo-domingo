import SwiftUI
import WidgetKit

@main
struct MetroSDWidgetBundle: WidgetBundle {
    var body: some Widget {
        FavoriteRouteWidget()
        SITWindowWidget()
        LastTrainWidget()
        if #available(iOS 16.1, *) {
            SITLiveActivity()
        }
        if #available(iOS 18.0, *) {
            SITWindowControl()
        }
    }
}

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

/// Lee lo que dejó la app en el App Group; las fechas de las entradas salen de WidgetTimeline
struct SnapshotProvider: TimelineProvider {
    let kind: String

    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: .now, snapshot: .preview())
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        let saved = WidgetSnapshot.load()
        completion(SnapshotEntry(date: .now, snapshot: context.isPreview ? (saved ?? .preview()) : saved))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let now = Date()
        let snapshot = WidgetSnapshot.load()
        let dates = WidgetTimeline.dates(kind: kind, snapshot: snapshot, now: now)
        completion(Timeline(entries: dates.map { SnapshotEntry(date: $0, snapshot: snapshot) },
                            policy: .after(WidgetTimeline.refresh(kind: kind, dates: dates, now: now))))
    }
}

/// Envuelve el contenido con el fondo que pide cada versión (containerBackground desde iOS 17)
private struct WidgetContainer<Content: View>: View {
    @Environment(\.widgetFamily) private var family
    @ViewBuilder var content: (WidgetFamily) -> Content

    var body: some View {
        let isAccessory = [WidgetFamily.accessoryCircular, .accessoryRectangular, .accessoryInline].contains(family)
        if #available(iOSApplicationExtension 17.0, *) {
            content(family).containerBackground(for: .widget) {
                if !isAccessory { Color(.systemBackground) }
            }
        } else {
            content(family).padding(isAccessory ? 0 : 16)
        }
    }
}

struct FavoriteRouteWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.favoriteRoute, provider: SnapshotProvider(kind: WidgetKind.favoriteRoute)) { entry in
            WidgetContainer { FavoriteRouteWidgetView(snapshot: entry.snapshot, family: $0) }
                .widgetURL(URL(string: "movilizaterd://ruta"))
        }
        .configurationDisplayName("Ruta favorita")
        .description("Tu ruta guardada con la tarifa oficial y el tiempo estimado.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

struct SITWindowWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.sitWindow, provider: SnapshotProvider(kind: WidgetKind.sitWindow)) { entry in
            WidgetContainer { SITWindowWidgetView(snapshot: entry.snapshot, date: entry.date, family: $0) }
                .widgetURL(URL(string: "movilizaterd://billetera"))
        }
        .configurationDisplayName("Ventana SIT")
        .description("Tiempo que queda de la tarifa integrada de 90 minutos.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct LastTrainWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.lastTrain, provider: SnapshotProvider(kind: WidgetKind.lastTrain)) { entry in
            let url = entry.snapshot?.station.flatMap { URL(string: "movilizaterd://estacion/\($0.id)") } ?? URL(string: "movilizaterd://mapa")
            WidgetContainer { LastTrainWidgetView(snapshot: entry.snapshot, date: entry.date, family: $0) }
                .widgetURL(url)
        }
        .configurationDisplayName("Último tren")
        .description("Hora del último tren desde tu estación (hora de Santo Domingo).")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

/// Control del Centro de Control y pantalla bloqueada (iOS 18+) para iniciar la ventana SIT al instante
@available(iOS 18.0, *)
struct SITWindowControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WidgetKind.sitControl) {
            ControlWidgetButton(action: LiveStartSITIntent()) {
                Label("Iniciar ventana SIT", systemImage: "timer")
            }
        }
        .displayName("Ventana SIT")
        .description("Inicia la ventana integrada de 90 minutos al pasar el torniquete.")
    }
}
