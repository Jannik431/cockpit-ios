import SwiftData
import SwiftUI

/// Morning or evening check-in for one day. Can be saved incomplete; unanswered questions stay empty.
struct CheckInView: View {
    let phase: CheckInPhase
    let day: Date

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var entries: [QuestionnaireEntry]
    @State private var answers: [String: AnswerValue] = [:]
    @State private var note = ""
    @State private var loaded = false
    @State private var initialAnswers: [String: AnswerValue] = [:]
    @State private var initialNote = ""
    @State private var saveError: String?

    init(phase: CheckInPhase, day: Date) {
        self.phase = phase
        self.day = day
        let phaseRaw = phase.rawValue
        _entries = Query(filter: #Predicate<QuestionnaireEntry> { $0.day == day && $0.phase == phaseRaw })
    }

    private var sections: [(title: String, questions: [Question])] {
        var result: [(String, [Question])] = []
        for question in QuestionCatalog.questions(for: phase) where QuestionCatalog.isVisible(question, answers: answers) {
            if let index = result.firstIndex(where: { $0.0 == question.section }) {
                result[index].1.append(question)
            } else {
                result.append((question.section, [question]))
            }
        }
        return result
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                Form {
                    ForEach(sections, id: \.title) { section in
                        Section {
                            ForEach(section.questions) { question in
                                QuestionRow(question: question, answer: binding(for: question.id))
                                    .id(question.id)
                            }
                        } header: {
                            sectionHeader(section.title, questions: section.questions)
                        } footer: {
                            sectionFooter(section.title)
                        }
                    }

                    Section("Notiz") {
                        TextField("Besonderheiten, optional", text: $note, axis: .vertical)
                            .lineLimit(2...5)
                    }
                }
                .listDesign()
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    SaveBar(phase: phase, answers: answers, save: save) { id in
                        withAnimation { proxy.scrollTo(id, anchor: .center) }
                    }
                }
            }
            .navigationTitle(phase.title)
            .navigationBarTitleDisplayMode(.inline)
            .formDismissGuard(hasChanges: answers != initialAnswers || note != initialNote, discard: discard)
            .saveFailureAlert($saveError)
            .onAppear(perform: load)
        }
    }

    @ViewBuilder
    private func sectionHeader(_ title: String, questions: [Question]) -> some View {
        let painQuestions = questions.filter { $0.kind == .pain }
        if painQuestions.isEmpty {
            Text(title)
        } else {
            HStack {
                Text(title)
                Spacer()
                Button("Keine Beschwerden") {
                    for question in painQuestions { answers[question.id] = .int(0) }
                }
                .font(.bodyText.weight(.semibold))
                .frame(minHeight: Theme.touch)
                .textCase(nil)
            }
        }
    }

    @ViewBuilder
    private func sectionFooter(_ title: String) -> some View {
        if title == "Messwerte", QuestionCatalog.weighInWeekdays.contains(Calendar.current.component(.weekday, from: day)) {
            Text("Heute ist ein Wiegetag: morgens nach dem Aufstehen, vor dem Frühstück.")
        }
    }

    private func binding(for id: String) -> Binding<AnswerValue?> {
        Binding(get: { answers[id] }, set: { answers[id] = $0 })
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let entry = entries.first {
            answers = entry.answers
            note = entry.note ?? ""
        }
        initialAnswers = answers
        initialNote = note
    }

    private func save() {
        let entry = entries.first ?? {
            let new = QuestionnaireEntry(day: day, phase: phase)
            context.insert(new)
            return new
        }()
        entry.save(answers: answers, note: note)
        if let message = context.saveMessage() {
            saveError = message
            return
        }
        Haptics.success()
        dismiss()
    }

    /// Also drops an entry whose saving failed before.
    private func discard() {
        if context.hasChanges { context.rollback() }
        dismiss()
    }
}

/// Bottom bar: how much is answered, a jump to the first open question, and saving.
private struct SaveBar: View {
    let phase: CheckInPhase
    let answers: [String: AnswerValue]
    let save: () -> Void
    let jump: (String) -> Void

    var body: some View {
        let required = QuestionCatalog.questions(for: phase).filter { !$0.optional && QuestionCatalog.isVisible($0, answers: answers) }
        let missing = QuestionCatalog.missing(answers, phase: phase)

        ActionBar {
            VStack(spacing: Theme.s) {
                if let first = missing.first {
                    Button { jump(first.id) } label: {
                        HStack(spacing: Theme.s) {
                            Text("\(required.count - missing.count) von \(required.count) beantwortet")
                                .foregroundStyle(Theme.textSecondary)
                            Spacer(minLength: Theme.s)
                            Text("Offen: \(first.title)")
                                .fontWeight(.semibold)
                                .foregroundStyle(Theme.primary)
                                .lineLimit(1)
                        }
                        .font(.detail)
                        .frame(minHeight: Theme.touch)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, -Theme.s)
                    .accessibilityHint("Springt zur offenen Frage")
                }
                Button("Speichern", action: save)
                    .buttonStyle(.primaryAction)
            }
        }
    }
}
