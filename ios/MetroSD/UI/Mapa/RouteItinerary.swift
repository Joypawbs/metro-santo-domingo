import SwiftUI

/// Tramos de una ruta planificada, para leerla en el mapa. Sale de route.segments: no hay posición
/// de trenes ni horarios de paso, solo el orden del viaje.
struct RouteLeg: Hashable {
    let lineId: String
    let from: Station
    let to: Station
    let stops: Int
}

enum PinRole { case origin, destination, transfer }

extension TransitRoute {
    /// Tramos seguidos por la misma línea, sin los pasillos de trasbordo
    var legs: [RouteLeg] {
        var out: [RouteLeg] = []
        for seg in segments where !seg.isTransfer {
            if let last = out.last, last.lineId == seg.lineId {
                out[out.count - 1] = RouteLeg(lineId: last.lineId, from: last.from, to: seg.to, stops: last.stops + 1)
            } else {
                out.append(RouteLeg(lineId: seg.lineId, from: seg.from, to: seg.to, stops: 1))
            }
        }
        return out
    }

    func role(of station: Station) -> PinRole? {
        if station.id == origin.id { return .origin }
        if station.id == destination.id { return .destination }
        if segments.contains(where: { $0.isTransfer && ($0.from.id == station.id || $0.to.id == station.id) }) { return .transfer }
        return nil
    }
}

/// Panel del itinerario en el mapa: tramos, primer tramo destacado y la aclaración de que es un plan
struct RouteItineraryPanel: View {
    let route: TransitRoute
    let onClose: () -> Void
    @EnvironmentObject private var app: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(route.origin.officialName) → \(route.destination.officialName)")
                        .font(.subheadline.bold()).lineLimit(2)
                    Text("\(Money.rd(route.fareDOP)) · ~\(route.totalMinutes) min · \(route.orderedStations.count) \(app.t("paradas", "stops"))")
                        .font(.caption).foregroundStyle(Brand.subtle)
                }
                Spacer(minLength: 0)
                Button(action: onClose) { Image(systemName: "xmark") }
                    .adaptiveGlassButton()
                    .accessibilityLabel(app.t("Quitar ruta del mapa", "Clear route from map"))
            }
            // Siguiente tramo = el primero del plan (sin ubicación en vivo no se sabe más)
            if let first = route.legs.first {
                HStack(spacing: Space.xs) {
                    Text(app.t("Primero", "First")).font(.caption.weight(.semibold)).foregroundStyle(Brand.subtle)
                    LineBadge(lineId: first.lineId)
                    Text(app.t("hasta \(first.to.officialName) · \(first.stops) parada(s)", "to \(first.to.officialName) · \(first.stops) stop(s)"))
                        .font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.85)
                }
                .accessibilityElement(children: .combine)
            }
            if route.legs.count > 1 {
                ScrollView(.horizontal) {
                    HStack(spacing: Space.xs) {
                        ForEach(Array(route.legs.dropFirst().enumerated()), id: \.offset) { _, leg in
                            Image(systemName: "arrow.triangle.swap").font(.caption2).foregroundStyle(Brand.subtle)
                            LineBadge(lineId: leg.lineId)
                            Text(leg.to.officialName).font(.caption).lineLimit(1)
                        }
                    }
                    .padding(.trailing, Space.l)
                }
                .scrollIndicators(.hidden)
                .chipRowFade()
                .accessibilityLabel(app.t("Luego: ", "Then: ") + route.legs.dropFirst()
                    .map { "\($0.lineId) \(app.t("hasta", "to")) \($0.to.officialName)" }.joined(separator: ", "))
            }
            Label(app.t("Planificado · no es posición en vivo · red verificada el \(app.red.lastVerifiedDate)",
                        "Planned · not live positions · network verified \(app.red.lastVerifiedDate)"),
                  systemImage: "calendar.badge.clock")
                .font(.caption2).foregroundStyle(Brand.subtle)
        }
        .padding(Space.m)
        .adaptiveGlass(.regular, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
    }
}

/// Etiqueta bajo el pin de origen, destino o trasbordo
struct PinRoleTag: View {
    let role: PinRole
    @EnvironmentObject private var app: AppState

    var body: some View {
        let (text, color): (String, Color) = switch role {
        // Tonos oscuros: texto blanco legible (4.5:1 o más)
        case .origin: (app.t("Origen", "Start"), Color(hex: "#1B7A3A"))
        case .destination: (app.t("Destino", "End"), Color(hex: "#B3261E"))
        case .transfer: (app.t("Cambio", "Transfer"), Color(hex: "#9A4A00"))
        }
        Text(text)
            .font(.caption2.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.gradient, in: Capsule())
    }
}
