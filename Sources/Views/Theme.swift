import AppKit
import SwiftUI

/// Text and controls sit on glass, so neutrals are white at reduced opacity and pick up the backdrop.
let subdued = Color.white.opacity(0.78)
let hairline = Color.white.opacity(0.14)
let well = Color.white.opacity(0.09)
let ink = Color(hex: 0x15161C)
let warning = Color(hex: 0xFFA08F)

@MainActor var accent: Color { ThemeStore.shared.palette.accent }

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

struct Palette: Equatable {
    /// Nine mesh colours, row by row. Kept dark enough for white text.
    let mesh: [Color]
    let accent: Color

    init(_ mesh: [UInt32], accent: UInt32) {
        self.mesh = mesh.map { Color(hex: $0) }
        self.accent = Color(hex: accent)
    }

    /// Builds a backdrop from one chosen colour. Brightness is capped so white text stays readable.
    init(custom rgb: UInt32) {
        let source = NSColor(srgbRed: CGFloat(rgb >> 16 & 0xFF) / 255, green: CGFloat(rgb >> 8 & 0xFF) / 255,
                             blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
        let hue = Double(source.hueComponent)
        let saturation = min(0.72, Double(source.saturationComponent))
        func shade(_ shift: Double, _ brightness: Double) -> Color {
            let turned = (hue + shift).truncatingRemainder(dividingBy: 1)
            return Color(hue: turned < 0 ? turned + 1 : turned, saturation: saturation, brightness: brightness)
        }
        mesh = [shade(-0.04, 0.13), shade(-0.02, 0.24), shade(0.03, 0.36),
                shade(-0.03, 0.19), shade(0, 0.38), shade(0.06, 0.50),
                shade(-0.05, 0.11), shade(0, 0.25), shade(0.05, 0.38)]
        accent = Color(hue: hue, saturation: min(0.26, saturation * 0.4), brightness: 1)
    }
}

enum Backdrop: String, CaseIterable, Identifiable {
    case daylight, night, dusk, mist, sea, graphite, wine, custom
    var id: String { rawValue }

    var title: String {
        switch self {
        case .daylight: L("隨時間")
        case .night: L("夜航")
        case .dusk: L("暮色")
        case .mist: L("晨霧")
        case .sea: L("深海")
        case .graphite: L("石墨")
        case .wine: L("酒紅")
        case .custom: L("自訂")
        }
    }

    static func at(hour: Int) -> Backdrop {
        switch hour {
        case 5..<10: .mist
        case 10..<16: .sea
        case 16..<19: .dusk
        default: .night
        }
    }

    func palette(hour: Int, custom: UInt32) -> Palette {
        switch self {
        case .daylight: Self.at(hour: hour).palette(hour: hour, custom: custom)
        case .night: Palette([0x0B1026, 0x141B3C, 0x1E2350, 0x1A2148, 0x33306B, 0x4A3A78, 0x0E1430, 0x2A2A5C, 0x5A4470], accent: 0xCFD2FF)
        case .dusk: Palette([0x1C1B3A, 0x3B2A55, 0x6B3A5E, 0x2A2550, 0x7A4460, 0x8F4C48, 0x1A1838, 0x4A3058, 0x7A444C], accent: 0xFFD6C4)
        case .mist: Palette([0x24344F, 0x3E506F, 0x66677F, 0x31425F, 0x5F6B86, 0x75646C, 0x202E44, 0x475570, 0x645C6A], accent: 0xFFE2D2)
        case .sea: Palette([0x071C2E, 0x0D3552, 0x165074, 0x0B2A46, 0x1C547C, 0x3A7396, 0x06172A, 0x12405F, 0x255F86], accent: 0xC6E4FF)
        case .graphite: Palette([0x17181C, 0x2A2C33, 0x3C3F49, 0x202229, 0x41454F, 0x5A5E69, 0x14151A, 0x2C2F37, 0x474B56], accent: 0xE6E9F2)
        case .wine: Palette([0x230A18, 0x4A1430, 0x742440, 0x33102A, 0x6A2040, 0x8E3C48, 0x1C0814, 0x45142C, 0x6A2A3C], accent: 0xFFCDD5)
        case .custom: Palette(custom: custom)
        }
    }
}

@MainActor
final class ThemeStore: ObservableObject {
    static let shared = ThemeStore()
    @Published private(set) var backdrop: Backdrop
    @Published private(set) var custom: UInt32
    @Published private(set) var hour = Calendar.current.component(.hour, from: Date())

    private init() {
        let defaults = UserDefaults.standard
        backdrop = Backdrop(rawValue: defaults.string(forKey: "daydeck.backdrop") ?? "") ?? .daylight
        custom = (defaults.object(forKey: "daydeck.backdrop.custom") as? Int).map { UInt32(clamping: $0) } ?? 0x3F5FA8
    }

    var palette: Palette { backdrop.palette(hour: hour, custom: custom) }

    func select(_ value: Backdrop) {
        backdrop = value
        UserDefaults.standard.set(value.rawValue, forKey: "daydeck.backdrop")
    }

    func setCustom(_ color: Color) {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
        func byte(_ value: CGFloat) -> UInt32 { UInt32((min(1, max(0, value)) * 255).rounded()) }
        custom = byte(rgb.redComponent) << 16 | byte(rgb.greenComponent) << 8 | byte(rgb.blueComponent)
        UserDefaults.standard.set(Int(custom), forKey: "daydeck.backdrop.custom")
        select(.custom)
    }

    func tick(_ date: Date) {
        let now = Calendar.current.component(.hour, from: date)
        if hour != now { hour = now }
    }
}

struct BackdropView: View {
    let palette: Palette

    var body: some View {
        MeshGradient(width: 3, height: 3,
                     points: [[0, 0], [0.55, 0], [1, 0], [0, 0.45], [0.62, 0.4], [1, 0.55], [0, 1], [0.4, 1], [1, 1]],
                     colors: palette.mesh)
    }
}

struct AppearancePicker: View {
    @AppStorage("daydeck.idle.minutes") private var idleMinutes = 3
    @ObservedObject private var theme = ThemeStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("背景").font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(70), spacing: 10), count: 4), spacing: 10) {
                ForEach(Backdrop.allCases) { option in
                    let selected = theme.backdrop == option
                    Button { theme.select(option) } label: {
                        VStack(spacing: 5) {
                            BackdropView(palette: option.palette(hour: theme.hour, custom: theme.custom))
                                .frame(width: 70, height: 42)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 10)
                                        .strokeBorder(.white.opacity(selected ? 0.95 : 0.2), lineWidth: selected ? 2 : 1)
                                }
                                .overlay {
                                    if option == .daylight {
                                        Image(systemName: "clock").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                                    }
                                }
                            Text(option.title).font(.system(size: 11, weight: selected ? .semibold : .regular))
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            ColorPicker("自訂顏色", selection: Binding(get: { Color(hex: theme.custom) }, set: theme.setCustom), supportsOpacity: false)
                .font(.callout)
            Picker("閒置時放大時鐘", selection: $idleMinutes) {
                Text("關閉").tag(0)
                Text("1 分鐘後").tag(1)
                Text("3 分鐘後").tag(3)
                Text("10 分鐘後").tag(10)
            }
            .font(.callout)
            Text("「隨時間」會在清晨、白天、傍晚和夜晚換色。").font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
    }
}

/// Lets neighbouring glass shapes share one sampling pass without merging into each other.
struct GlassGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: 0) { content }
        } else {
            content
        }
    }
}

struct GlassSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    var interactive = false

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.glassEffect(.regular.interactive(interactive), in: shape)
        } else {
            content
                .background(.white.opacity(0.11), in: shape)
                .overlay {
                    shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.38), .white.opacity(0.08)],
                                                      startPoint: .topLeading, endPoint: .bottomTrailing))
                        .allowsHitTesting(false)
                }
        }
    }
}
