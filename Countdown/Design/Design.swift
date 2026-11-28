import SwiftUI
import UIKit

enum SectionTone: Equatable {
    case countdown, countUp, lens, calculator
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
                  blue: Double(hex & 255) / 255)
    }
}

struct DesignPalette {
    let dark: Bool
    let tone: SectionTone
    let automatic: Bool

    var background: Color { Color(hex: dark ? 0x101218 : 0xF5F6F9) }
    var surface: Color { Color(hex: dark ? 0x191E28 : 0xFFFFFF) }
    var ink: Color { Color(hex: dark ? 0xF1F3F8 : 0x17202F) }
    var divider: Color { ink.opacity(dark ? 0.17 : 0.09) }

    var accent: Color {
        guard automatic else { return Color(hex: dark ? 0xA9B0FE : 0x4546A3) }
        switch tone {
        case .countdown: return Color(hex: dark ? 0xADB3FF : 0x4749B0)
        case .countUp: return Color(hex: dark ? 0x72DFBD : 0x006E60)
        case .lens: return Color(hex: dark ? 0xFFC191 : 0x944828)
        case .calculator: return Color(hex: dark ? 0xA3C9F5 : 0x2D5E88)
        }
    }

    func cover(_ color: EventColor = .inherited) -> [Color] {
        let choice: EventColor
        if color != .inherited {
            choice = color
        } else if !automatic {
            choice = .iris
        } else {
            choice = switch tone {
            case .countdown: .iris
            case .countUp: .sea
            case .lens: .dusk
            case .calculator: .slate
            }
        }
        let values: (UInt32, UInt32, UInt32) = switch choice {
        case .inherited, .iris: (0x11162E, 0x28264D, 0x444183)
        case .sea: (0x0C2225, 0x173837, 0x21665E)
        case .dusk: (0x261C24, 0x503330, 0x804931)
        case .rose: (0x301A30, 0x50314D, 0x784765)
        case .slate: (0x122133, 0x243C56, 0x365982)
        }
        return [Color(hex: values.0), Color(hex: values.1), Color(hex: values.2)]
    }
}

struct CanvasBackground: View {
    let palette: DesignPalette

    var body: some View {
        ZStack(alignment: .topTrailing) {
            palette.background
            RadialGradient(colors: [palette.accent.opacity(palette.dark ? 0.19 : 0.12), .clear],
                           center: .topTrailing, startRadius: 0, endRadius: 390)
        }
        .ignoresSafeArea()
    }
}

struct SurfaceCard: ViewModifier {
    let palette: DesignPalette
    var radius = 20.0

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(palette.surface, in: shape)
            .overlay { shape.strokeBorder(palette.divider, lineWidth: 1).allowsHitTesting(false) }
            .shadow(color: .black.opacity(palette.dark ? 0 : 0.045), radius: 14, y: 5)
    }
}

struct CoverSurface<Content: View>: View {
    let palette: DesignPalette
    var color: EventColor = .inherited
    var photo: String?
    var vault: ImageVault?
    @ViewBuilder var content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)
        content()
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                GeometryReader { proxy in
                    ZStack(alignment: .topTrailing) {
                        LinearGradient(colors: palette.cover(color), startPoint: .bottomLeading, endPoint: .topTrailing)
                        OrbitLines()
                            .stroke(.white.opacity(0.11), lineWidth: 0.8)
                            .frame(width: proxy.size.width, height: proxy.size.height)
                        if let photo, let vault {
                            PhotoView(id: photo, vault: vault, pixels: 1_120) { Color.clear }
                                .frame(width: proxy.size.width, height: proxy.size.height)
                                .overlay {
                                    LinearGradient(stops: [.init(color: .black.opacity(0.56), location: 0),
                                                           .init(color: .black.opacity(0.67), location: 0.60),
                                                           .init(color: .black.opacity(0.88), location: 1)],
                                                   startPoint: .top, endPoint: .bottom)
                                }
                        }
                    }
                    .accessibilityHidden(true)
                }
            }
            .foregroundStyle(.white)
            .clipShape(shape)
            .overlay { shape.strokeBorder(.white.opacity(0.13), lineWidth: 1).allowsHitTesting(false) }
            .shadow(color: .black.opacity(palette.dark ? 0.28 : 0.16), radius: 16, y: 8)
    }
}

private struct OrbitLines: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.maxX * 0.95, y: rect.height * 0.1)
        for radius in [63.0, 89.0, 115.0, 141.0, 167.0] as [CGFloat] {
            path.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
        }
        return path
    }
}

struct PressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.79 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

struct GlassAction: View {
    let icon: String
    let label: String
    let accent: Color
    var prominent = false
    let action: () -> Void
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: prominent ? 23 : 18, weight: .semibold))
                .frame(width: prominent ? 58 : 49, height: prominent ? 58 : 49)
                .foregroundStyle(accent)
                .modifier(GlassActionSurface(accent: accent, prominent: prominent, opaque: reduceTransparency))
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }
}

private struct GlassActionSurface: ViewModifier {
    let accent: Color
    let prominent: Bool
    let opaque: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if opaque {
            content.background(Color(uiColor: .secondarySystemBackground), in: Circle())
        } else {
            content.glassEffect(.regular.tint(prominent ? accent.opacity(0.22) : .clear).interactive(), in: .circle)
        }
    }
}

struct PhotoView<Fallback: View>: View {
    let id: String
    let vault: ImageVault
    let pixels: Int
    @ViewBuilder var fallback: () -> Fallback
    @State private var photo: UIImage?
    @State private var loadedID: String?

    var body: some View {
        GeometryReader { geometry in
            if loadedID == id, let photo {
                Image(uiImage: photo)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
            } else {
                fallback()
                    .frame(width: geometry.size.width, height: geometry.size.height)
            }
        }
        .task(id: id) {
            let bytes = await vault.imageData(id: id, pixels: pixels)
            guard !Task.isCancelled else { return }
            photo = bytes.flatMap { UIImage(data: $0) }
            loadedID = id
        }
    }
}

struct BuiltInIcon: Identifiable {
    let id: String
    let symbol: String
    let label: String

    static let all = [
        Self(id: "work", symbol: "briefcase", label: "工作"),
        Self(id: "commute", symbol: "tram", label: "通勤"),
        Self(id: "home", symbol: "house", label: "住宅"),
        Self(id: "transport", symbol: "car", label: "交通"),
        Self(id: "vacation", symbol: "sun.horizon", label: "度假"),
        Self(id: "birthday", symbol: "birthday.cake", label: "生日"),
        Self(id: "holiday", symbol: "sparkles", label: "节日"),
        Self(id: "school", symbol: "graduationcap", label: "学校"),
        Self(id: "money", symbol: "dollarsign.circle", label: "金钱"),
        Self(id: "love", symbol: "heart", label: "爱心"),
        Self(id: "star", symbol: "star", label: "星星"),
        Self(id: "flag", symbol: "flag", label: "旗帜"),
        Self(id: "clock", symbol: "clock", label: "时钟"),
        Self(id: "calendar", symbol: "calendar", label: "日历"),
        Self(id: "flight", symbol: "airplane", label: "航班")
    ]

    static func symbol(for id: String) -> String { all.first { $0.id == id }?.symbol ?? "calendar" }
}

struct EventBadge: View {
    let icon: EventIcon
    let vault: ImageVault
    let tint: Color
    var size: CGFloat = 44

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.30).fill(tint.opacity(0.13))
            switch icon {
            case .symbol(let key):
                Image(systemName: BuiltInIcon.symbol(for: key))
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(tint)
            case .emoji(let text):
                Text(text.isEmpty ? " " : text)
                    .font(.system(size: size * 0.52))
                    .lineLimit(1)
                    .minimumScaleFactor(0.45)
            case .photo(let id):
                PhotoView(id: id, vault: vault, pixels: 220) {
                    Image(systemName: "calendar").foregroundStyle(tint)
                }
                .clipShape(RoundedRectangle(cornerRadius: size * 0.30))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct EmptyPanel: View {
    let symbol: String
    let title: String
    let text: String
    let accent: Color
    let actionTitle: String
    let action: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: symbol)
                .font(.system(size: 31, weight: .regular))
                .foregroundStyle(accent)
                .frame(width: 72, height: 72)
                .background(accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 24))
                .accessibilityHidden(true)
            Text(title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Text(text).font(.subheadline).foregroundStyle(.secondary)
            Button(actionTitle, action: action)
                .buttonStyle(.glassProminent)
                .tint(accent)
                .controlSize(.large)
                .padding(.top, 3)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
        .padding(.vertical, 46)
        .frame(maxWidth: .infinity)
    }
}

struct RingScale: View {
    let fraction: Double
    let cycle: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            DialMarks().stroke(.white.opacity(0.34), lineWidth: 1)
            Circle().strokeBorder(.white.opacity(0.19), lineWidth: 10).padding(15)
            Circle()
                .trim(from: 0, to: CGFloat(max(0, min(1, fraction))))
                .stroke(AngularGradient(colors: [Color(hex: 0xB1BBFF), .white, Color(hex: 0xD3E3FF)],
                                        center: .center, startAngle: .degrees(0), endAngle: .degrees(360)),
                        style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(19)
                .id(cycle)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.34), value: fraction)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("周期进度")
        .accessibilityValue(TimeText.percentage(fraction))
    }
}

private struct DialMarks: Shape {
    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2 - 1
        var path = Path()
        for step in 0..<60 {
            let angle = Double(step) * .pi / 30 - .pi / 2
            let inset = step.isMultiple(of: 5) ? 8.0 : 4.0
            let dx = cos(angle), dy = sin(angle)
            path.move(to: CGPoint(x: center.x + radius * dx, y: center.y + radius * dy))
            path.addLine(to: CGPoint(x: center.x + (radius - inset) * dx, y: center.y + (radius - inset) * dy))
        }
        return path
    }
}
