import SwiftUI

extension Color {
    init(hex: UInt32) {
        let r = Double((hex >> 16) & 0xff) / 255
        let g = Double((hex >> 8) & 0xff) / 255
        let b = Double(hex & 0xff) / 255
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }

    static let peakYellow     = Color(hex: 0xF4B82A)
    static let peakYellowWarm = Color(hex: 0xF2A516)
    static let peakYellowSoft = Color(hex: 0xFFF1C2)
    static let peakBlack      = Color(hex: 0x0A0A0A)
    static let peakInk        = Color(hex: 0x161616)
    static let peakGrey       = Color(hex: 0x6B6A64)
    static let peakGreySoft   = Color(hex: 0xA8A59C)
    static let peakLine       = Color(hex: 0xE2DECF)
    static let peakCream      = Color(hex: 0xF4EFE2)
    static let peakCreamDark  = Color(hex: 0xECE5D2)
    static let peakError      = Color(hex: 0xC0392B)
}

enum PeakFont {
    static let anton       = "Anton-Regular"
    static let heebo       = "Heebo-Regular"
    static let serif       = "InstrumentSerif-Regular"
    static let serifItalic = "InstrumentSerif-Italic"

    static func display(_ size: CGFloat) -> Font {
        .custom(anton, size: size).weight(.regular)
    }
    static func label(_ size: CGFloat) -> Font {
        .custom(anton, size: size).weight(.regular)
    }
    static func body(_ size: CGFloat) -> Font {
        .custom(heebo, size: size).weight(.regular)
    }
    static func bodyMedium(_ size: CGFloat) -> Font {
        .custom(heebo, size: size).weight(.medium)
    }
    static func bodyBold(_ size: CGFloat) -> Font {
        .custom(heebo, size: size).weight(.bold)
    }
    static func serifFont(_ size: CGFloat, italic: Bool = false) -> Font {
        .custom(italic ? serifItalic : serif, size: size)
    }
    static func mono(_ size: CGFloat) -> Font {
        .system(size: size, weight: .regular, design: .monospaced)
    }
}
