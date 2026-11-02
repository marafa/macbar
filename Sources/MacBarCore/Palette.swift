import Foundation

public struct Palette: Equatable, Sendable {
    public var background: RGBA
    public var foreground: RGBA
    public var secondary: RGBA
    public var highlight: RGBA
    /// System theme draws a blurred material behind the bar instead of a flat color.
    public var usesMaterial: Bool
    public var bevel: Bool

    public init(background: RGBA, foreground: RGBA, secondary: RGBA, highlight: RGBA,
                usesMaterial: Bool = false, bevel: Bool = false) {
        self.background = background; self.foreground = foreground; self.secondary = secondary
        self.highlight = highlight; self.usesMaterial = usesMaterial; self.bevel = bevel
    }
}

public enum Palettes {
    public static func palette(for settings: BarSettings, darkAppearance: Bool,
                               accent: RGBA, nowPlaying: RGBA?) -> Palette {
        let opacity = min(max(settings.opacity, 0.05), 1)
        switch settings.theme {
        case .system:
            return darkAppearance ? dark(opacity, accent: accent, material: true)
                                  : light(opacity, accent: accent, material: true)
        case .light:
            return light(opacity, accent: accent, material: false)
        case .dark:
            return dark(opacity, accent: accent, material: false)
        case .platinumNeue:
            return Palette(background: RGBA(0.86, 0.86, 0.86, opacity),
                           foreground: RGBA(0, 0, 0),
                           secondary: RGBA(0.35, 0.35, 0.35),
                           highlight: RGBA(0.62, 0.62, 0.68, 0.9),
                           bevel: true)
        case .nowPlaying:
            guard let color = nowPlaying else {
                return darkAppearance ? dark(opacity, accent: accent, material: true)
                                      : light(opacity, accent: accent, material: true)
            }
            var bg = color
            bg.a = opacity
            let fg = contrastingForeground(for: color)
            return Palette(background: bg, foreground: fg,
                           secondary: RGBA(fg.r, fg.g, fg.b, 0.65),
                           highlight: RGBA(fg.r, fg.g, fg.b, 0.22))
        case .custom:
            var bg = settings.customBackground
            bg.a = opacity
            let fg = settings.customForeground
            return Palette(background: bg, foreground: fg,
                           secondary: RGBA(fg.r, fg.g, fg.b, 0.65),
                           highlight: settings.customHighlight)
        }
    }

    private static func light(_ opacity: Double, accent: RGBA, material: Bool) -> Palette {
        Palette(background: RGBA(0.96, 0.96, 0.97, opacity),
                foreground: RGBA(0.08, 0.08, 0.1),
                secondary: RGBA(0.4, 0.4, 0.45),
                highlight: RGBA(accent.r, accent.g, accent.b, 0.28),
                usesMaterial: material)
    }

    private static func dark(_ opacity: Double, accent: RGBA, material: Bool) -> Palette {
        Palette(background: RGBA(0.12, 0.12, 0.14, opacity),
                foreground: RGBA(0.95, 0.95, 0.96),
                secondary: RGBA(0.62, 0.62, 0.66),
                highlight: RGBA(accent.r, accent.g, accent.b, 0.4),
                usesMaterial: material)
    }

    /// Relative luminance (sRGB, WCAG).
    public static func luminance(_ c: RGBA) -> Double {
        func lin(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
    }

    public static func contrastingForeground(for background: RGBA) -> RGBA {
        luminance(background) > 0.4 ? RGBA(0.05, 0.05, 0.05) : RGBA(0.97, 0.97, 0.97)
    }

    /// Most common saturated color in an RGBA8 buffer (album art), via a 4-bit-per-channel histogram.
    public static func dominantColor(rgba pixels: [UInt8], width: Int, height: Int) -> RGBA? {
        guard width > 0, height > 0, pixels.count >= width * height * 4 else { return nil }
        var weights = [Double](repeating: 0, count: 4096)
        var sums = [(Double, Double, Double)](repeating: (0, 0, 0), count: 4096)
        let step = max(1, (width * height) / 20000)
        var i = 0
        while i < width * height {
            let o = i * 4
            let r = Double(pixels[o]) / 255, g = Double(pixels[o + 1]) / 255, b = Double(pixels[o + 2]) / 255
            if pixels[o + 3] >= 128 {
                let maxC = max(r, g, b), minC = min(r, g, b)
                let saturation = maxC == 0 ? 0 : (maxC - minC) / maxC
                // Prefer colorful, mid-bright pixels over near-black and near-white ones.
                let weight = (saturation + 0.1) * (maxC < 0.08 || minC > 0.94 ? 0.15 : 1)
                let bucket = (Int(pixels[o]) >> 4) << 8 | (Int(pixels[o + 1]) >> 4) << 4 | Int(pixels[o + 2]) >> 4
                weights[bucket] += weight
                sums[bucket].0 += r * weight
                sums[bucket].1 += g * weight
                sums[bucket].2 += b * weight
            }
            i += step
        }
        guard let best = weights.indices.max(by: { weights[$0] < weights[$1] }), weights[best] > 0 else { return nil }
        let w = weights[best]
        return RGBA(sums[best].0 / w, sums[best].1 / w, sums[best].2 / w)
    }
}
