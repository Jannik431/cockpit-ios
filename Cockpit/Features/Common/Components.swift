import SwiftUI

// MARK: - Buttons

/// The one main action of a screen: filled, full width, 50 pt.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.cardTitle)
            .foregroundStyle(isEnabled ? Color.white : Theme.textSecondary)
            .padding(.horizontal, Theme.l)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(isEnabled ? Theme.primaryFill : Theme.control, in: .rect(cornerRadius: Theme.controlRadius))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(.rect)
    }
}

/// Secondary action: neutral surface, blue text, at least 44 pt.
struct SecondaryButtonStyle: ButtonStyle {
    var fullWidth = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.bodyText.weight(.semibold))
            .foregroundStyle(Theme.primary)
            .lineLimit(1)
            .padding(.horizontal, Theme.m)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: Theme.touch)
            .background(Theme.control, in: .rect(cornerRadius: Theme.controlRadius))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(.rect)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primaryAction: PrimaryButtonStyle { PrimaryButtonStyle() }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    static var secondaryAction: SecondaryButtonStyle { SecondaryButtonStyle() }
}

/// Fixed bar at the bottom for the main action, within reach of the thumb.
struct ActionBar<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(.horizontal, Theme.l)
            .padding(.vertical, Theme.m)
            .frame(maxWidth: .infinity)
            .background(Theme.cardBackground)
            .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }
}

/// Round − / + button with a 44 pt target.
struct RoundButton: View {
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.cardTitle)
                .foregroundStyle(Theme.primary)
                .frame(width: Theme.touch, height: Theme.touch)
                .background(Theme.control, in: .circle)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(systemImage == "plus" ? "mehr" : "weniger")
    }
}

// MARK: - App bar

/// Mark of the app: the gauge of the icon in one line weight.
struct AppMark: View {
    var body: some View {
        ZStack {
            Circle()
                .trim(from: 0.125, to: 0.875)
                .stroke(Theme.text, style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
                .rotationEffect(.degrees(90))
            Needle()
                .stroke(Theme.primary, style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
            Circle()
                .fill(Theme.primary)
                .frame(width: 6, height: 6)
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }

    private nonisolated struct Needle: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: rect.midX, y: rect.midY))
                path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.26, y: rect.minY + rect.height * 0.3))
            }
        }
    }
}

/// Top of "Heute": mark, app name, settings.
struct AppBar: View {
    let openSettings: () -> Void

    var body: some View {
        HStack(spacing: Theme.s) {
            AppMark()
            Text("Cockpit")
                .font(.title2.bold())
                .foregroundStyle(Theme.text)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button(action: openSettings) {
                Image(systemName: "gearshape")
                    .font(.title3)
                    .foregroundStyle(Theme.text)
                    .frame(width: Theme.touch, height: Theme.touch)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Einstellungen")
        }
        .padding(.leading, Theme.l)
        .padding(.trailing, Theme.xs)
        .background(Theme.screenBackground)
    }
}

// MARK: - Cards

/// Title row of a card, with an optional note and an optional explanation behind an info button.
struct CardHeader: View {
    let title: String
    var trailing: String?
    var info: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.s) {
            Text(title)
                .font(.cardTitle)
                .foregroundStyle(Theme.text)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Theme.s)
            if let trailing {
                Text(trailing)
                    .font(.detail)
                    .foregroundStyle(Theme.textSecondary)
            }
            if let info { InfoButton(text: info) }
        }
    }
}

/// Explanation on demand instead of a permanent paragraph.
struct InfoButton: View {
    let text: String
    @State private var isShown = false

    var body: some View {
        Button { isShown = true } label: {
            Image(systemName: "info.circle")
                .font(.bodyText)
                .foregroundStyle(Theme.primary)
                .frame(width: Theme.touch, height: Theme.touch)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        // The target may reach into the card padding, the row keeps its height.
        .padding(-Theme.m)
        .accessibilityLabel("Erklärung")
        .popover(isPresented: $isShown) {
            Text(text)
                .font(.bodyText)
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .padding(Theme.l)
                .frame(width: 300)
                .presentationCompactAdaptation(.popover)
        }
    }
}

/// Steps side by side, filled from the left: day form, exercises of a training.
struct SegmentBar: View {
    let filled: Int
    let total: Int
    var color: Color = Theme.primary

    var body: some View {
        HStack(spacing: Theme.xs) {
            ForEach(0..<max(total, 1), id: \.self) { index in
                Capsule()
                    .fill(index < filled ? color : Theme.track)
                    .frame(height: 8)
            }
        }
        .animation(.snappy, value: filled)
        .accessibilityHidden(true)
    }
}

/// Helpful empty state inside a card: what is missing and what to do about it.
struct EmptyStateCard: View {
    let title: String
    let text: String
    var actionTitle: String?
    var action: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.m) {
            VStack(alignment: .leading, spacing: Theme.xs) {
                Text(title)
                    .font(.cardTitle)
                    .foregroundStyle(Theme.text)
                Text(text)
                    .font(.bodyText)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let actionTitle {
                Button(actionTitle, action: action)
                    .buttonStyle(.secondaryAction)
            }
        }
        .card()
    }
}

/// Small figure with a caption above, e.g. "Einheiten / 5".
struct StatValue: View {
    let title: String
    let value: String
    var unit: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.xs) {
            Text(title)
                .font(.detail)
                .foregroundStyle(Theme.textSecondary)
            HStack(alignment: .firstTextBaseline, spacing: Theme.xs) {
                Text(value)
                    .font(.cardTitle)
                    .foregroundStyle(Theme.text)
                    .contentTransition(.numericText())
                if !unit.isEmpty {
                    Text(unit)
                        .font(.detail)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Coloured dots with names, e.g. for the session kinds of a stacked chart.
struct DotLegend: View {
    let items: [(title: String, color: Color)]

    var body: some View {
        HStack(spacing: Theme.l) {
            ForEach(items, id: \.title) { item in
                HStack(spacing: Theme.xs) {
                    Circle()
                        .fill(item.color)
                        .frame(width: 8, height: 8)
                    Text(item.title)
                        .font(.detail)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
    }
}

// MARK: - Segmented control

/// Segmented control drawn in pure SwiftUI, so it also renders in `ImageRenderer` screenshots
/// (the UIKit-backed `Picker(.segmented)` does not).
struct SegmentedTabs<Value: Hashable>: View {
    struct Option: Identifiable {
        let value: Value
        let title: String
        var id: Value { value }
    }

    let options: [Option]
    @Binding var selection: Value
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options) { option in
                let isSelected = option.value == selection
                Button {
                    withAnimation(.snappy(duration: 0.28)) { selection = option.value }
                } label: {
                    Text(option.title)
                        .font(.bodyText.weight(isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? Theme.text : Theme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: Theme.touch)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: Theme.badgeRadius)
                                    .fill(Theme.cardBackground)
                                    .overlay(RoundedRectangle(cornerRadius: Theme.badgeRadius).strokeBorder(Theme.line, lineWidth: 1))
                                    .padding(Theme.xs)
                                    .matchedGeometryEffect(id: "selection", in: namespace)
                            }
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .background(Theme.inset, in: .rect(cornerRadius: Theme.controlRadius))
        .sensoryFeedback(.selection, trigger: selection)
    }
}

// MARK: - Saving

extension View {
    /// Shown when saving failed; the screen stays open and keeps the input.
    func saveFailureAlert(_ message: Binding<String?>) -> some View {
        alert("Nicht gespeichert", isPresented: Binding(get: { message.wrappedValue != nil }, set: { if !$0 { message.wrappedValue = nil } }),
              presenting: message.wrappedValue) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
    }
}

@MainActor
enum Haptics {
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
}

/// Close button of a form: asks before unsaved input is dropped, and blocks swiping the sheet away meanwhile.
struct FormDismissGuard: ViewModifier {
    let hasChanges: Bool
    let discard: () -> Void
    @State private var confirms = false

    func body(content: Content) -> some View {
        content
            .interactiveDismissDisabled(hasChanges)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Schließen", systemImage: "xmark") {
                        if hasChanges { confirms = true } else { discard() }
                    }
                    .confirmationDialog("Änderungen verwerfen?", isPresented: $confirms, titleVisibility: .visible) {
                        Button("Verwerfen", role: .destructive, action: discard)
                        Button("Weiter bearbeiten", role: .cancel) {}
                    }
                }
            }
    }
}

extension View {
    func formDismissGuard(hasChanges: Bool, discard: @escaping () -> Void) -> some View {
        modifier(FormDismissGuard(hasChanges: hasChanges, discard: discard))
    }
}

// MARK: - Lists and forms

/// Name and value of a list row: readable grey for the value, below each other when the text is large.
struct RowLabeledContentStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.m) {
                configuration.label
                Spacer(minLength: Theme.s)
                value(configuration).multilineTextAlignment(.trailing)
            }
            VStack(alignment: .leading, spacing: Theme.xs) {
                configuration.label
                value(configuration)
            }
        }
    }

    private func value(_ configuration: Configuration) -> some View {
        configuration.content.foregroundStyle(Theme.textSecondary)
    }
}

extension View {
    /// Look of every list and form: prominent section titles and readable values. Rows keep the system size (17 pt).
    func listDesign() -> some View {
        headerProminence(.increased)
            .labeledContentStyle(RowLabeledContentStyle())
    }
}

/// Note below a section, readable on the grey background (the system colour is too light).
struct SectionNote: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.detail)
            .foregroundStyle(Theme.textSecondary)
    }
}
