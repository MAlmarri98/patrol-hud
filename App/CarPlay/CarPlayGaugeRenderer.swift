// CarPlayGaugeRenderer.swift (WP8). Mini segmented arc + value text drawn at point size x displayScale;
// light + dark variants via UIImageAsset. Drawn with UIGraphicsImageRenderer (same geometry as HUDKit
// MiniArcGauge: 240 deg sweep, 12 segments) so the output is deterministic and independent of SwiftUI layout.
// Rules (DESIGN 14): bg #05080A or transparent, cyan arc, value text >= 40 % of image height,
// missing value -> "--" with the stale color.
#if CARPLAY_DRIVING_TASK
import UIKit
import VehicleState

@MainActor enum CarPlayGaugeRenderer {
    enum Tint: Sendable, Equatable {
        case accent, warn, crit, stale

        init(level: AlertLevel, hasValue: Bool) {
            guard hasValue else { self = .stale; return }
            switch level {
            case .none: self = .accent
            case .warning: self = .warn
            case .critical: self = .crit
            }
        }
    }

    enum Palette {
        static let bg = UIColor(carPlayHex: 0x05080A)
        static let accent = UIColor(carPlayHex: 0x00E5FF)
        static let warn = UIColor(carPlayHex: 0xFFB000)
        static let crit = UIColor(carPlayHex: 0xFF2D3C)
        static let stale = UIColor(carPlayHex: 0x5B6A70)
        static let segOff = UIColor(carPlayHex: 0x16222A)
        static let textPrimary = UIColor(carPlayHex: 0xE8F7FA)
        static let textSecondary = UIColor(carPlayHex: 0x8FA7AE)
    }

    static let segments = 12
    /// Value text height as a fraction of the image height (DESIGN 14: >= 0.40).
    static let valueTextFraction: CGFloat = 0.42

    /// Stub-compatible entry point. Tint is accent when a fraction exists, stale otherwise.
    static func image(label: String, valueText: String, fraction: Double?, size: CGSize, scale: CGFloat) -> UIImage {
        image(label: label, valueText: valueText, fraction: fraction,
              tint: fraction == nil ? .stale : .accent, size: size, scale: scale)
    }

    /// Light + dark variants registered in one UIImageAsset; the returned image resolves per trait.
    static func image(label: String, valueText: String, fraction: Double?, tint: Tint,
                      size: CGSize, scale: CGFloat) -> UIImage {
        let safeSize = CGSize(width: max(size.width, 1), height: max(size.height, 1))
        let safeScale = max(scale, 1)
        let dark = render(label: label, valueText: valueText, fraction: fraction, tint: tint,
                          size: safeSize, scale: safeScale, filledBackground: false)
        let light = render(label: label, valueText: valueText, fraction: fraction, tint: tint,
                           size: safeSize, scale: safeScale, filledBackground: true)
        let asset = UIImageAsset()
        asset.register(light, with: UITraitCollection(userInterfaceStyle: .light))
        asset.register(dark, with: UITraitCollection(userInterfaceStyle: .dark))
        return asset.image(with: UITraitCollection(userInterfaceStyle: .dark))
    }

    /// Clamps a requested size to an Apple maximum (keeps aspect by taking the min of each side).
    static func clamp(_ size: CGSize, to maximum: CGSize) -> CGSize {
        guard maximum.width > 0, maximum.height > 0 else { return size }
        return CGSize(width: min(size.width, maximum.width), height: min(size.height, maximum.height))
    }

    // MARK: - Drawing

    private static func render(label: String, valueText: String, fraction: Double?, tint: Tint,
                               size: CGSize, scale: CGFloat, filledBackground: Bool) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { ctx in
            let rect = CGRect(origin: .zero, size: size)
            if filledBackground {
                // Light mode: keep the HUD look on a #05080A tile so cyan + light text stay readable.
                let radius = min(size.width, size.height) * 0.18
                Palette.bg.setFill()
                UIBezierPath(roundedRect: rect, cornerRadius: radius).fill()
            }
            drawArc(in: rect, fraction: fraction, tint: tint, context: ctx.cgContext)
            drawValue(valueText, label: label, in: rect, tint: tint)
        }
    }

    private static func color(for tint: Tint) -> UIColor {
        switch tint {
        case .accent: Palette.accent
        case .warn: Palette.warn
        case .crit: Palette.crit
        case .stale: Palette.stale
        }
    }

    private static func drawArc(in rect: CGRect, fraction: Double?, tint: Tint, context: CGContext) {
        let side = min(rect.width, rect.height)
        let lineWidth = max(side * 0.08, 1)
        let radius = side / 2 - lineWidth
        guard radius > 0 else { return }
        let center = CGPoint(x: rect.midX, y: rect.midY)
        // UIKit angles: 0 = +x, increasing clockwise (y down). 150 deg -> 390 deg = 240 deg sweep, gap at bottom.
        let start: CGFloat = 150
        let sweep: CGFloat = 240
        let gap: CGFloat = 4
        let per = sweep / CGFloat(segments)
        let lit: Int = {
            guard let f = fraction, f.isFinite else { return 0 }
            return Int((min(max(f, 0), 1) * Double(segments)).rounded())
        }()
        let on = color(for: tint)
        context.setLineCap(.butt)
        context.setLineWidth(lineWidth)
        for i in 0..<segments {
            let a0 = (start + CGFloat(i) * per + gap / 2) * .pi / 180
            let a1 = (start + CGFloat(i + 1) * per - gap / 2) * .pi / 180
            let path = UIBezierPath(arcCenter: center, radius: radius, startAngle: a0, endAngle: a1, clockwise: true)
            path.lineWidth = lineWidth
            (i < lit ? on : Palette.segOff).setStroke()
            path.stroke()
        }
    }

    private static func drawValue(_ valueText: String, label: String, in rect: CGRect, tint: Tint) {
        let isMissing = valueText == "--" || tint == .stale
        let valueColor: UIColor = isMissing ? Palette.stale : (tint == .accent ? Palette.textPrimary : color(for: tint))
        // Label only when there is room for it to stay legible (grid titles carry the label on small icons).
        let showLabel = rect.height >= 60 && !label.isEmpty
        if showLabel { drawLabel(label, in: rect) }
        let maxWidth = rect.width * 0.96
        guard !valueText.isEmpty else { return }
        let valueFont = fittedFont(for: valueText, height: rect.height * valueTextFraction,
                                   maxWidth: maxWidth, imageHeight: rect.height)
        let valueAttrs: [NSAttributedString.Key: Any] = [.font: valueFont, .foregroundColor: valueColor]
        let valueSize = (valueText as NSString).size(withAttributes: valueAttrs)
        let valueOrigin = CGPoint(x: rect.midX - valueSize.width / 2,
                                  y: rect.midY - valueSize.height / 2 - (showLabel ? rect.height * 0.04 : 0))
        (valueText as NSString).draw(at: valueOrigin, withAttributes: valueAttrs)

    }

    private static func drawLabel(_ label: String, in rect: CGRect) {
        let maxWidth = rect.width * 0.9
        let labelFont = UIFont.systemFont(ofSize: rect.height * 0.13, weight: .semibold)
        let labelAttrs: [NSAttributedString.Key: Any] = [.font: labelFont, .foregroundColor: Palette.textSecondary]
        let text = label.uppercased() as NSString
        let labelSize = text.size(withAttributes: labelAttrs)
        let w = min(labelSize.width, maxWidth)
        let labelRect = CGRect(x: rect.midX - w / 2, y: rect.maxY - labelSize.height - rect.height * 0.04,
                               width: w, height: labelSize.height)
        text.draw(in: labelRect, withAttributes: labelAttrs)
    }

    /// Font whose cap height approximates `height` (SF cap height is ~0.72 em). Order: monospaced digits at
    /// full size, shrinking to the 40 % floor; then condensed at the floor; then condensed shrinking until it
    /// fits (only very long strings reach this step; callers keep image text short, e.g. "92", "13.8", "OFF").
    private static func fittedFont(for text: String, height: CGFloat, maxWidth: CGFloat, imageHeight: CGFloat) -> UIFont {
        func width(_ f: UIFont) -> CGFloat { (text as NSString).size(withAttributes: [.font: f]).width }
        let preferred = max(height / 0.72, 4)
        let floorSize = max(min(preferred, imageHeight * 0.40 / 0.72), 4)
        var size = preferred
        var font = UIFont.monospacedDigitSystemFont(ofSize: size, weight: .medium)
        while size > floorSize, width(font) > maxWidth {
            size = max(size - 0.5, floorSize)
            font = UIFont.monospacedDigitSystemFont(ofSize: size, weight: .medium)
        }
        guard width(font) > maxWidth else { return font }
        font = UIFont.systemFont(ofSize: size, weight: .semibold, width: .condensed)
        while size > 4, width(font) > maxWidth {
            size -= 0.5
            font = UIFont.systemFont(ofSize: size, weight: .semibold, width: .condensed)
        }
        return font
    }
}

extension UIColor {
    /// 0xRRGGBB, sRGB.
    fileprivate convenience init(carPlayHex hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}
#endif
