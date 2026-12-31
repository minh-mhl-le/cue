import SwiftUI

enum BrandTheme {
    static let ink = Color(red: 23 / 255, green: 23 / 255, blue: 23 / 255)
    static let muted = Color(red: 107 / 255, green: 107 / 255, blue: 107 / 255)
    static let blue = Color(red: 65 / 255, green: 131 / 255, blue: 196 / 255)
    static let paleBlue = Color(red: 200 / 255, green: 222 / 255, blue: 241 / 255)
    static let emptySquare = Color(red: 238 / 255, green: 238 / 255, blue: 238 / 255)
    static let surface = Color(red: 248 / 255, green: 250 / 255, blue: 252 / 255)
    static let border = Color(red: 229 / 255, green: 231 / 255, blue: 235 / 255)
    static let success = Color(red: 34 / 255, green: 120 / 255, blue: 74 / 255)
    static let successSoft = Color(red: 231 / 255, green: 246 / 255, blue: 237 / 255)
    static let error = Color(red: 185 / 255, green: 56 / 255, blue: 56 / 255)
    static let errorSoft = Color(red: 253 / 255, green: 238 / 255, blue: 238 / 255)
    static let amber = Color(red: 180 / 255, green: 83 / 255, blue: 9 / 255)
    static let amberSoft = Color(red: 254 / 255, green: 243 / 255, blue: 199 / 255)
    static let indigo = Color(red: 79 / 255, green: 70 / 255, blue: 229 / 255)
    static let indigoSoft = Color(red: 232 / 255, green: 231 / 255, blue: 252 / 255)
    static let gold = Color(red: 146 / 255, green: 64 / 255, blue: 14 / 255)
    static let goldSoft = Color(red: 254 / 255, green: 240 / 255, blue: 138 / 255)

    static func tierColor(for tier: TriviaTier) -> Color {
        switch tier {
        case .common: return muted
        case .tooClever: return amber
        case .solid: return Color(red: 46 / 255, green: 111 / 255, blue: 168 / 255)
        case .rare: return blue
        case .deepCut: return indigo
        case .standout: return gold
        }
    }

    static func tierSoftColor(for tier: TriviaTier) -> Color {
        switch tier {
        case .common: return emptySquare.opacity(0.75)
        case .tooClever: return amberSoft
        case .solid: return Color(red: 224 / 255, green: 239 / 255, blue: 251 / 255)
        case .rare: return paleBlue.opacity(0.6)
        case .deepCut: return indigoSoft
        case .standout: return goldSoft
        }
    }
}

struct PrimaryActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold, design: .monospaced))
            .foregroundColor(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(BrandTheme.blue.opacity(configuration.isPressed ? 0.85 : 1.0))
            )
    }
}

struct SecondaryActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium, design: .monospaced))
            .foregroundColor(BrandTheme.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(configuration.isPressed ? BrandTheme.surface : Color.white)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(BrandTheme.border, lineWidth: 1)
            )
    }
}
