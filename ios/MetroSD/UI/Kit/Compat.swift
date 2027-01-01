import SwiftUI
import UIKit

// Compatibilidad iOS 16 → 27. La app se escribe con el SDK 27 (Liquid Glass) pero se instala desde
// iOS 16 (iPhone 8 y X). Todo lo que pide una versión más nueva pasa por aquí, con su alternativa:
// así las pantallas no se llenan de `if #available`.

// MARK: Vidrio

/// Descripción del vidrio con la misma forma de escribirlo que `Glass` (.regular.tint(…).interactive()),
/// pero disponible en todas las versiones
struct GlassLook {
    var tint: Color?
    var isInteractive = false

    static let regular = GlassLook()
    func tint(_ color: Color) -> GlassLook { var g = self; g.tint = color; return g }
    func interactive() -> GlassLook { var g = self; g.isInteractive = true; return g }
}

extension View {
    /// Liquid Glass en iOS 26 o más; antes, material translúcido (o el color, si va teñido) con filo de luz
    @ViewBuilder
    func adaptiveGlass<S: Shape>(_ look: GlassLook = .regular, in shape: S) -> some View {
        if #available(iOS 26, *) {
            glassEffect(look.glass, in: shape)
        } else {
            background {
                if let tint = look.tint { shape.fill(tint) } else { shape.fill(.ultraThinMaterial) }
            }
            .overlay { shape.stroke(.white.opacity(0.28), lineWidth: 0.75).allowsHitTesting(false) }
            .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
        }
    }

    /// Botón de vidrio (.glass / .glassProminent) o, antes de iOS 26, su equivalente con borde
    @ViewBuilder
    func adaptiveGlassButton(prominent: Bool = false) -> some View {
        if #available(iOS 26, *) {
            if prominent { buttonStyle(.glassProminent) } else { buttonStyle(.glass) }
        } else {
            if prominent { buttonStyle(.borderedProminent).buttonBorderShape(.capsule) }
            else { buttonStyle(.bordered).buttonBorderShape(.capsule) }
        }
    }
}

@available(iOS 26, *)
private extension GlassLook {
    var glass: Glass {
        var g = Glass.regular
        if let tint { g = g.tint(tint) }
        if isInteractive { g = g.interactive() }
        return g
    }
}

/// Agrupa vidrios cercanos para que se fundan (GlassEffectContainer); antes de iOS 26 no hace nada
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat? = nil
    @ViewBuilder var content: Content

    var body: some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

// MARK: Comportamiento

extension View {
    /// onChange con el valor nuevo (la firma de dos parámetros es de iOS 17)
    @ViewBuilder
    func onChangeCompat<V: Equatable>(of value: V, perform: @escaping (V) -> Void) -> some View {
        if #available(iOS 17, *) {
            onChange(of: value) { _, new in perform(new) }
        } else {
            onChange(of: value, perform: perform)
        }
    }

    /// Ícono que late (symbolEffect es de iOS 17)
    @ViewBuilder
    func pulseCompat(_ active: Bool) -> some View {
        if #available(iOS 17, *) { symbolEffect(.pulse, isActive: active) } else { self }
    }

    /// Deja que el vidrio de los chips sobresalga del carrusel (iOS 17)
    @ViewBuilder
    func scrollClipDisabledCompat() -> some View {
        if #available(iOS 17, *) { scrollClipDisabled() } else { self }
    }

    /// Mapa usable detrás de la hoja a media altura (iOS 16.4)
    @ViewBuilder
    func backgroundInteractionCompat() -> some View {
        if #available(iOS 16.4, *) { presentationBackgroundInteraction(.enabled(upThrough: .medium)) } else { self }
    }

    /// Dígitos de ancho fijo (View.monospaced es de iOS 16.4)
    @ViewBuilder
    func monoCompat() -> some View {
        if #available(iOS 16.4, *) { monospaced() } else { monospacedDigit() }
    }

    /// La barra de pestañas se encoge al bajar (iOS 26)
    @ViewBuilder
    func tabBarMinimizeCompat() -> some View {
        if #available(iOS 26, *) { tabBarMinimizeBehavior(.onScrollDown) } else { self }
    }
}

/// Vibración de éxito o error (sensoryFeedback es de iOS 17; esto funciona en todas)
@MainActor
enum Haptics {
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func error() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
}

// MARK: Estados vacíos

/// ContentUnavailableView en iOS 17 o más; antes, la misma composición hecha a mano
struct EmptyStateView<LabelContent: View, Description: View, Actions: View>: View {
    @ViewBuilder var label: LabelContent
    @ViewBuilder var description: Description
    @ViewBuilder var actions: Actions

    var body: some View {
        if #available(iOS 17, *) {
            ContentUnavailableView { label } description: { description.foregroundStyle(Brand.subtle) } actions: { actions }
        } else {
            VStack(spacing: Space.s) {
                label.labelStyle(.iconOnly).font(.system(size: 44)).foregroundStyle(Brand.subtle)
                label.labelStyle(.titleOnly).font(.title2.bold())
                description.font(.subheadline).foregroundStyle(Brand.subtle).multilineTextAlignment(.center)
                actions.padding(.top, Space.xs)
            }
            .padding(Space.xl)
            .frame(maxWidth: .infinity)
        }
    }
}

extension EmptyStateView where LabelContent == Label<Text, Image>, Description == Text, Actions == EmptyView {
    init(_ title: String, systemImage: String, description: Text) {
        self.init { Label(title, systemImage: systemImage) } description: { description } actions: { EmptyView() }
    }
}

/// Se muestra como fila para mantener accesibles los filtros y el campo de búsqueda.
struct SearchEmptyView: View {
    let text: String
    let hasFilters: Bool
    let reset: () -> Void
    @EnvironmentObject private var app: AppState

    var body: some View {
        let term = text.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(spacing: Space.s) {
            Image(systemName: hasFilters ? "line.3.horizontal.decrease.circle" : "magnifyingglass")
                .font(.title).foregroundStyle(.tint).accessibilityHidden(true)
            Text(term.isEmpty ? app.t("Sin paradas con estos filtros", "No stops match these filters")
                              : app.t("Sin resultados para «\(term)»", "No results for “\(term)”"))
                .font(.headline).lineLimit(3)
            Text(hasFilters ? app.t("Quita los filtros para buscar en toda la red.", "Clear filters to search the entire network.")
                            : app.t("Prueba con otra estación, sector o línea.", "Try another station, district or line."))
                .font(.subheadline).foregroundStyle(Brand.subtle)
            Button(hasFilters ? app.t("Quitar filtros", "Clear filters") : app.t("Limpiar búsqueda", "Clear search"),
                   action: reset)
                .adaptiveGlassButton()
                .controlSize(.large)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.m)
    }
}

// MARK: - Espacio bajo las barras flotantes

/// Espacio de las barras flotantes. La "Ventana SIT" flotante de iOS 16–18 mide 40 + 8 de aire.
enum BottomBars {
    static let sitHeight: CGFloat = 48
    /// Aire extra al final de cada lista para que lo último no quede pegado a la barra
    static let breathing: CGFloat = Space.m

    /// Alto a reservar por la Ventana SIT. En iOS 26.1+ es accesorio de la barra y el sistema ya la
    /// descuenta; antes de iOS 26.1 flota encima (overlay) y hay que reservarla a mano.
    static func floatingSIT(active: Bool) -> CGFloat {
        if #available(iOS 26.1, *) { return 0 }
        return active ? sitHeight : 0
    }
}

/// Margen inferior para ScrollView y List dentro de las pestañas. El sistema ya aparta el
/// contenido de la barra de pestañas (y en iOS 26.1+ también de la Ventana SIT); esto suma la Ventana SIT
/// flotante de iOS 16–26.0 (cuando corre) y aire,
/// para que al final del desplazamiento nada quede detrás de las barras.
private struct TabBarClearance: ViewModifier {
    @EnvironmentObject private var app: AppState

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Color.clear
                    .frame(height: BottomBars.floatingSIT(active: app.timerStartedAt != nil) + BottomBars.breathing)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .modifier(ScrolledToEndForCI())
    }
}

/// Solo para las capturas del CI (-alFinal): abre la lista ya desplazada hasta el fondo
struct ScrolledToEndForCI: ViewModifier {
    #if DEBUG
    static let on = ProcessInfo.processInfo.arguments.contains("-alFinal")
    #else
    static let on = false
    #endif

    func body(content: Content) -> some View {
        if #available(iOS 17, *), Self.on { content.defaultScrollAnchor(.bottom) } else { content }
    }
}

extension View {
    func tabBarClearance() -> some View { modifier(TabBarClearance()) }

    /// Fila horizontal de chips: el borde derecho se desvanece para que se note que hay más,
    /// y el último chip tiene aire para salir del desvanecido al llegar al final.
    func chipRowFade(width: CGFloat = 28) -> some View {
        mask {
            HStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: width)
            }
        }
    }
}
