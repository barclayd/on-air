import SwiftUI

/// On Air setup: red glow → travelling blue line → rising tick.
/// After the intro, the same shape reacts to the real dictation cycle.
/// The view pauses its timeline when idle or when Reduce Motion is enabled.
public enum SetupCompletionRenderer {
    public static func progress(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let x = min(1, max(0, (t - a) / (b - a)))
        return x * x * (3 - 2 * x)
    }

    public static func draw(in context: inout GraphicsContext, size: CGSize, time t: Double, liveFrame: GlowFrame) {
        let width = size.width, height = size.height
        let live = t >= 5.6
        let reduced = liveFrame.reducedMotion
        let intensity = GlowIntensity(live ? liveFrame.intensity : GlowIntensity.defaultValue)
        let heat = live ? liveFrame.presence * (1 - liveFrame.processing) * liveFrame.opacity : 0
        let wave = live ? liveFrame.wavePresence * liveFrame.opacity : 0
        let clock = live ? (reduced ? 0 : liveFrame.time) : t
        let mix = live ? (heat + wave > 0.001 ? wave / (heat + wave) : 1) : progress(t, 1.9, 2.7)
        let alpha = live ? max(heat * 0.85 * intensity.brightness, wave * 0.45) : progress(t, 0.3, 0.9) * (1 - progress(t, 2.6, 3.5))
        let syllable = pow(max(0, sin(t * 8.5 + 2 * sin(t * 1.7))), 0.6)
        let dynamics = 0.55 + 0.45 * sin(t * 1.9 + sin(t * 0.7) * 3)
        let level = live ? (reduced ? 0 : liveFrame.level) : min(1, syllable * dynamics * 0.9) * (1 - progress(t, 1.7, 2)) * progress(t, 0.5, 0.9)
        let center = live ? 0.5 : 0.5 + 0.3 * sin(max(0, t - 1.9) * 1.8) * (1 - progress(t, 3.3, 4))
        if alpha > 0.003 {
            let pulse = 0.5 + 0.5 * sin(clock * 1.7)
            let h = ((0.16 + level * 0.18) * intensity.height * (1 - mix) + 0.09 * mix) * height * (0.94 + 0.08 * pulse * (1 - mix))
            let strength = alpha * (0.7 + 0.3 * pulse) * (0.8 + 0.2 * level)
            let color = Color(red: (240 - 170 * mix) / 255, green: (40 + 100 * mix) / 255, blue: (34 + 221 * mix) / 255)
            let warm = Color(red: (255 - 125 * mix) / 255, green: (104 + 76 * mix) / 255, blue: (72 + 183 * mix) / 255)
            var path = Path()
            path.move(to: CGPoint(x: 0, y: height))
            for i in 0...40 {
                let u = Double(i) / 40
                let hump = exp(-pow(u - 0.5, 2) / 0.09)
                let variation = sin(u * 6 + clock * 1.3) * 0.6 + sin(u * 11 - clock * 2.1) * 0.4
                let red = h * (0.55 + 0.45 * hump) + h * 0.16 * (0.3 + level) * variation * intensity.movement
                let envelope = exp(-pow((u - center) / 0.2, 2))
                path.addLine(to: CGPoint(x: u * width, y: height - (red * (1 - mix) + h * (0.6 + 0.9 * envelope) * mix)))
            }
            path.addLine(to: CGPoint(x: width, y: height)); path.closeSubpath()
            var glow = context
            glow.addFilter(.blur(radius: 40))
            let gradient = Gradient(stops: [.init(color: warm.opacity(0.7 * strength), location: 0),
                .init(color: color.opacity(0.42 * strength), location: 0.3),
                .init(color: color.opacity(0.12 * strength), location: 0.7), .init(color: .clear, location: 1)])
            glow.fill(path, with: .linearGradient(gradient, startPoint: CGPoint(x: 0, y: height), endPoint: CGPoint(x: 0, y: height - h * 2.2)))
            glow.fill(Path(CGRect(x: 0, y: height - 8, width: width, height: 8)), with: .color(warm.opacity(0.45 * strength)))
        }
        let lineAlpha = progress(t, 2.2, 2.8)
        guard lineAlpha >= 0.01 else { return }
        let move = progress(t, 3.3, 4.3)
        let activeWave = reduced ? 0 : wave
        let morph = progress(t, 4.25, 4.95) * (1 - activeWave)
        let yCenter = 52 + (height - 52) * 0.42 - 40
        let y = height * 0.94 + (yCenter - height * 0.94) * move
        let introSpan = width + (64 - width) * move
        let span = introSpan + (210 - introSpan) * activeWave
        let waveCenter = width * center
        let lineCenter = waveCenter + (width / 2 - waveCenter) * move
        let amplitude = 14 * (1 - move) + 13 * activeWave
        let introSpread = 0.18 * width * (1 - 0.7 * move)
        let spread = introSpread + (62 - introSpread) * activeWave
        let tick = [CGPoint(x: width / 2 - 27, y: yCenter + 1), CGPoint(x: width / 2 - 9, y: yCenter + 19), CGPoint(x: width / 2 + 27, y: yCenter - 19)]
        let first = hypot(18.0, 18.0), second = hypot(36.0, 38.0)
        var line = Path()
        for i in 0..<140 {
            let u = Double(i) / 139
            let x = lineCenter + (u - 0.5) * span
            let envelope = exp(-pow((x - waveCenter) / spread, 2))
            let waveY = y + envelope * amplitude * (sin(x * 0.032 - clock * 9) * 0.7 + sin(x * 0.032 * 1.7 - clock * 12) * 0.3)
            let distance = u * (first + second)
            let segment = distance <= first ? 0 : 1
            let f = distance <= first ? distance / first : (distance - first) / second
            let tx = tick[segment].x + (tick[segment + 1].x - tick[segment].x) * f
            let ty = tick[segment].y + (tick[segment + 1].y - tick[segment].y) * f
            let point = CGPoint(x: x + (tx - x) * morph, y: waveY + (ty - waveY) * morph)
            if i == 0 { line.move(to: point) } else { line.addLine(to: point) }
        }
        let opacity = (0.12 + 0.88 * move) * lineAlpha
        let position = center + (0.5 - center) * move
        let blue = Color(red: 190 / 255, green: 215 / 255, blue: 1)
        let light = Color(red: 225 / 255, green: 238 / 255, blue: 1)
        let gradient = Gradient(stops: [.init(color: blue.opacity(opacity), location: 0),
            .init(color: blue.opacity(opacity), location: max(0, position - 0.28)),
            .init(color: light.opacity(0.95 * lineAlpha), location: position),
            .init(color: blue.opacity(opacity), location: min(1, position + 0.28)), .init(color: blue.opacity(opacity), location: 1)])
        let stroke = Color(red: (225 + 30 * heat) / 255, green: (238 - 128 * heat) / 255, blue: (255 - 165 * heat) / 255)
        let shadow = Color(red: (90 + 165 * heat) / 255, green: (150 - 76 * heat) / 255, blue: (255 - 197 * heat) / 255)
        let pulse = reduced ? 0 : 0.5 + 0.5 * sin(clock * 3.2)
        let blur = 12 + 10 * morph + heat * (8 + (14 * pulse + 22 * level) * intensity.movement)
        context.addFilter(.shadow(color: shadow.opacity(0.9 * lineAlpha), radius: blur))
        let shading: GraphicsContext.Shading = move > 0.98 ? .color(stroke.opacity(lineAlpha)) : .linearGradient(gradient, startPoint: .zero, endPoint: CGPoint(x: width, y: 0))
        context.stroke(line, with: shading, style: StrokeStyle(lineWidth: 1.6 + 1.6 * morph + heat * (0.5 + 1.4 * level), lineCap: .round, lineJoin: .round))
    }
}
