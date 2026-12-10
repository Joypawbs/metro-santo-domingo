import Foundation

/// Ayudas del viaje en la mano que usan varias pestañas (Mapa y Ruta)
extension AppState {
    /// Estación más cercana a la ubicación actual. Sin ubicación avisa con un mensaje corto y devuelve nil.
    func nearestToMe() async -> NearestStation? {
        guard let loc = await LocationProvider.shared.current() else {
            showToast(t("Activa la ubicación para buscar la estación más cercana",
                        "Turn on location to find the nearest station"))
            return nil
        }
        return TransitEngine.nearestStation(lat: loc.coordinate.latitude, lng: loc.coordinate.longitude,
                                            in: red, onlyStepFree: requireStepFree)
    }
}
