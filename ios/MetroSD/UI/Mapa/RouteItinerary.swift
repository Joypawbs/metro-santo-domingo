import SwiftUI

/// Tramos de una ruta planificada, para leerla en el mapa. Sale de route.segments: no hay posición
/// de trenes ni horarios de paso, solo el orden del viaje.
struct RouteLeg: Hashable {
    enum Kind: Hashable {
        /// En tren o góndola por una línea
        case ride
        /// Bus de corredor SIT/OMSA (p. ej. Expreso OMSA Los Alcarrizos ↔ Km 9)
        case bus(String)
        /// Cambio de línea a pie (gratuito o integrado)
        case transfer
    }
    let kind: Kind
    let lineId: String
    let from: Station
    let to: Station
    let stops: Int
}

enum PinRole { case origin, destination, transfer }

extension TransitRoute {
    /// Pasos del viaje en orden: tramos por la misma línea unidos, y cada transbordo (bus de corredor
    /// o cambio de línea) como paso propio, para que "Primero" sea el primer paso real
    var legs: [RouteLeg] {
        var out: [RouteLeg] = []
        for seg in segments {
            if seg.isTransfer {
                let kind: RouteLeg.Kind = seg.transferType == .busCorridor
                    ? .bus(seg.corridorName ?? "OMSA / SIT") : .transfer
                out.append(RouteLeg(kind: kind, lineId: seg.lineId, from: seg.from, to: seg.to, stops: 0))
            } else if let last = out.last, last.kind == .ride, last.lineId == seg.lineId {
                out[out.count - 1] = RouteLeg(kind: .ride, lineId: last.lineId, from: last.from, to: seg.to, stops: last.stops + 1)
            } else {
                out.append(RouteLeg(kind: .ride, lineId: seg.lineId, from: seg.from, to: seg.to, stops: 1))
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
                    LegLabel(leg: first, detailed: true)
                }
                .accessibilityElement(children: .combine)
            }
            if route.legs.count > 1 {
                ScrollView(.horizontal) {
                    HStack(spacing: Space.xs) {
                        ForEach(Array(route.legs.dropFirst().enumerated()), id: \.offset) { _, leg in
                            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(Brand.subtle)
                            LegLabel(leg: leg, detailed: false)
                        }
                    }
                    .padding(.trailing, Space.l)
                }
                .scrollIndicators(.hidden)
                .chipRowFade()
                .accessibilityLabel(app.t("Luego: ", "Then: ") + route.legs.dropFirst()
                    .map { LegLabel.spoken($0, lang: app.lang) }.joined(separator: ", "))
            }
            FareBreakdownLine(breakdown: FareCalculator.breakdown(for: route, fares: app.service.fares))
            Label(app.t("Planificado · no es posición en vivo · datos del \(DataFreshness.display(app.service.verifiedAt, lang: .es))",
                        "Planned · not live positions · data from \(DataFreshness.display(app.service.verifiedAt, lang: .en))"),
                  systemImage: "calendar.badge.clock")
                .font(.caption2).foregroundStyle(app.dataIsStale ? Brand.warn : Brand.subtle)
        }
        .padding(Space.m)
        .adaptiveGlass(.regular, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
    }
}

/// Cómo se cobra el viaje: "RD$20 + RD$15 = tope RD$35 en 90 min" o "RD$20 · con Multi 10: RD$18.50"
struct FareBreakdownLine: View {
    let breakdown: FareBreakdown
    @EnvironmentObject private var app: AppState

    var body: some View {
        let f = app.service.fares
        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
            Image(systemName: breakdown.integrated ? "arrow.triangle.merge" : "tram.fill")
                .foregroundStyle(.tint)
            if breakdown.integrated {
                let parts = breakdown.items.map { Money.rd($0.amountDOP) }.joined(separator: " + ")
                Text(app.t("\(parts) = tope \(Money.rd(breakdown.totalDOP)) en \(f.integratedWindowMinutes) min, misma tarjeta recargable",
                           "\(parts) = \(Money.rd(breakdown.totalDOP)) cap within \(f.integratedWindowMinutes) min, same reloadable card"))
            } else if let m10 = breakdown.multi10PerTripDOP {
                Text(app.t("\(Money.rd(breakdown.totalDOP)) por viaje · transbordos internos gratis · con Multi 10: \(Money.rd(m10))",
                           "\(Money.rd(breakdown.totalDOP)) per ride · free internal transfers · with Multi 10: \(Money.rd(m10))"))
            }
        }
        .font(.caption)
        .foregroundStyle(Brand.subtle)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

/// Un paso del itinerario: línea, bus de corredor o cambio a pie
struct LegLabel: View {
    let leg: RouteLeg
    /// true en "Primero": paradas o nombre del cambio; false en la fila compacta
    let detailed: Bool
    @EnvironmentObject private var app: AppState

    var body: some View {
        HStack(spacing: Space.xs) {
            switch leg.kind {
            case .ride:
                LineBadge(lineId: leg.lineId)
                Text(detailed ? app.t("hasta \(leg.to.officialName) · \(leg.stops) parada(s)",
                                      "to \(leg.to.officialName) · \(leg.stops) stop(s)")
                              : leg.to.officialName)
            case .bus(let name):
                Image(systemName: "bus.fill").foregroundStyle(Brand.warn)
                Text(detailed ? app.t("\(name) hasta \(leg.to.officialName)", "\(name) to \(leg.to.officialName)")
                              : app.t("Bus a \(leg.to.officialName)", "Bus to \(leg.to.officialName)"))
            case .transfer:
                Image(systemName: "figure.walk").foregroundStyle(Brand.subtle)
                // Mismo nombre que en la pantalla Ruta (TransferCallout)
                Text(detailed ? TransferCallout.info(from: leg.from, to: leg.to, lang: app.lang).title
                              : app.t("Cambio a \(leg.lineId)", "Transfer to \(leg.lineId)"))
            }
        }
        .font(detailed ? .footnote.weight(.semibold) : .caption)
        .lineLimit(detailed ? 2 : 1)
        .minimumScaleFactor(0.85)
    }

    static func spoken(_ leg: RouteLeg, lang: Lang) -> String {
        switch leg.kind {
        case .ride: "\(leg.lineId) \(lang.pick("hasta", "to")) \(leg.to.officialName)"
        case .bus(let name): "\(name) \(lang.pick("hasta", "to")) \(leg.to.officialName)"
        case .transfer: TransferCallout.info(from: leg.from, to: leg.to, lang: lang).title
        }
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
