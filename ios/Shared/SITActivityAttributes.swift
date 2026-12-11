#if canImport(ActivityKit)
import ActivityKit
import Foundation

/// Live Activity de la ventana SIT (pantalla bloqueada y Dynamic Island). La inicia y la termina
/// la app (AppState.startWindow / resetWindow); el widget solo la dibuja.
@available(iOS 16.1, *)
struct SITWindowAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var window: SITWindowInfo
        /// La app la actualiza al cruzar los 15 y 5 minutos mientras está abierta; el reloj corre solo
        var stage: SITStage
    }

    /// "es" o "en"
    var lang: String
}
#endif
