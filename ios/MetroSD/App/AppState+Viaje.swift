import Foundation

/// Ayudas del viaje en la mano que usan varias pestañas (Mapa y Ruta)
extension AppState {
    /// Estación más cercana a la ubicación actual (devuelve también las coordenadas para no pedir GPS dos veces).
    func nearestToMeWithLocation() async -> (nearest: NearestStation, coordinates: Coordinates)? {
        guard let loc = await LocationProvider.shared.current() else {
            showToast(t("Activa la ubicación para buscar la estación más cercana",
                        "Turn on location to find the nearest station"))
            return nil
        }
        guard let near = TransitEngine.nearestStation(lat: loc.coordinate.latitude, lng: loc.coordinate.longitude,
                                                      in: red, onlyStepFree: requireStepFree) else {
            return nil
        }
        return (near, Coordinates(lat: loc.coordinate.latitude, lng: loc.coordinate.longitude))
    }

    /// Estación más cercana a la ubicación actual. Sin ubicación avisa con un mensaje corto y devuelve nil.
    func nearestToMe() async -> NearestStation? {
        await nearestToMeWithLocation()?.nearest
    }

    /// Actualiza la estación actual del viaje en curso según la cercanía GPS
    func syncActiveTripWithLocation() async {
        guard let trip = activeTrip else { return }
        let location = await LocationProvider.shared.current()
        guard !Task.isCancelled else { return }
        applyTripLocation(location.map { Coordinates(lat: $0.coordinate.latitude, lng: $0.coordinate.longitude) },
                          requestedFor: trip)
    }

    func applyTripLocation(_ location: Coordinates?, requestedFor snapshot: ActiveTrip) {
        // Una respuesta tardía no debe reabrir un viaje ni deshacer un avance manual.
        guard var trip = activeTrip, trip == snapshot else { return }
        guard let loc = location else {
            showToast(t("Activa la ubicación para ubicarte en la ruta",
                        "Turn on location to locate yourself on the route"))
            return
        }
        let stations = trip.route.orderedStations
        var bestIdx = trip.currentIndex
        // En un transbordo dos andenes pueden compartir coordenadas. En empate conserva el actual.
        let current = trip.currentStation.coordinates
        var bestDist = TransitEngine.haversineMeters(loc.lat, loc.lng, current.lat, current.lng)
        for (i, st) in stations.enumerated() {
            let d = TransitEngine.haversineMeters(loc.lat, loc.lng, st.coordinates.lat, st.coordinates.lng)
            if d < bestDist { bestDist = d; bestIdx = i }
        }
        if bestDist <= 1500 {
            trip.currentIndex = bestIdx
            activeTrip = trip
            showToast(t("Ubicado cerca de \(trip.currentStation.officialName)",
                        "Located near \(trip.currentStation.officialName)"))
        } else {
            showToast(t("Estás a más de 1.5 km de la ruta (\(bestDist) m)",
                        "You're over 1.5 km from the route (\(bestDist) m)"))
        }
    }
}
