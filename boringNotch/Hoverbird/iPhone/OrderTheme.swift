//
//  OrderTheme.swift
//  Hoverbird
//
//  Each delivery and ride app's own look for its orders in the island, the way its iPhone Live
//  Activity looks: Swiggy orange on black, Zomato red, Blinkit yellow and green, Uber black and
//  white… Colours and system symbols only: no app logos (they're the apps' trademarks).
//

import SwiftUI

/// A colour as numbers, so the theme table can be checked (contrast on the black island) in tests.
struct OrderRGB: Equatable {
    let red: Double
    let green: Double
    let blue: Double

    init(_ hex: UInt32) {
        red = Double((hex >> 16) & 0xFF) / 255
        green = Double((hex >> 8) & 0xFF) / 255
        blue = Double(hex & 0xFF) / 255
    }

    var color: Color { Color(red: red, green: green, blue: blue) }

    /// WCAG relative luminance.
    var luminance: Double {
        func channel(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * channel(red) + 0.7152 * channel(green) + 0.0722 * channel(blue)
    }

    /// WCAG contrast ratio between two colours (1…21).
    func contrast(with other: OrderRGB) -> Double {
        let (a, b) = (luminance, other.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    static let black = OrderRGB(0x000000)
    static let white = OrderRGB(0xFFFFFF)
}

struct OrderTheme: Equatable {
    /// The brand ("Swiggy", "Instamart"), or the kind of order for apps without a theme.
    let name: String
    /// The brand colour: the icon disc and the progress bar.
    let accent: OrderRGB
    /// The symbol on the disc.
    let onAccent: OrderRGB
    /// The brand colour as text on the black island (ETA, stage); a lighter shade when the brand
    /// colour itself is too dark to read there.
    let text: OrderRGB
    /// The brand's second colour (Blinkit green, Flipkart yellow, Instamart's Swiggy orange): the
    /// end of the progress bar.
    var second: OrderRGB? = nil
    /// An app's own theme (false: the default look for its kind of order).
    var isBrand = true

    var accentColor: Color { accent.color }
    var onAccentColor: Color { onAccent.color }
    var textColor: Color { text.color }
    var progressColors: [Color] { [accent.color, (second ?? accent).color] }

    // MARK: Brands

    /// Lowercased app names (matched as whole words, longest first) → theme. Colours are the apps'
    /// published brand colours (2025–26 brand books and brand pages).
    static let brands: [(key: String, theme: OrderTheme)] = {
        let swiggy = OrderTheme(name: "Swiggy", accent: OrderRGB(0xFF5200), onAccent: .white, text: OrderRGB(0xFF5200))
        let instamart = OrderTheme(name: "Instamart", accent: OrderRGB(0x0050FF), onAccent: .white,
                                   text: OrderRGB(0x52A8FE), second: OrderRGB(0xFF5200))
        let uber = OrderTheme(name: "Uber", accent: .white, onAccent: .black, text: .white)
        let amazon = OrderTheme(name: "Amazon", accent: OrderRGB(0xFF9900), onAccent: OrderRGB(0x131921), text: OrderRGB(0xFF9900))
        let flipkart = OrderTheme(name: "Flipkart", accent: OrderRGB(0x2874F0), onAccent: OrderRGB(0xF8D706),
                                  text: OrderRGB(0xF8D706), second: OrderRGB(0xF8D706))
        let bigbasket = OrderTheme(name: "bigbasket", accent: OrderRGB(0xA6CE39), onAccent: OrderRGB(0x231F20), text: OrderRGB(0xA6CE39))
        let eatclub = OrderTheme(name: "EatClub", accent: OrderRGB(0x1DAAAA), onAccent: .black, text: OrderRGB(0x1DAAAA))
        let list: [(String, OrderTheme)] = [
            ("swiggy instamart", instamart), ("instamart", instamart),
            ("swiggy genie", swiggy), ("swiggy", swiggy),
            ("zomato", OrderTheme(name: "Zomato", accent: OrderRGB(0xE23744), onAccent: .white, text: OrderRGB(0xE23744))),
            ("blinkit", OrderTheme(name: "Blinkit", accent: OrderRGB(0xF8CB46), onAccent: OrderRGB(0x1C1C1C),
                                   text: OrderRGB(0xF8CB46), second: OrderRGB(0x54B226))),
            ("zepto", OrderTheme(name: "Zepto", accent: OrderRGB(0x950EDB), onAccent: .white, text: OrderRGB(0xB56CF0))),
            ("uber eats", OrderTheme(name: "Uber Eats", accent: OrderRGB(0x06C167), onAccent: .black, text: OrderRGB(0x06C167))),
            ("uber", uber),
            ("rapido", OrderTheme(name: "Rapido", accent: OrderRGB(0xF9C935), onAccent: OrderRGB(0x1A1A1A), text: OrderRGB(0xF9C935))),
            ("ola", OrderTheme(name: "Ola", accent: OrderRGB(0xD7DF20), onAccent: OrderRGB(0x221E1F), text: OrderRGB(0xD7DF20))),
            ("namma yatri", OrderTheme(name: "Namma Yatri", accent: OrderRGB(0xFCC32C), onAccent: OrderRGB(0x2C2F3A),
                                       text: OrderRGB(0xFCC32C))),
            ("amazon", amazon),
            ("flipkart", flipkart),
            ("bigbasket", bigbasket), ("bb now", bigbasket),
            ("eatclub", eatclub), ("eat club", eatclub),
            ("porter", OrderTheme(name: "Porter", accent: OrderRGB(0x0041F5), onAccent: .white, text: OrderRGB(0x5C83FF))),
            ("mcdonald", OrderTheme(name: "McDonald's", accent: OrderRGB(0xFFC72C), onAccent: OrderRGB(0xDA291C),
                                    text: OrderRGB(0xFFC72C))),
            ("domino", OrderTheme(name: "Domino's", accent: OrderRGB(0x10789F), onAccent: .white, text: OrderRGB(0x3FA0C8),
                                  second: OrderRGB(0xFA001F))),
        ]
        return list.sorted { $0.0.count > $1.0.count }.map { (key: $0.0, theme: $0.1) }
    }()

    /// The default look for an app without a theme of its own.
    static func standard(for category: OrderActivity.Category) -> OrderTheme {
        let rgb: OrderRGB
        switch category {
        case .food: rgb = OrderRGB(0xFF9F0A)
        case .grocery: rgb = OrderRGB(0x30D158)
        case .ride, .generic: rgb = OrderRGB(0x64D2FF)
        case .package: rgb = OrderRGB(0xAC8E68)
        }
        return OrderTheme(name: "\(category)", accent: rgb, onAccent: .black, text: rgb, isBrand: false)
    }

    /// The app's own theme, if it has one ("Swiggy Instamart" → Instamart, "Uber Eats" → Uber Eats).
    static func brand(forAppNamed name: String) -> OrderTheme? {
        let lower = name.lowercased()
        return brands.first { entry in
            lower.range(of: "\\b" + NSRegularExpression.escapedPattern(for: entry.key) + "\\b", options: .regularExpression) != nil
        }?.theme
    }

    static func theme(for order: OrderActivity) -> OrderTheme {
        brand(forAppNamed: order.appName) ?? brand(forAppNamed: order.source) ?? standard(for: order.category)
    }

    /// The order banner's main line: the arrival alert's "Swiggy: arriving in about 4 min" without
    /// the app name (the banner shows it already), capitalised.
    static func headline(_ title: String, appName: String) -> String {
        var line = title
        let prefix = appName + ":"
        if line.lowercased().hasPrefix(prefix.lowercased()) {
            line = String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        }
        guard let first = line.first else { return line }
        return first.uppercased() + line.dropFirst()
    }
}
