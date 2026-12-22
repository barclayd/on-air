import SwiftUI

/// The Mac's warm surfaces and signal red, with brighter small text for the phone.
enum AirStyle {
    static let background = Color(red: 29/255, green: 28/255, blue: 27/255)
    static let card = Color(red: 22/255, green: 21/255, blue: 20/255)
    static let text = Color(red: 236/255, green: 233/255, blue: 229/255)
    static let secondary = Color(red: 177/255, green: 172/255, blue: 166/255)
    static let red = Color(red: 1, green: 74/255, blue: 58/255)
    static let coral = Color(red: 1, green: 126/255, blue: 108/255)
    static let stroke = Color.white.opacity(0.09)
}

extension View {
    func airCard() -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return background(AirStyle.card, in: shape).overlay(shape.strokeBorder(AirStyle.stroke))
    }

    func airCaption() -> some View {
        font(.footnote).foregroundStyle(AirStyle.secondary)
            .fixedSize(horizontal: false, vertical: true).lineSpacing(2)
    }
}

struct AirButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    var compact = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(compact ? .subheadline.weight(.semibold) : .body.weight(.semibold))
            .padding(.horizontal, compact ? 17 : 24)
            .frame(maxWidth: compact ? nil : .infinity, minHeight: compact ? 44 : 54)
            .foregroundStyle(enabled ? AirStyle.card : AirStyle.secondary)
            .background(enabled ? AirStyle.text : AirStyle.stroke, in: Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed && !reducedMotion ? 0.98 : 1)
            .animation(reducedMotion ? nil : .snappy(duration: 0.18), value: configuration.isPressed)
    }
}

struct AirIcon: View {
    let symbol: String
    var active = true

    var body: some View {
        Image(systemName: symbol)
            .font(.body.weight(.medium))
            .foregroundStyle(active ? AirStyle.coral : AirStyle.secondary)
            .frame(width: 38, height: 38)
            .background(active ? AirStyle.red.opacity(0.14) : .white.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct AirBrand: View {
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @State private var pulse = false
    @ScaledMetric(relativeTo: .largeTitle) private var dot = 14.0
    var body: some View {
        HStack(spacing: 12) {
            Circle().fill(AirStyle.red)
                .frame(width: dot, height: dot)
                .shadow(color: AirStyle.red.opacity(pulse ? 0.85 : 0.4), radius: pulse ? 14 : 5)
                .opacity(pulse ? 1 : 0.88)
                .animation(reducedMotion ? nil : .easeInOut(duration: 1.6).repeatForever(autoreverses: true),
                           value: pulse)
                .onAppear { pulse = !reducedMotion }
                .onChange(of: reducedMotion) { _, reduced in pulse = !reduced }
                .accessibilityHidden(true)
            Text("On Air").font(.largeTitle.weight(.semibold)).tracking(-0.85)
        }
        .accessibilityAddTraits(.isHeader)
    }
}

struct GlobeKey: View {
    var body: some View {
        Image(systemName: "globe")
            .font(.system(size: 23, weight: .medium))
            .frame(width: 52, height: 50)
            .background(AirStyle.background, in: RoundedRectangle(cornerRadius: 11))
            .padding(3)
            .background(Color(red: 217/255, green: 214/255, blue: 207/255), in: RoundedRectangle(cornerRadius: 14))
            .shadow(color: .black.opacity(0.5), radius: 7, y: 5)
            .accessibilityHidden(true)
    }
}

/// Scroll only when the keyboard, Dynamic Type or a short display needs it.
struct AirPage<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                content()
                    .frame(maxWidth: 460)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 20)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
    }
}
