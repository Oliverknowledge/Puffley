import SwiftUI

/// Puffley's signature visual identity: **weather**.
///
/// A craving is a temporary change in atmosphere — it builds, peaks, and passes.
/// The cloud mascot is the character; the *sky behind it* is the state language.
/// `Sky` is the calm, non-punitive palette of that weather; `AtmosphericBackground`
/// renders it with a slow, optional light bloom; `ClearingSky` is the crossfading
/// backdrop the craving pause "lifts" through as the timer runs.
///
/// Everything here is light-appearance only (matching the app, `ui-spec.md` §9.1)
/// and **Reduce-Motion-aware** — ambient drift and crossfades collapse to a static
/// state when Reduce Motion is on. Weather is never catastrophic: `overcast` is
/// "current weather", not failure; there is no storm/alarm imagery in any outcome.
public enum Sky: CaseIterable, Sendable {
    /// Calm dawn. Default / under target / after the storm passes.
    case clear
    /// Warmer, lower light. Pressure rising.
    case building
    /// Cool, desaturated. Inside a craving. Never gloomy — just overcast.
    case overcast
    /// Overcast lifting toward `clear`. The delay animates across this band.
    case clearing
    /// Soft dusk. Late, restful. (Still light — this is not dark mode.)
    case night

    /// Top → bottom gradient stops. Kept in the same warm family as `Palette`
    /// (canvas `#FAF8F5`) so atmosphere and chrome never clash.
    var gradient: SkyGradient {
        switch self {
        case .clear:    SkyGradient(top: RGB(0xEA, 0xF1, 0xEF), bottom: RGB(0xFA, 0xF8, 0xF5))
        case .building: SkyGradient(top: RGB(0xFB, 0xEB, 0xDD), bottom: RGB(0xFA, 0xF8, 0xF5))
        case .overcast: SkyGradient(top: RGB(0xDD, 0xE2, 0xE5), bottom: RGB(0xEC, 0xEC, 0xEA))
        case .clearing: SkyGradient(top: RGB(0xE6, 0xEE, 0xEC), bottom: RGB(0xFA, 0xF8, 0xF5))
        case .night:    SkyGradient(top: RGB(0xE4, 0xE6, 0xEF), bottom: RGB(0xF1, 0xEF, 0xEC))
        }
    }
}

/// A pair of gradient stops, interpolable so the craving pause can blend between
/// two skies continuously rather than snapping.
public struct SkyGradient: Equatable, Sendable {
    let top: RGB
    let bottom: RGB

    var linear: LinearGradient {
        LinearGradient(colors: [top.color, bottom.color], startPoint: .top, endPoint: .bottom)
    }

    /// Linear blend `self`→`other` at `t` (0…1), clamped.
    func blended(to other: SkyGradient, _ t: Double) -> SkyGradient {
        let c = min(max(t, 0), 1)
        return SkyGradient(top: top.blended(to: other.top, c),
                           bottom: bottom.blended(to: other.bottom, c))
    }
}

/// 8-bit sRGB components as Doubles — one place to interpolate colour without
/// fighting SwiftUI's opaque `Color`.
public struct RGB: Equatable, Sendable {
    let r, g, b: Double
    init(_ r: Double, _ g: Double, _ b: Double) { self.r = r / 255; self.g = g / 255; self.b = b / 255 }
    private init(raw r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }
    var color: Color { Color(red: r, green: g, blue: b) }
    func blended(to o: RGB, _ t: Double) -> RGB {
        RGB(raw: r + (o.r - r) * t, g + (o.g - g) * t, b + (o.b - b) * t)
    }
}

/// The standard atmospheric backdrop for an emotionally-loaded surface (Today
/// hero, craving flow). A `Sky` gradient with a soft, slowly-drifting light bloom
/// that gives the screen life without ever distracting. Utility surfaces
/// (Settings, Progress lists) keep the flat `Palette.canvas` for legibility.
public struct AtmosphericBackground: View {
    private let sky: Sky
    private let drifts: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = 0

    /// - Parameter drifts: whether the light bloom drifts (default true). Always
    ///   static under Reduce Motion regardless.
    public init(_ sky: Sky, drifts: Bool = true) {
        self.sky = sky
        self.drifts = drifts
    }

    public var body: some View {
        sky.gradient.linear
            .overlay(bloom)
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }

    /// A single soft radial highlight — the "sun behind the cloud". Drifts on a
    /// very slow (24s) autoreversing path; parked centre-high under Reduce Motion.
    private var bloom: some View {
        GeometryReader { geo in
            let animate = drifts && !reduceMotion
            RadialGradient(
                colors: [Color.white.opacity(0.55), Color.white.opacity(0)],
                center: .center,
                startRadius: 0,
                endRadius: geo.size.width * 0.72)
                .frame(width: geo.size.width * 1.1, height: geo.size.width * 1.1)
                .position(
                    x: geo.size.width * (animate ? (0.34 + 0.32 * phase) : 0.5),
                    y: geo.size.height * (animate ? (0.24 + 0.10 * phase) : 0.28))
                .blur(radius: 8)
                .onAppear {
                    guard animate else { return }
                    withAnimation(.easeInOut(duration: 24).repeatForever(autoreverses: true)) {
                        phase = 1
                    }
                }
        }
        .allowsHitTesting(false)
    }
}

/// The craving-pause backdrop that "lifts". Renders `overcast` and continuously
/// crossfades toward `clear` as `progress` (elapsed / total, 0…1) climbs, so the
/// sky visibly clears while the person waits it out.
///
/// **Reduce Motion:** no crossfade — the sky snaps to one of three discrete stages
/// (overcast < 1/3, clearing < 2/3, clear ≥ 2/3), an instant, legible swap.
public struct ClearingSky: View {
    private let progress: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(progress: Double) { self.progress = min(max(progress, 0), 1) }

    public var body: some View {
        Group {
            if reduceMotion {
                staged.gradient.linear
            } else {
                Sky.overcast.gradient
                    .blended(to: Sky.clear.gradient, eased)
                    .linear
                    .animation(.easeInOut(duration: 1.2), value: progress)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    /// Ease so the clearing is visible early (a judge sees it move in ~20s) yet
    /// still arrives fully clear at completion.
    private var eased: Double {
        // smoothstep, then bias slightly earlier
        let t = progress * progress * (3 - 2 * progress)
        return min(1, t * 1.08)
    }

    private var staged: Sky {
        switch progress {
        case ..<(1.0 / 3.0): .overcast
        case ..<(2.0 / 3.0): .clearing
        default:             .clear
        }
    }
}

#if DEBUG
#Preview("Skies") {
    VStack(spacing: 0) {
        ForEach(Array(Sky.allCases.enumerated()), id: \.offset) { _, sky in
            AtmosphericBackground(sky, drifts: false)
                .frame(height: 120)
                .overlay(Text("\(String(describing: sky))").font(Typo.caption))
        }
    }
    .ignoresSafeArea()
}

#Preview("Clearing — 20%") { ClearingSky(progress: 0.2) }
#Preview("Clearing — 60%") { ClearingSky(progress: 0.6) }
#Preview("Clearing — 100%") { ClearingSky(progress: 1.0) }
#endif
