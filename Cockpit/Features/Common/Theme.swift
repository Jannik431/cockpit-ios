import SwiftUI

/// Design tokens (docs/design-system.md): one primary colour, neutral surfaces, three status tones,
/// a 4 pt grid, three radii and four text sizes. Views use these names, never raw system colours.
nonisolated enum Theme {
    // MARK: Surfaces and text
    static let screenBackground = Color(uiColor: .systemGroupedBackground)
    static let cardBackground = Color(uiColor: .secondarySystemGroupedBackground)
    /// Hairline that separates cards from the background (instead of shadows).
    static let line = Color(light: 0xE3E3E9, dark: 0x333337)
    /// Unselected controls, badges and set rows.
    static let control = Color(light: 0xF0F0F4, dark: 0x2C2C2F)
    /// Badges and segmented controls, visible on cards and on the screen background.
    static let inset = Color(light: 0xE6E6EC, dark: 0x2C2C2F)
    /// Empty part of bars and segments.
    static let track = Color(light: 0xDCDCE3, dark: 0x3A3A3F)
    static let text = Color(light: 0x1C1C1E, dark: 0xF5F5F7)
    static let textSecondary = Color(light: 0x5B5B63, dark: 0xA9A9B2)

    // MARK: Actions
    /// Links, selection, icons. Same values as the AccentColor asset.
    static let primary = Color(light: 0x0A5BC4, dark: 0x6CB0FF)
    /// Filled buttons and selected options with white text.
    static let primaryFill = Color(light: 0x0A5BC4, dark: 0x1F6FDB)

    // MARK: Data series
    static let series1 = primary
    static let series2 = Color(light: 0x6E7F99, dark: 0x8493AD)
    static let series3 = Color(light: 0x39424F, dark: 0xD3DAE4)

    // MARK: Spacing and shape
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    static let cardRadius: CGFloat = 16
    static let controlRadius: CGFloat = 12
    static let badgeRadius: CGFloat = 8
    /// Smallest tappable height and width.
    static let touch: CGFloat = 44
}

nonisolated extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

/// The four text sizes. All follow Dynamic Type and use digits of equal width.
extension Font {
    /// 28 pt: key figures and card statements.
    static let metric = Font.title.bold().monospacedDigit()
    /// 17 pt: card titles and buttons.
    static let cardTitle = Font.headline.monospacedDigit()
    /// 15 pt: content.
    static let bodyText = Font.subheadline.monospacedDigit()
    /// 13 pt: supporting text.
    static let detail = Font.footnote.monospacedDigit()
}

/// Meaning of a state. Red is reserved for real stops (red light, ill, error).
/// Never the only carrier of information: the text always says it as well.
nonisolated enum StatusTone: Sendable {
    case good, caution, critical, neutral

    /// Text colour, at least 4.5 : 1 on cards and on the screen background.
    var text: Color {
        switch self {
        case .good: Color(light: 0x1B7A35, dark: 0x4FD071)
        case .caution: Color(light: 0x8A5A00, dark: 0xF2B84B)
        case .critical: Color(light: 0xB9271F, dark: 0xFF8A80)
        case .neutral: Theme.textSecondary
        }
    }

    /// Dots, bars and icons, at least 3 : 1.
    var mark: Color {
        switch self {
        case .good: Color(light: 0x2A9148, dark: 0x4FD071)
        case .caution: Color(light: 0xB87900, dark: 0xF2B84B)
        case .critical: Color(light: 0xD03B30, dark: 0xFF6F64)
        case .neutral: Theme.series2
        }
    }
}

extension BaselineMetric {
    var systemImage: String {
        switch self {
        case .sleep: "bed.double.fill"
        case .hrv, .zeppRMSSD: "waveform.path.ecg"
        case .restingHR: "heart.fill"
        }
    }

    /// Short title for the tile header (the full HRV title is too long there).
    var shortTitle: String {
        switch self {
        case .sleep: "Schlaf"
        case .hrv: "HRV · Apple"
        case .restingHR: "Ruhepuls"
        case .zeppRMSSD: "HRV · Zepp"
        }
    }
}

extension Impact {
    var tone: StatusTone {
        switch self {
        case .good: .good
        case .caution, .warning: .caution
        case .unknown: .neutral
        }
    }
}

extension PainLight {
    var tone: StatusTone {
        switch self {
        case .green: .good
        case .yellow: .caution
        case .red: .critical
        }
    }

    var title: String {
        switch self {
        case .green: "Grün"
        case .yellow: "Gelb"
        case .red: "Rot"
        }
    }
}

extension SleepStage {
    /// Row in the hypnogram: awake on top, deep at the bottom.
    var level: Int {
        switch self {
        case .awake: 3
        case .asleepREM: 2
        case .asleepCore, .asleepUnspecified: 1
        case .asleepDeep: 0
        case .inBed: -1
        }
    }

    /// Steps of one blue, deeper sleep is stronger; awake is neutral.
    var color: Color {
        switch self {
        case .awake: Theme.series2
        case .asleepREM: Color(light: 0x6BA5EE, dark: 0xA9CFFF)
        case .asleepCore, .asleepUnspecified: Color(light: 0x2F78D8, dark: 0x5C9BEF)
        case .asleepDeep: Color(light: 0x0B3F86, dark: 0x3A6FC0)
        case .inBed: Theme.track
        }
    }

    var shortTitle: String {
        switch self {
        case .awake: "Wach"
        case .asleepREM: "REM"
        case .asleepCore: "Kern"
        case .asleepUnspecified: "Schlaf"
        case .asleepDeep: "Tief"
        case .inBed: "Im Bett"
        }
    }
}

extension DeviationBand {
    var shortTitle: String {
        switch self {
        case .withinNorm: "Im Normbereich"
        case .slightlyBelow: "Leicht darunter"
        case .slightlyAbove: "Leicht darüber"
        case .clearlyBelow: "Deutlich darunter"
        case .clearlyAbove: "Deutlich darüber"
        case .undetermined: "Keine Streuung"
        }
    }
}

extension SessionKind {
    var systemImage: String {
        switch self {
        case .gym: "dumbbell.fill"
        case .handball: "figure.handball"
        case .other: "figure.mixed.cardio"
        }
    }

    /// Series colour in load charts; deliberately none of the status tones.
    var series: Color {
        switch self {
        case .gym: Theme.series1
        case .handball: Theme.series2
        case .other: Theme.series3
        }
    }
}

extension LoadZone {
    var title: String {
        switch self {
        case .low: "Weniger als gewohnt"
        case .optimal: "Im gewohnten Rahmen"
        case .elevated: "Erhöht"
        case .high: "Sprung nach oben"
        }
    }

    var explanation: String {
        switch self {
        case .low: "Kurz erholsam, auf Dauer sinkt die Belastbarkeit."
        case .optimal: "Passt zu den letzten 4 Wochen."
        case .elevated: "Knie und Schulter im Blick behalten."
        case .high: "Die nächsten Tage dosieren."
        }
    }

    var tone: StatusTone {
        switch self {
        case .low: .neutral
        case .optimal: .good
        case .elevated, .high: .caution
        }
    }
}

struct CardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(Theme.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.cardBackground, in: .rect(cornerRadius: Theme.cardRadius))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cardRadius)
                    .strokeBorder(Theme.line, lineWidth: 1)
            }
    }
}

extension View {
    func card() -> some View {
        modifier(CardStyle())
    }
}

/// Short state in words, e.g. "Leicht darunter".
struct StatusText: View {
    let text: String
    let tone: StatusTone

    var body: some View {
        Text(text.capitalizedFirst)
            .font(.detail.weight(.semibold))
            .foregroundStyle(tone.text)
            .multilineTextAlignment(.trailing)
    }
}

extension String {
    /// "erledigt" → "Erledigt"; keeps the rest (unlike `capitalized`).
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }

    /// Breaks "2 × 3–5 · 120 kg · Pause 3 min" only at the dots, never between a number and its unit.
    var unitsKeptTogether: String {
        components(separatedBy: " · ").map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") }.joined(separator: " · ")
    }
}

extension EnvironmentValues {
    /// Set by the screenshot tests: `ImageRenderer` cannot draw menus.
    @Entry var isRenderedOffscreen = false
}
