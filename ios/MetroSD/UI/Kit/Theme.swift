import SwiftUI
import UIKit

// Identidad visual en un solo lugar. Mismos escalones que BravoVa (movimiento, esquinas,
// espacios y superficies). Regla de Liquid Glass: el contenido va en superficies; el vidrio es
// para lo que flota encima (controles, chips, barra de pestañas, accesorios).

enum Motion {
    // Los muelles con nombre (.snappy, .smooth, .bouncy) son de iOS 17; antes, el muelle equivalente
    static let snappy: Animation = {
        if #available(iOS 17, *) { return .snappy(duration: 0.28, extraBounce: 0.04) }
        return .spring(response: 0.28, dampingFraction: 0.86)
    }()
    static let smooth: Animation = {
        if #available(iOS 17, *) { return .smooth(duration: 0.42) }
        return .spring(response: 0.42, dampingFraction: 1)
    }()
    static let bouncy: Animation = {
        if #available(iOS 17, *) { return .bouncy(duration: 0.5, extraBounce: 0.12) }
        return .spring(response: 0.5, dampingFraction: 0.62)
    }()
    static let fade = Animation.easeOut(duration: 0.2)

    @MainActor
    static func run(_ animation: Animation = smooth, _ body: () -> Void) {
        withAnimation(UIAccessibility.isReduceMotionEnabled ? fade : animation, body)
    }
}

enum Radius {
    static let small: CGFloat = 18
    static let card: CGFloat = 24
    static let panel: CGFloat = 30
}

enum Space {
    static let xs: CGFloat = 6
    static let s: CGFloat = 10
    static let m: CGFloat = 16
    static let l: CGFloat = 20
    static let xl: CGFloat = 28
    static let section: CGFloat = 36
    static let gutter: CGFloat = 20
    static let group: CGFloat = 24
    static let control: CGFloat = 12
}

/// Paleta de marca de Movilízate RD
enum Brand {
    /// Azul océano principal de Movilízate RD
    static let metro = Color(hex: "#08599E")
    /// Turquesa complementario del emblema Movilízate RD
    static let teal = Color(hex: "#0D9488")
    /// Colores de referencia de autobuses integrados
    static let sit = Color(hex: "#0284C7")
    static let omsa = Color(hex: "#15803D")
    /// Extremos del degradado del Teleférico
    static let telefericoRed = Color(hex: "#EB1B25")
    static let telefericoBlue = Color(hex: "#244098")
    static let teleferico = LinearGradient(colors: [telefericoRed, telefericoBlue], startPoint: .leading, endPoint: .trailing)
    static let ok = Color.green
    static let warn = Color.orange
    static let danger = Color.red
    /// Texto secundario legible sobre vidrio: 4.5:1 o más en claro (#5C5C63 sobre blanco ≈ 6.8:1)
    /// y en oscuro (#B4B4BB sobre negro ≈ 10:1). El .secondary del sistema queda cerca de 3.4:1.
    static let subtle = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.706, green: 0.706, blue: 0.733, alpha: 1)
        : UIColor(red: 0.361, green: 0.361, blue: 0.388, alpha: 1) })

    /// Texto oscuro sobre fondos claros (ej. amarillo L2C #F59E0B) para cumplir WCAG AA (≥ 4.5:1)
    static func badgeForeground(forHex hex: String) -> Color {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let v = UInt64(s, radix: 16) ?? 0x64748B
        func lin(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let r = lin(Double((v >> 16) & 0xFF) / 255)
        let g = lin(Double((v >> 8) & 0xFF) / 255)
        let b = lin(Double(v & 0xFF) / 255)
        let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
        // Elige el mayor contraste entre negro (L + .05)/.05 y blanco 1.05/(L + .05).
        return (lum + 0.05) / 0.05 >= 1.05 / (lum + 0.05) ? .black : .white
    }
}

extension Color {
    init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let v = UInt64(s, radix: 16) ?? 0x64748B
        self.init(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255, opacity: 1)
    }
}

/// Montos en pesos dominicanos: RD$1,500 (y RD$35.50 si hay centavos)
enum Money {
    private static func formatter(_ decimals: Int) -> NumberFormatter {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = ","
        f.decimalSeparator = "."
        f.minimumFractionDigits = decimals
        f.maximumFractionDigits = decimals
        return f
    }
    private static let whole = formatter(0)
    private static let cents = formatter(2)

    static func rd(_ value: Double) -> String {
        let f = value.rounded() == value ? whole : cents
        let sign = value < 0 ? "−" : ""
        return sign + "RD$" + (f.string(from: NSNumber(value: abs(value))) ?? "\(abs(value))")
    }
    static func rd(_ value: Int) -> String { rd(Double(value)) }
}

extension View {
    /// Las superficies de lectura se distinguen del fondo agrupado sin simular vidrio.
    func surface(_ radius: CGFloat = Radius.card, tint: Color? = nil) -> some View {
        modifier(Surface(radius: radius, tint: tint))
    }

    /// Botón que se hunde un poco al tocarlo (tarjetas y filas)
    func pressable() -> some View { buttonStyle(PressableStyle()) }

    /// Garantiza tamaño táctil mínimo accesible de Apple HIG (44×44 pt)
    func minTouchTarget() -> some View { frame(minWidth: 44, minHeight: 44) }
}

private struct Surface: ViewModifier {
    let radius: CGFloat
    let tint: Color?
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                shape.fill(Color(.secondarySystemGroupedBackground))
                    .overlay { if let tint { shape.fill(tint.opacity(0.06)) } }
            }
            .overlay {
                shape.strokeBorder(Color.primary.opacity(contrast == .increased ? 0.34 : 0.055),
                                   lineWidth: contrast == .increased ? 1.25 : 0.5)
                    .allowsHitTesting(false)
            }
    }
}

struct PressableStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduce

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduce ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(Motion.snappy, value: configuration.isPressed)
    }
}

/// El título y el subtítulo comparten el margen de las filas.
struct SectionHeader<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    var color: Color = .primary
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.title3.bold()).foregroundStyle(color)
                if let subtitle {
                    Text(subtitle).font(.subheadline).foregroundStyle(Brand.subtle)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            trailing()
        }
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(_ title: String, subtitle: String? = nil, color: Color = .primary) {
        self.init(title: title, subtitle: subtitle, color: color) { EmptyView() }
    }
}

/// Un solo formato de hora en la app: "2:00 PM", como los horarios de cierre oficiales.
/// El dominio guarda la hora como "14:00" (lo fijan las pruebas de paridad con la web);
/// aquí solo se cambia cómo se muestra.
enum Clock {
    static func display(_ raw: String) -> String {
        let parts = raw.split(separator: ":")
        guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1].prefix(2)),
              !raw.uppercased().contains("M") else { return raw } // ya viene con AM/PM
        let h12 = h % 12 == 0 ? 12 : h % 12
        return String(format: "%d:%02d %@", h12, m, h < 12 ? "AM" : "PM")
    }
}
