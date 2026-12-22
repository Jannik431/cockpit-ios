import Foundation

nonisolated enum TrainingLogStatus: String, Sendable, CaseIterable {
    case asPlanned = "wie_geplant"
    case adjusted = "angepasst"
    case skipped = "entfallen"

    var title: String {
        switch self {
        case .asPlanned: "wie geplant"
        case .adjusted: "angepasst"
        case .skipped: "entfallen"
        }
    }
}

/// One line of `training_log.csv`: actual values of one planned exercise in one session.
nonisolated struct TrainingLogRow: Sendable, Equatable {
    var day: Date
    var unit: String
    var sessionID: String
    var itemID: String
    var exerciseID: String
    var exerciseName: String
    var role: String?
    var category: String?
    var measure: String
    var targetSets: Int?
    var targetReps: String?
    var targetRIR: String?
    var targetValue: Double?
    var value: Double?
    var reps: [Int] = []
    var rirLastSet: Int?
    var setsDone: Int?
    var status: TrainingLogStatus
    var note: String?
    var source = "app"
    var recordedAt: Date

    var e1rm: Double? { TrainingLog.e1rm(value: value, reps: reps, rir: rirLastSet, measure: measure) }
}

/// What to do next time, from the plan's progression rule.
nonisolated enum ProgressionAdvice: Sendable, Equatable {
    case increase(to: Double, step: Double)
    case hold(at: Double)
}

/// `training_log.csv` (docs/plan-format.md): building, parsing and the small calculations around it.
nonisolated enum TrainingLog {
    static let schemaVersion = 1
    static let fileName = "training_log.csv"
    static let columns = [
        "datum", "einheit", "session_id", "item_id", "uebung_id", "uebung", "rolle", "kategorie", "mass",
        "soll_saetze", "soll_wdh", "soll_rir", "soll_wert", "ist_wert", "wdh", "rir_letzter_satz", "saetze",
        "status", "notiz", "e1rm_kg", "quelle", "erfasst_am", "schema_version",
    ]

    // MARK: Calculations

    /// Estimated 1RM as used in the plan: load × (1 + (reps of the last set + RIR) / 30). Only for kg with reps and RIR.
    static func e1rm(value: Double?, reps: [Int], rir: Int?, measure: String) -> Double? {
        guard measure == PlanMeasure.kg.rawValue, let value, value > 0, let last = reps.last, last > 0, let rir else { return nil }
        return ((value * (1 + Double(last + rir) / 30)) * 10).rounded() / 10
    }

    /// "wie geplant" if load, number of sets, reps and RIR are all within the plan, otherwise "angepasst".
    static func status(value: Double?, reps: [Int], rir: Int?, item: PlanItem, measure: PlanMeasure) -> TrainingLogStatus {
        switch measure {
        case .check:
            return .asPlanned
        case .contacts:
            if let target = item.target, let value, value < target - 0.01 { return .adjusted }
            return .asPlanned
        case .s, .m:
            if let sets = item.sets, reps.count != sets { return .adjusted }
            if let target = item.target, reps.contains(where: { Double($0) < target - 0.01 }) { return .adjusted }
            return .asPlanned
        case .kg, .reps, .band:
            if measure == .kg, let target = item.target, let value, abs(value - target) > 0.01 { return .adjusted }
            if let sets = item.sets, reps.count != sets { return .adjusted }
            if let range = item.reps {
                if let min = range.min, reps.contains(where: { Double($0) < min }) { return .adjusted }
                if let max = range.max, reps.contains(where: { Double($0) > max }) { return .adjusted }
            }
            if let range = item.rir, let rir {
                if let min = range.min, Double(rir) < min { return .adjusted }
                if let max = range.max, Double(rir) > max { return .adjusted }
            }
            return .asPlanned
        }
    }

    /// The plan rule "upper reps at the target RIR → +step": all sets at least `reps_top` and the RIR of the last
    /// set at least `rir_min`. `nil` without a rule or without values.
    static func advice(progression: PlanProgression?, value: Double?, reps: [Int], rir: Int?, targetSets: Int?) -> ProgressionAdvice? {
        guard let progression, let top = progression.repsTop, let value, !reps.isEmpty else { return nil }
        let enoughSets = targetSets.map { reps.count >= $0 } ?? true
        let allTop = enoughSets && reps.allSatisfy { $0 >= top }
        let rirReached = progression.rirMin.map { min in rir.map { Double($0) >= min } ?? false } ?? true
        if allTop, rirReached, let step = progression.stepKg, step > 0 {
            return .increase(to: value + step, step: step)
        }
        return .hold(at: value)
    }

    // MARK: CSV

    static func csv(_ rows: [TrainingLogRow], calendar: Calendar = .current) -> String {
        let timestamp = ISO8601DateFormatter()
        timestamp.timeZone = calendar.timeZone
        timestamp.formatOptions = [.withInternetDateTime]

        var lines = [columns.joined(separator: ",")]
        for row in rows {
            let fields: [String?] = [
                CSVExport.date(row.day, calendar: calendar), row.unit, row.sessionID, row.itemID, row.exerciseID,
                row.exerciseName, row.role, row.category, row.measure,
                row.targetSets.map(String.init), row.targetReps, row.targetRIR, row.targetValue.map(number),
                row.value.map(number), row.reps.isEmpty ? nil : row.reps.map(String.init).joined(separator: "|"),
                row.rirLastSet.map(String.init), row.setsDone.map(String.init), row.status.rawValue, row.note,
                row.e1rm.map(number), row.source, timestamp.string(from: row.recordedAt), String(schemaVersion),
            ]
            lines.append(fields.map { CSVExport.escape($0 ?? "") }.joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    enum ParseError: LocalizedError, Equatable {
        case missingColumns([String])

        var errorDescription: String? {
            switch self {
            case .missingColumns(let names): "Spalten fehlen: \(names.joined(separator: ", "))"
            }
        }
    }

    /// Reads a log written by this or a later version (unknown columns are ignored). Rows without date,
    /// item or exercise are skipped.
    static func parse(_ text: String, calendar: Calendar = .current) throws -> [TrainingLogRow] {
        let records = CSVParser.records(text)
        guard let header = records.first else { return [] }
        let index = Dictionary(header.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let required = ["datum", "einheit", "session_id", "item_id", "uebung_id", "status"]
        let missing = required.filter { index[$0] == nil }
        guard missing.isEmpty else { throw ParseError.missingColumns(missing) }

        let timestamp = ISO8601DateFormatter()
        timestamp.formatOptions = [.withInternetDateTime]

        return records.dropFirst().compactMap { record in
            func field(_ name: String) -> String? {
                guard let column = index[name], column < record.count else { return nil }
                let value = record[column].trimmingCharacters(in: .whitespaces)
                return value.isEmpty ? nil : value
            }
            guard let date = field("datum").flatMap({ PlanDate.day($0, calendar: calendar) }),
                  let itemID = field("item_id"), let exerciseID = field("uebung_id") else { return nil }
            return TrainingLogRow(
                day: date,
                unit: field("einheit") ?? "",
                sessionID: field("session_id") ?? "",
                itemID: itemID,
                exerciseID: exerciseID,
                exerciseName: field("uebung") ?? exerciseID,
                role: field("rolle"),
                category: field("kategorie"),
                measure: field("mass") ?? PlanMeasure.kg.rawValue,
                targetSets: field("soll_saetze").flatMap { Int($0) },
                targetReps: field("soll_wdh"),
                targetRIR: field("soll_rir"),
                targetValue: field("soll_wert").flatMap { Double($0) },
                value: field("ist_wert").flatMap { Double($0) },
                reps: field("wdh").map { $0.split(separator: "|").compactMap { Int($0) } } ?? [],
                rirLastSet: field("rir_letzter_satz").flatMap { Int($0) },
                setsDone: field("saetze").flatMap { Int($0) },
                status: field("status").flatMap(TrainingLogStatus.init(rawValue:)) ?? .adjusted,
                note: field("notiz"),
                source: field("quelle") ?? "import",
                recordedAt: field("erfasst_am").flatMap { timestamp.date(from: $0) } ?? date
            )
        }
    }

    /// Range as in the CSV: "3-5", "2", "1+".
    static func range(_ range: PlanRange?) -> String? {
        guard let range else { return nil }
        switch (range.min, range.max) {
        case let (min?, max?) where min == max: return number(min)
        case let (min?, max?): return "\(number(min))-\(number(max))"
        case let (min?, nil): return "\(number(min))+"
        case let (nil, max?): return "0-\(number(max))"
        case (nil, nil): return nil
        }
    }

    private static func number(_ value: Double) -> String { CSVExport.number(value, maxDecimals: 2) }
}

/// Minimal RFC 4180 reader: commas, quoted fields with commas, quotes and line breaks.
nonisolated enum CSVParser {
    static func records(_ text: String) -> [[String]] {
        var records: [[String]] = []
        var record: [String] = []
        var field = ""
        var inQuotes = false
        var iterator = text.makeIterator()
        var pending: Character?

        while let char = pending ?? iterator.next() {
            pending = nil
            if inQuotes {
                if char == "\"" {
                    if let next = iterator.next() {
                        if next == "\"" { field.append("\"") } else { inQuotes = false; pending = next }
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(char)
                }
                continue
            }
            switch char {
            case "\"": inQuotes = true
            case ",": record.append(field); field = ""
            case "\n", "\r\n":
                record.append(field); field = ""
                if !(record.count == 1 && record[0].isEmpty) { records.append(record) }
                record = []
            case "\r": break
            default: field.append(char)
            }
        }
        if !field.isEmpty || !record.isEmpty {
            record.append(field)
            records.append(record)
        }
        return records
    }
}
