// HUDTheme.swift. "Ridge" theme: palettes (standard / night / high contrast), type, spacing, card, banner, motion.
// Values per docs/DESIGN.md sec. 3-5, 7, 9, 11. Shared views built on top live in HUDComponents.swift.
// Compiled into the app AND the widget extension: SwiftUI only.
import SwiftUI

/// Base (standard mode) tokens. Screens should prefer the environment `HUDPalette`, which applies night / high contrast.
enum HUDTheme {
    static let bg = Color(hex: 0x070B0E)
    static let surface = Color(hex: 0x10181D)
    static let surfaceTop = Color(hex: 0x131B20)
    static let surfaceBottom = Color(hex: 0x0D1418)
    static let surfaceHi = Color(hex: 0x1A252B)
    static let hairline = Color(hex: 0x2A383F)
    static let edgeLight = Color(hex: 0xFFFFFF, opacity: 0.14)
    static let dialCentre = Color(hex: 0x162229)
    static let dialEdge = Color(hex: 0x0A1013)
    static let segOff = Color(hex: 0x1D2A31)
    /// Unlit redline zone.
    static let redlineOff = Color(hex: 0x5A1A20)
    /// Live measurement.
    static let accent = Color(hex: 0x1FD6EA)
    static let accentHi = Color(hex: 0x8CF2FB)
    static let accentDim = Color(hex: 0x0B6F80)
    /// Sand: peak, target, average, past best, "approx.".
    static let reference = Color(hex: 0xDCC9A3)
    static let needle = Color(hex: 0xF6F1E7)
    static let ridgeHi = Color(hex: 0x2E7F8C)
    static let ridgeMid = Color(hex: 0x17505B)
    static let ridgeLo = Color(hex: 0x0C2A32)
    static let textPrimary = Color(hex: 0xF1F5F4)
    static let textSecondary = Color(hex: 0xA3B1B6)
    static let stale = Color(hex: 0x74848B)
    static let warn = Color(hex: 0xFFB020)
    static let crit = Color(hex: 0xFF3B47)
    /// Critical banner fill (white text).
    static let critFill = Color(hex: 0xB00F1E)
    static let onAccent = Color(hex: 0x04181C)
    static let onWarn = Color(hex: 0x1A1200)

    // Layout (DESIGN.md sec. 5).
    static let grid: CGFloat = 4
    static let marginPortrait: CGFloat = 16
    static let marginLandscape: CGFloat = 24
    static let gap: CGFloat = 12
    static let sectionGap: CGFloat = 24
    static let cardPadding: CGFloat = 14
    static let cardRadius: CGFloat = 20
    static let innerRadius: CGFloat = 12
    static let minTouch: CGFloat = 44

    // Stroke tokens.
    static let strokeMain: CGFloat = 10
    static let strokeMini: CGFloat = 6
    static let strokeStrip: CGFloat = 4
    static let segmentGap: Double = 1.5

    // Numeral sizes for `numeral(size:)`; pair with `.minimumScaleFactor`, or use `HUDValueText`.
    static let testSpeedSize: CGFloat = 96
    static let detailValueSize: CGFloat = 80
    static let cardValueSize: CGFloat = 34
    static let tileValueSize: CGFloat = 26

    static func heroSpeedSize(side: CGFloat, landscape: Bool) -> CGFloat {
        min(side * 0.24, landscape ? 104 : 88)
    }

    /// Wide semibold tabular digits for every value. Fixed size: numerals fit their geometry, not Dynamic Type.
    static func numeral(size: CGFloat) -> Font {
        .system(size: size, weight: .semibold).width(.expanded).monospacedDigit()
    }

    // Text fonts below follow Dynamic Type; the size in each comment is the default setting.
    /// 12 pt semibold label (sentence case, no tracking).
    static let labelFont = Font.system(.caption, weight: .semibold)
    /// 17 pt unit beside or under a value.
    static let unitFont = Font.system(.body, weight: .medium)
    /// 17 pt section title.
    static let sectionFont = Font.system(.headline)
    /// 11 pt chart axis text.
    static let axisFont = Font.system(.caption2).monospacedDigit()
    /// 13 pt mono: codes, console, PIDs only.
    static let consoleFont = Font.system(.footnote, design: .monospaced)

    /// Grid columns for a type size: `base`, then at most 2 (accessibility1), then 1 (accessibility3).
    static func columns(_ base: Int, for size: DynamicTypeSize) -> Int {
        if size >= .accessibility3 { return 1 }
        return size >= .accessibility1 ? min(base, 2) : base
    }
}

/// Resolved colors for the current display mode (standard / night / high contrast).
struct HUDPalette: Sendable, Equatable {
    var bg = HUDTheme.bg
    var surface = HUDTheme.surface
    var surfaceTop = HUDTheme.surfaceTop
    var surfaceBottom = HUDTheme.surfaceBottom
    var surfaceHi = HUDTheme.surfaceHi
    var hairline = HUDTheme.hairline
    var edgeLight = HUDTheme.edgeLight
    var dialCentre = HUDTheme.dialCentre
    var dialEdge = HUDTheme.dialEdge
    var segOff = HUDTheme.segOff
    var redlineOff = HUDTheme.redlineOff
    var accent = HUDTheme.accent
    var accentHi = HUDTheme.accentHi
    var accentDim = HUDTheme.accentDim
    var reference = HUDTheme.reference
    var needle = HUDTheme.needle
    var ridgeHi = HUDTheme.ridgeHi
    var ridgeMid = HUDTheme.ridgeMid
    var ridgeLo = HUDTheme.ridgeLo
    var textPrimary = HUDTheme.textPrimary
    var textSecondary = HUDTheme.textSecondary
    var stale = HUDTheme.stale
    var warn = HUDTheme.warn
    var crit = HUDTheme.crit
    var critFill = HUDTheme.critFill
    var onAccent = HUDTheme.onAccent
    var onWarn = HUDTheme.onWarn
    /// Kept for compatibility: the Ridge look has no glow, always false.
    var glow = false
    /// Translucent sector behind the hero needle. Standard mode only.
    var wake = true
    /// Added to arc stroke widths (high contrast: 2).
    var strokeBoost: CGFloat = 0
    /// High contrast: flat fills, ridge as outline only, no chart area.
    var isHighContrast = false
    /// Reduce Transparency or high contrast: use opaque `surfaceHi` + hairline instead of glass.
    var opaqueControls = false

    static let standard = HUDPalette()

    static let night: HUDPalette = {
        var p = HUDPalette()
        p.bg = Color(hex: 0x000000)
        p.surface = Color(hex: 0x0A0F12)
        p.surfaceTop = Color(hex: 0x0A0F12)
        p.surfaceBottom = Color(hex: 0x0A0F12)
        p.surfaceHi = Color(hex: 0x131A1E)
        p.hairline = Color(hex: 0x1D272C)
        p.edgeLight = Color(hex: 0xFFFFFF, opacity: 0.06)
        p.dialCentre = Color(hex: 0x0A0F12)
        p.dialEdge = Color(hex: 0x000000)
        p.segOff = Color(hex: 0x151E23)
        p.redlineOff = Color(hex: 0x40141A)
        p.accent = Color(hex: 0x17A3B2)
        p.accentHi = Color(hex: 0x3FBFCC)
        p.accentDim = Color(hex: 0x0A4F5B)
        p.reference = Color(hex: 0xA89A7D)
        p.needle = Color(hex: 0xC9C5BC)
        p.ridgeHi = Color(hex: 0x17444C)
        p.ridgeMid = Color(hex: 0x0E2E34)
        p.ridgeLo = Color(hex: 0x08191D)
        p.textPrimary = Color(hex: 0xB9C6C7)
        p.textSecondary = Color(hex: 0x86959A)
        p.stale = Color(hex: 0x5F6E74)
        p.wake = false
        return p
    }()

    static let highContrast: HUDPalette = {
        var p = HUDPalette()
        let black = Color(hex: 0x000000)
        p.bg = black
        p.surface = black
        p.surfaceTop = black
        p.surfaceBottom = black
        p.surfaceHi = Color(hex: 0x101416)
        p.hairline = Color(hex: 0x5C7078)
        p.edgeLight = Color(hex: 0x5C7078)
        p.dialCentre = black
        p.dialEdge = black
        p.segOff = Color(hex: 0x33454E)
        p.redlineOff = Color(hex: 0x7A2028)
        p.accent = Color(hex: 0x4DEBFF)
        p.accentHi = Color(hex: 0xA8F6FF)
        p.accentDim = Color(hex: 0x1591A3)
        p.reference = Color(hex: 0xF2E2BF)
        p.needle = Color(hex: 0xFFFFFF)
        p.ridgeHi = .clear
        p.ridgeMid = .clear
        p.ridgeLo = .clear
        p.textPrimary = Color(hex: 0xFFFFFF)
        p.textSecondary = Color(hex: 0xD5DEE1)
        p.stale = Color(hex: 0xA3B1B6)
        p.warn = Color(hex: 0xFFC24D)
        p.crit = Color(hex: 0xFF5560)
        p.wake = false
        p.strokeBoost = 2
        p.isHighContrast = true
        p.opaqueControls = true
        return p
    }()

    /// Night + high contrast together: high contrast, with the dimmer night accent.
    static func make(night: Bool, highContrast: Bool, reduceTransparency: Bool = false) -> HUDPalette {
        var p: HUDPalette = highContrast ? .highContrast : (night ? .night : .standard)
        if night && highContrast {
            p.accent = HUDPalette.night.accent
            p.accentHi = HUDPalette.night.accentHi
            p.accentDim = HUDPalette.night.accentDim
        }
        if reduceTransparency {
            p.wake = false
            p.opaqueControls = true
        }
        return p
    }

    /// Same palette without glow or wake (widget / Live Activity images).
    var withoutGlow: HUDPalette {
        var p = self
        p.glow = false
        p.wake = false
        return p
    }
}

extension EnvironmentValues {
    @Entry var hudPalette: HUDPalette = .standard
}

/// Severity tint shared by gauges, chips and banners. Mirrors VehicleState.AlertLevel without importing it.
enum HUDSeverity: Int, Sendable, Comparable {
    case normal, warning, critical

    static func < (lhs: HUDSeverity, rhs: HUDSeverity) -> Bool { lhs.rawValue < rhs.rawValue }

    func color(_ p: HUDPalette) -> Color {
        switch self {
        case .normal: p.accent
        case .warning: p.warn
        case .critical: p.crit
        }
    }

    /// Alerts always carry an icon + text, never color alone.
    var symbol: String? {
        switch self {
        case .normal: nil
        case .warning: "exclamationmark.triangle.fill"
        case .critical: "exclamationmark.octagon.fill"
        }
    }

    var spoken: String {
        switch self {
        case .normal: "normal"
        case .warning: "warning"
        case .critical: "critical"
        }
    }

    /// Solid alert banner fill (DESIGN.md sec. 7).
    func bannerFill(_ p: HUDPalette) -> Color {
        switch self {
        case .normal: p.surfaceHi
        case .warning: p.warn
        case .critical: p.critFill
        }
    }

    /// Text and icon color on top of `bannerFill`.
    func onBanner(_ p: HUDPalette) -> Color {
        switch self {
        case .normal: p.textPrimary
        case .warning: p.onWarn
        case .critical: .white
        }
    }
}

/// 12 pt semibold label: sentence case, no tracking (tracking breaks joined Arabic letters), up to 2 lines.
struct HUDLabel: View {
    var text: String
    var color: Color?
    @Environment(\.hudPalette) private var palette

    init(_ text: String, color: Color? = nil) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text)
            .font(HUDTheme.labelFont)
            .foregroundStyle(color ?? palette.textSecondary)
            .lineLimit(2)
            .minimumScaleFactor(0.8)
            .accessibilityLabel(text)
    }
}

// MARK: - Motion

/// Named UI motions (DESIGN.md sec. 9). Never use these on live values: the gauge and speed drivers own those.
enum HUDMotion: Sendable {
    /// Severity color change.
    case severity
    /// Compact header show / hide.
    case header
    /// Banner insert / remove.
    case banner

    /// nil = change instantly.
    func animation(reduceMotion: Bool) -> Animation? {
        switch self {
        case .severity: reduceMotion ? nil : .easeInOut(duration: 0.2)
        case .header: reduceMotion ? nil : .easeOut(duration: 0.2)
        case .banner: .easeOut(duration: 0.25)
        }
    }

    /// Slide + fade from the top; fade only under Reduce Motion.
    @MainActor
    static func bannerTransition(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity)
    }
}

struct HUDMotionModifier<Value: Equatable>: ViewModifier {
    var motion: HUDMotion
    var value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(motion.animation(reduceMotion: reduceMotion), value: value)
    }
}

/// 1 Hz opacity pulse (1 -> 0.55) while active; static under Reduce Motion. For borders and icons, never digits.
struct HUDCriticalPulse: ViewModifier {
    var isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if isActive && !reduceMotion {
            content.phaseAnimator([1.0, 0.55]) { view, opacity in
                view.opacity(opacity)
            } animation: { _ in
                .easeInOut(duration: 0.5)
            }
        } else {
            content
        }
    }
}

/// One accent border flash (0.4 s) each time `trigger` changes; nothing under Reduce Motion.
struct HUDResultFlash<Trigger: Equatable>: ViewModifier {
    var trigger: Trigger
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hudPalette) private var palette

    func body(content: Content) -> some View {
        content.overlay {
            if !reduceMotion {
                RoundedRectangle(cornerRadius: HUDTheme.cardRadius, style: .continuous)
                    .strokeBorder(palette.accent, lineWidth: 2)
                    .phaseAnimator([0.0, 1.0], trigger: trigger) { view, opacity in
                        view.opacity(opacity)
                    } animation: { _ in
                        .easeOut(duration: 0.2)
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

// MARK: - Surfaces

/// Card: vertical surface gradient, border lit from above, no shadow. Warning / critical = 2 pt colored border
/// (critical pulses); callers add the severity icon beside the label.
struct HUDCard: ViewModifier {
    var padding: CGFloat = HUDTheme.cardPadding
    var severity: HUDSeverity = .normal
    @Environment(\.hudPalette) private var palette

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: HUDTheme.cardRadius, style: .continuous)
        content
            .padding(padding)
            .background {
                shape.fill(LinearGradient(colors: [palette.surfaceTop, palette.surfaceBottom],
                                          startPoint: .top, endPoint: .bottom))
            }
            .overlay {
                ZStack {
                    shape.strokeBorder(LinearGradient(colors: [palette.edgeLight, palette.hairline],
                                                      startPoint: .top, endPoint: .bottom), lineWidth: 1)
                        .opacity(severity == .normal ? 1 : 0)
                    shape.strokeBorder(severity.color(palette), lineWidth: 2)
                        .opacity(severity == .normal ? 0 : 1)
                        .modifier(HUDCriticalPulse(isActive: severity == .critical))
                }
                .modifier(HUDMotionModifier(motion: .severity, value: severity))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
    }
}

/// Alert banner surface: solid fill, radius 12, min 48 pt, wraps instead of clipping.
struct HUDBanner: ViewModifier {
    var severity: HUDSeverity
    @Environment(\.hudPalette) private var palette

    func body(content: Content) -> some View {
        content
            .font(.system(.subheadline, weight: .semibold))
            .foregroundStyle(severity.onBanner(palette))
            .padding(.horizontal, HUDTheme.cardPadding)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .background(severity.bannerFill(palette),
                        in: .rect(cornerRadius: HUDTheme.innerRadius, style: .continuous))
    }
}

extension View {
    func hudCard(padding: CGFloat = HUDTheme.cardPadding, severity: HUDSeverity = .normal) -> some View {
        modifier(HUDCard(padding: padding, severity: severity))
    }

    func hudBanner(_ severity: HUDSeverity) -> some View { modifier(HUDBanner(severity: severity)) }

    /// `.animation(_:value:)` with a named motion that respects Reduce Motion.
    func hudAnimation<V: Equatable>(_ motion: HUDMotion, value: V) -> some View {
        modifier(HUDMotionModifier(motion: motion, value: value))
    }

    func hudCriticalPulse(_ isActive: Bool) -> some View { modifier(HUDCriticalPulse(isActive: isActive)) }

    /// Pass a value that changes only when a result lands (not on reset), e.g. a completed-count.
    func hudResultFlash<T: Equatable>(trigger: T) -> some View { modifier(HUDResultFlash(trigger: trigger)) }
}

extension Color {
    /// 0xRRGGBB, sRGB.
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}
