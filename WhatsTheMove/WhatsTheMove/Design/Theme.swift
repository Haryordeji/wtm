//
//  Theme.swift
//  WhatsTheMove
//
//  Brand colors, defined in code (not the asset catalog: compiling color assets
//  needs the simulator runtime that matches the SDK, which this Mac lacks).
//  - wtmAccent: tint for text and icons. Dark orange in light mode (5.4:1 on
//    white), brand orange in dark mode (7.6:1 on the dark background).
//  - wtmFill: brand orange #F29940 for primary buttons and selected chips.
//  - wtmOnFill: text on wtmFill (8.4:1).
//  - wtmSecondary: gray text that passes 4.5:1. The system's secondary gray is
//    about 3.4:1 on white, too faint for hours and status lines.
//  - wtmPin: map pins, white numbers on dark orange (5.3:1); white on the
//    brand orange is 2.2:1.
//  Venue names use New York, the system serif, so places read like a guide's picks.
//

import SwiftUI

extension UIColor {
    static let wtmAccent = dynamic(light: 0xA9530A, dark: 0xF29940)
    // Status text. The system green and red fail contrast on white (2.2:1 and
    // 3.6:1), so light mode uses darker shades (5.4:1 and 5.7:1).
    static let wtmOpen = dynamic(light: 0x1F7A35, dark: 0x30D158)
    static let wtmSoon = dynamic(light: 0xA9530A, dark: 0xFF9F0A)
    static let wtmClosed = dynamic(light: 0xC42B1C, dark: 0xFF453A)
    // 5.2:1 on white, 4.7:1 on the grouped page; dark: 5.8:1 on cards.
    static let wtmSecondary = dynamic(light: 0x6C6C70, dark: 0x98989F)

    private static func dynamic(light: Int, dark: Int) -> UIColor {
        UIColor { traits in rgb(traits.userInterfaceStyle == .dark ? dark : light) }
    }

    private static func rgb(_ hex: Int) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Color {
    static let wtmAccent = Color(uiColor: .wtmAccent)
    static let wtmOpen = Color(uiColor: .wtmOpen)
    static let wtmSoon = Color(uiColor: .wtmSoon)
    static let wtmClosed = Color(uiColor: .wtmClosed)
    static let wtmSecondary = Color(uiColor: .wtmSecondary)
    static let wtmPin = Color(red: 0xA9 / 255, green: 0x53 / 255, blue: 0x0A / 255)
    /// Error text. System red is 3.2:1 on grouped backgrounds; this passes.
    static let wtmError = Color(uiColor: .wtmClosed)
    static let wtmFill = Color(red: 0xF2 / 255, green: 0x99 / 255, blue: 0x40 / 255)
    static let wtmOnFill = Color(red: 0x1A / 255, green: 0x10 / 255, blue: 0x06 / 255)
    static let wtmCard = Color(.secondarySystemGroupedBackground)
    static let wtmPage = Color(.systemGroupedBackground)
}

extension Font {
    static func venueName(_ style: Font.TextStyle = .title3) -> Font {
        .system(style, design: .serif).weight(.semibold)
    }
}

enum Space {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
}

enum Radius {
    static let card: CGFloat = 16
    static let control: CGFloat = 14
}
