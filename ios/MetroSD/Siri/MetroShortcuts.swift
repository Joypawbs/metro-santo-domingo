import AppIntents

/// Frases de Siri. El español es el idioma base del proyecto; las de inglés están en
/// en.lproj/AppShortcuts.strings (una por cada frase de aquí, con la misma clave).
struct MetroShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: SITWindowIntent(), phrases: [
            "¿Cuánto me queda de la ventana SIT en \(.applicationName)?",
            "¿Cuánto tiempo me queda en \(.applicationName)?",
            "Ventana SIT en \(.applicationName)",
        ])
        AppShortcut(intent: StartSITWindowIntent(), phrases: [
            "Inicia mi ventana SIT en \(.applicationName)",
            "Iniciar ventana de 90 minutos en \(.applicationName)",
            "Empezar tarifa integrada en \(.applicationName)",
        ])
        AppShortcut(intent: RouteToPlaceIntent(), phrases: [
            "¿Cómo llego a \(\.$destination) con \(.applicationName)?",
            "Cómo llegar a \(\.$destination) en \(.applicationName)",
            "Ruta a \(\.$destination) en \(.applicationName)",
            "¿Cómo llego con \(.applicationName)?",
            "Planear una ruta en \(.applicationName)",
        ])
        AppShortcut(intent: LastTrainIntent(), phrases: [
            "¿Cuándo sale el último tren de \(\.$station) en \(.applicationName)?",
            "Último tren desde \(\.$station) en \(.applicationName)",
            "¿A qué hora sale el último tren en \(.applicationName)?",
            "Último tren en \(.applicationName)",
        ])
        AppShortcut(intent: TripFareIntent(), phrases: [
            "¿Cuánto cuesta ir a \(\.$destination) en \(.applicationName)?",
            "Tarifa a \(\.$destination) en \(.applicationName)",
            "¿Cuánto cuesta el pasaje en \(.applicationName)?",
            "Tarifa del viaje en \(.applicationName)",
        ])
    }
}
