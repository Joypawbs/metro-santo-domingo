import Foundation

/// Actualiza los datos sin publicar la app. Lee servicio.json y red.json de la rama main del
/// repositorio (raw de GitHub). Una copia descargada solo se usa si es más nueva que la empaquetada
/// y pasa la validación. Si no hay red o el archivo falla, sigue la última copia buena guardada,
/// y si no hay ninguna, la empaquetada.
/// - servicio.json (horarios, intervalos, tarifas, avisos) se aplica en el momento.
/// - red.json (estaciones y rutas) se aplica en el siguiente arranque: el motor de rutas no cambia
///   de red a mitad de un viaje.
@MainActor
enum ServiceSync {
    enum RefreshResult: Equatable { case updated, upToDate, failed, skipped }

    static let base = "https://raw.githubusercontent.com/Joypawbs/metro-santo-domingo/main/ios/MetroSD/Resources/"
    static let serviceURL = URL(string: base + "servicio.json")!
    static let networkURL = URL(string: base + "red.json")!
    /// No se vuelve a consultar antes de este tiempo (al volver a la app, por ejemplo)
    static let minInterval: TimeInterval = 15 * 60

    private static var lastCheck: Date?

    private nonisolated static var folder: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("datos", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    private nonisolated static var serviceFile: URL { folder.appendingPathComponent("servicio.json") }
    private nonisolated static var networkFile: URL { folder.appendingPathComponent("red.json") }

    // MARK: Arranque

    /// La red más nueva que sea válida: la guardada (descargada antes) o la empaquetada
    nonisolated static func initialNetwork(bundled: TransitNetwork = .bundled) -> TransitNetwork {
        guard let data = try? Data(contentsOf: networkFile),
              let cached = try? JSONDecoder().decode(TransitNetwork.self, from: data),
              accepts(network: cached, over: bundled) else { return bundled }
        return cached
    }

    nonisolated static func initialService(for red: TransitNetwork, bundled: ServiceData = .bundled) -> ServiceData {
        guard let data = try? Data(contentsOf: serviceFile), let cached = ServiceData.decode(data),
              accepts(service: cached, over: bundled, red: red) else { return bundled }
        return cached
    }

    // MARK: Reglas (las prueban los tests)

    nonisolated static func accepts(service new: ServiceData, over current: ServiceData, red: TransitNetwork) -> Bool {
        new.isUsable(with: red) && new.isNewer(than: current)
    }

    nonisolated static func accepts(network new: TransitNetwork, over current: TransitNetwork) -> Bool {
        let lineIds = Set(new.lines.map(\.id))
        return new.stations.count >= 40
            && new.stations.allSatisfy { lineIds.contains($0.lineId) }
            && new.fareRules.metroSingle.amountDOP > 0
            && new.fareRules.busSingle.amountDOP > 0
            && new.lastVerifiedDate > current.lastVerifiedDate
    }

    // MARK: Descarga

    @discardableResult
    static func refresh(_ app: AppState, force: Bool = false) async -> RefreshResult {
        if !force, let last = lastCheck, Date().timeIntervalSince(last) < minInterval { return .skipped }

        var anyNetworkResponse = false
        var updatedAny = false

        if let data = await fetch(serviceURL) {
            anyNetworkResponse = true
            if let remote = ServiceData.decode(data),
               accepts(service: remote, over: app.service, red: app.red) {
                try? data.write(to: serviceFile, options: .atomic)
                Motion.run { app.service = remote }
                updatedAny = true
            }
        }

        if let data = await fetch(networkURL) {
            anyNetworkResponse = true
            if let remote = try? JSONDecoder().decode(TransitNetwork.self, from: data),
               accepts(network: remote, over: app.red) {
                try? data.write(to: networkFile, options: .atomic)
                app.networkUpdateReady = true
                updatedAny = true
            }
        }

        guard anyNetworkResponse else { return .failed }
        lastCheck = Date()
        app.serviceCheckedAt = lastCheck
        return updatedAny ? .updated : .upToDate
    }

    private static func fetch(_ url: URL) async -> Data? {
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let result = try? await URLSession.shared.data(for: req),
              (result.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return result.0
    }
}
