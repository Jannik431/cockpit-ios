import SwiftUI
import UIKit

/// Row of tappable options. Tapping the selected option again clears it (unanswered stays `nil`).
struct OptionButtons: View {
    let options: [String]
    @Binding var selection: Int?

    var body: some View {
        HStack(spacing: Theme.xs) {
            ForEach(options.indices, id: \.self) { index in
                let selected = selection == index
                Button {
                    selection = selected ? nil : index
                } label: {
                    Text(options[index])
                        .font(.bodyText.weight(.medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: Theme.touch)
                        .foregroundStyle(selected ? Color.white : Theme.text)
                        .background(selected ? Theme.primaryFill : Theme.control,
                                    in: .rect(cornerRadius: Theme.controlRadius))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

/// Grid of toggles for multiple choice.
struct MultiChoiceButtons: View {
    let options: [String]
    @Binding var selection: Set<Int>

    var body: some View {
        // Two equal columns, same font size for every option (no shrinking of long words), left-aligned.
        LazyVGrid(columns: [GridItem(.flexible(), spacing: Theme.s), GridItem(.flexible(), spacing: Theme.s)], spacing: Theme.s) {
            ForEach(options.indices, id: \.self) { index in
                let selected = selection.contains(index)
                Button {
                    if selected { selection.remove(index) } else { selection.insert(index) }
                } label: {
                    HStack(spacing: Theme.s) {
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .font(.bodyText)
                            .foregroundStyle(selected ? Color.white : Theme.textSecondary)
                        Text(options[index])
                            .font(.bodyText.weight(.medium))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: Theme.touch, alignment: .leading)
                    .foregroundStyle(selected ? Color.white : Theme.text)
                    .background(selected ? Theme.primaryFill : Theme.control,
                                in: .rect(cornerRadius: Theme.controlRadius))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

/// Integer scale: tap a value or drag sideways. While unanswered (`nil`) there is no thumb, only the
/// steps, so nothing looks answered and nothing is stored by accident.
struct ScaleSlider: View {
    let range: ClosedRange<Int>
    @Binding var value: Int?
    let low: String
    let high: String

    private static let thumb: CGFloat = 28
    @Environment(\.isRenderedOffscreen) private var isRenderedOffscreen

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            GeometryReader { geometry in
                let width = geometry.size.width
                ZStack(alignment: .topLeading) {
                    Capsule()
                        .fill(Theme.track)
                        .frame(height: 8)
                        .offset(y: 18)
                    if let value {
                        Capsule()
                            .fill(Theme.primary)
                            .frame(width: position(of: value, width: width), height: 8)
                            .offset(y: 18)
                    }
                    ForEach(Array(range), id: \.self) { step in
                        let x = position(of: step, width: width)
                        Circle()
                            .fill((value ?? range.lowerBound - 1) >= step ? Theme.cardBackground : Theme.series2)
                            .frame(width: 4, height: 4)
                            .position(x: x, y: 22)
                        Text("\(step)")
                            .font(.detail.weight(step == value ? .bold : .regular))
                            .foregroundStyle(step == value ? Theme.text : Theme.textSecondary)
                            .fixedSize()
                            .position(x: x, y: 49)
                    }
                    if let value {
                        Circle()
                            .fill(Theme.primaryFill)
                            .overlay(Circle().strokeBorder(Theme.cardBackground, lineWidth: 3))
                            .frame(width: Self.thumb, height: Self.thumb)
                            .position(x: position(of: value, width: width), y: 22)
                    }
                }
                .overlay {
                    // ImageRenderer cannot draw UIKit views.
                    if !isRenderedOffscreen {
                        ScaleTouchArea { x in
                            let step = step(at: x, width: width)
                            if step != value { value = step }
                        }
                    }
                }
            }
            .frame(height: 60)
            // Eleven numbers side by side: beyond this size they would overlap. The value is repeated above.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)

            HStack {
                Text(low)
                Spacer()
                Text(high)
            }
            .font(.detail)
            .foregroundStyle(Theme.textSecondary)
        }
        .animation(.snappy(duration: 0.15), value: value)
        .sensoryFeedback(.selection, trigger: value)
        .accessibilityElement()
        .accessibilityLabel("\(low) bis \(high)")
        .accessibilityValue(value.map(String.init) ?? "offen")
        .accessibilityAdjustableAction { direction in
            let current = value ?? range.lowerBound - 1
            switch direction {
            case .increment: value = min(current + 1, range.upperBound)
            case .decrement: value = max(current - 1, range.lowerBound)
            @unknown default: break
            }
        }
    }

    private func position(of step: Int, width: CGFloat) -> CGFloat {
        let inset = Self.thumb / 2
        let fraction = CGFloat(step - range.lowerBound) / CGFloat(max(range.count - 1, 1))
        return inset + fraction * (width - 2 * inset)
    }

    private func step(at x: CGFloat, width: CGFloat) -> Int {
        let inset = Self.thumb / 2
        let fraction = min(max((x - inset) / max(width - 2 * inset, 1), 0), 1)
        return range.lowerBound + Int((fraction * CGFloat(range.count - 1)).rounded())
    }
}

/// Reports taps and horizontal drags. A SwiftUI `DragGesture` keeps the surrounding form from scrolling when the
/// finger lands on the scale; this recognizer fails on vertical movement, so the form gets the touch.
private struct ScaleTouchArea: UIViewRepresentable {
    let onTouch: (CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onTouch: onTouch) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.moved))
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped)))
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.onTouch = onTouch
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onTouch: (CGFloat) -> Void

        init(onTouch: @escaping (CGFloat) -> Void) { self.onTouch = onTouch }

        @objc func moved(_ pan: UIPanGestureRecognizer) {
            guard pan.state == .began || pan.state == .changed else { return }
            onTouch(pan.location(in: pan.view).x)
        }

        @objc func tapped(_ tap: UITapGestureRecognizer) {
            onTouch(tap.location(in: tap.view).x)
        }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let movement = pan.translation(in: pan.view)
            return abs(movement.x) > abs(movement.y)
        }
    }
}

/// Renders one catalog question and edits its answer.
struct QuestionRow: View {
    let question: Question
    @Binding var answer: AnswerValue?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(question.title)
                    .font(.bodyText.weight(.medium))
                Spacer()
                if let valueText {
                    Text(valueText)
                        .font(.cardTitle)
                        .foregroundStyle(Theme.primary)
                } else if question.optional {
                    Text("Optional")
                        .font(.detail)
                        .foregroundStyle(Theme.textSecondary)
                } else if isScale {
                    Text("Offen")
                        .font(.detail)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            control
            if let hint = question.hint {
                Text(hint)
                    .font(.detail)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.vertical, 4)
    }

    private var isScale: Bool {
        switch question.kind {
        case .scale, .pain: true
        default: false
        }
    }

    /// Current value next to the title for slider questions.
    private var valueText: String? {
        guard let value = answer?.intValue else { return nil }
        switch question.kind {
        case .scale: return "\(value)"
        case .pain: return "\(value) · \(QuestionCatalog.painLabel(value))"
        default: return nil
        }
    }

    @ViewBuilder
    private var control: some View {
        switch question.kind {
        case .scale(let range, let low, let high):
            ScaleSlider(range: range, value: intBinding, low: low, high: high)

        case .pain:
            ScaleSlider(range: 0...10, value: intBinding, low: "keine", high: "stärkste vorstellbar")

        case .choice(let options):
            OptionButtons(options: options, selection: intBinding)

        case .multiChoice(let options):
            MultiChoiceButtons(options: options, selection: Binding(
                get: { Set(answer?.listValue ?? []) },
                set: { answer = $0.isEmpty ? nil : .list($0.sorted()) }
            ))

        case .yesNo:
            OptionButtons(options: ["Ja", "Nein"], selection: Binding(
                get: { answer?.boolValue.map { $0 ? 0 : 1 } },
                set: { answer = $0.map { .bool($0 == 0) } }
            ))

        case .number(let unit, let range):
            NumberField(unit: unit, range: range, answer: $answer)

        case .count(let one, let many, let range, let noneLabel, let someLabel):
            CountControl(one: one, many: many, range: range, noneLabel: noneLabel, someLabel: someLabel, answer: $answer)

        case .time:
            TimeMenu(answer: $answer)
        }
    }

    private var intBinding: Binding<Int?> {
        Binding(get: { answer?.intValue }, set: { answer = $0.map { .int($0) } })
    }
}

private struct NumberField: View {
    let unit: String
    let range: ClosedRange<Double>
    @Binding var answer: AnswerValue?
    @State private var text = ""

    var body: some View {
        HStack {
            TextField("–", text: $text)
                .keyboardType(.decimalPad)
                .font(.cardTitle)
            Text(unit)
                .foregroundStyle(Theme.textSecondary)
        }
        .onAppear {
            text = answer?.doubleValue.map { ExplorerFormat.number($0) } ?? ""
        }
        .onChange(of: text) { _, newValue in
            let normalized = newValue.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
            if let value = Double(normalized), range.contains(value) {
                answer = .double(value)
            } else {
                answer = nil
            }
        }
        if !text.isEmpty, answer == nil {
            Text("Wert zwischen \(ExplorerFormat.number(range.lowerBound)) und \(ExplorerFormat.number(range.upperBound)) \(unit) eingeben.")
                .font(.detail)
                .foregroundStyle(StatusTone.caution.text)
        }
    }
}

/// "Kein Alkohol" / "Alkohol getrunken", then the number (from 1 up).
private struct CountControl: View {
    let one: String
    let many: String
    let range: ClosedRange<Int>
    let noneLabel: String
    let someLabel: String
    @Binding var answer: AnswerValue?

    var body: some View {
        OptionButtons(options: [noneLabel, someLabel], selection: Binding(
            get: { answer?.intValue.map { $0 == range.lowerBound ? 0 : 1 } },
            set: { choice in
                switch choice {
                case 0: answer = .int(range.lowerBound)
                case 1: answer = .int(max(answer?.intValue ?? 0, range.lowerBound + 1))
                default: answer = nil
                }
            }
        ))

        if let value = answer?.intValue, value > range.lowerBound {
            HStack(spacing: Theme.l) {
                RoundButton(systemImage: "minus") { answer = .int(value - 1) }
                    .disabled(value <= range.lowerBound + 1)
                    .opacity(value <= range.lowerBound + 1 ? 0.4 : 1)
                Text("\(value) \(value == 1 ? one : many)")
                    .font(.cardTitle)
                    .frame(maxWidth: .infinity)
                RoundButton(systemImage: "plus") { answer = .int(value + 1) }
                    .disabled(value >= range.upperBound)
                    .opacity(value >= range.upperBound ? 0.4 : 1)
            }
            .padding(.top, 4)
        }
    }
}

/// One tap opens the list of times (30-minute steps), one tap picks.
private struct TimeMenu: View {
    @Binding var answer: AnswerValue?

    private static let slots = Array(stride(from: 5 * 60, through: 23 * 60 + 30, by: 30))

    var body: some View {
        HStack {
            Picker("Uhrzeit", selection: Binding(
                get: { answer?.minutes },
                set: { answer = $0.map { .time($0) } }
            )) {
                Text("Uhrzeit wählen").tag(Int?.none)
                ForEach(Self.slots, id: \.self) { minutes in
                    Text(String(format: "%02d:%02d Uhr", minutes / 60, minutes % 60)).tag(Int?.some(minutes))
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
            Spacer()
        }
    }
}
