// Draws the app icon. Usage: Tools/make-icon.sh
import AppKit
import SwiftUI

func c(_ h: UInt32, _ a: Double = 1) -> Color { Color(.sRGB, red: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255, opacity: a) }

/// macOS icon grid: an 824-point body centred on a 1024 canvas.
struct Plate<Content: View>: View {
    let colors: [UInt32]; @ViewBuilder let content: Content
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 186, style: .continuous)
        ZStack {
            shape.fill(.black.opacity(0.35)).frame(width: 824, height: 824).blur(radius: 18).offset(y: 14)
            ZStack {
                MeshGradient(width: 3, height: 3, points: [[0,0],[0.5,0],[1,0],[0,0.5],[0.55,0.45],[1,0.5],[0,1],[0.5,1],[1,1]], colors: colors.map { c($0) })
                content
            }
            .frame(width: 824, height: 824).clipShape(shape)
            .overlay { shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.05), .white.opacity(0.18)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 4) }
        }
        .frame(width: 1024, height: 1024)
    }
}
struct Glass: View {
    var radius: CGFloat = 60; var fill: Double = 0.24; var tint: Color = .white
    var body: some View {
        let s = RoundedRectangle(cornerRadius: radius, style: .continuous)
        s.fill(LinearGradient(colors: [tint.opacity(fill + 0.16), tint.opacity(fill - 0.06)], startPoint: .top, endPoint: .bottom))
            .overlay { s.strokeBorder(LinearGradient(colors: [.white.opacity(0.9), .white.opacity(0.12), .white.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 5) }
            .shadow(color: .black.opacity(0.28), radius: 22, y: 14)
    }
}
func sun(_ d: CGFloat, _ a: UInt32 = 0xFFE9B8, _ b: UInt32 = 0xFF9A5A) -> some View {
    Circle().fill(RadialGradient(colors: [c(0xFFFFFF), c(a), c(b)], center: .init(x: 0.38, y: 0.3), startRadius: 0, endRadius: d * 0.72)).frame(width: d, height: d)
}

/// Day and deck: the sun rising behind a deck of glass cards.
struct DaydeckIcon: View { var body: some View { Plate(colors: [0x172554,0x2C3C86,0x5A58AE,0x3B4A98,0xA56A9E,0xF09A72,0xE07A66,0xFFB070,0xFFD08A]) {
    ZStack {
        Circle().fill(c(0xFFE7B0, 0.35)).frame(width: 640).blur(radius: 70).offset(y: -70)
        sun(350).offset(y: -130)
        Glass(radius: 58, fill: 0.20).frame(width: 400, height: 300).offset(y: 62)
        Glass(radius: 62, fill: 0.30).frame(width: 500, height: 310).offset(y: 128)
        ZStack { RoundedRectangle(cornerRadius: 68, style: .continuous).fill(LinearGradient(colors: [c(0xFFFFFF, 0.94), c(0xFFEBDD, 0.84)], startPoint: .top, endPoint: .bottom)).shadow(color: .black.opacity(0.25), radius: 24, y: 14)
            VStack(alignment: .leading, spacing: 34) { Capsule().fill(c(0x3A3A78)).frame(width: 250, height: 34); Capsule().fill(c(0x3A3A78, 0.38)).frame(width: 400, height: 30); Capsule().fill(c(0x3A3A78, 0.38)).frame(width: 320, height: 30) }.frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 70)
        }.frame(width: 600, height: 320).offset(y: 208)
    } } } }


@main @MainActor struct Main {
    static func main() {
        let folder = CommandLine.arguments[1]
        func draw(_ size: Int, _ name: String) {
            let renderer = ImageRenderer(content: DaydeckIcon())
            renderer.scale = CGFloat(size) / 1024
            let image = NSBitmapImageRep(cgImage: renderer.cgImage!)
            try! image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
        }
        for size in [16, 32, 128, 256, 512] {
            draw(size, "Daydeck.iconset/icon_\(size)x\(size)")
            draw(size * 2, "Daydeck.iconset/icon_\(size)x\(size)@2x")
        }
        draw(256, "icon")
    }
}
