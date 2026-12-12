import SwiftUI

struct SubjectPeriodDTO: Codable {
    let title: String?
    let value: String?
    let fixed_value: String?
    let count: Int?
    let start: String?
    let end: String?
    let start_iso: String?
    let end_iso: String?
    let marks: [Mark]?
}

struct CorePeriodsWrapperDTO: Decodable {
    let periods: [CorePeriodDTO]?
}

struct CorePeriodDTO: Decodable, Hashable {
    let id: Int64?
    let name: String?
    let begin_date: String?
    let end_date: String?
    let is_vacation: Bool?
}

struct StudyPeriodOption: Identifiable, Hashable {
    let id: String
    let title: String
    let shortTitle: String
    let startDate: String
    let endDate: String
    let isCurrent: Bool
}

struct ScopedSubjectSummary: Identifiable {
    let subject: SubjectAverage
    let averageText: String
    let finalMark: String?
    let marks: [Mark]
    let count: Int
    var id: String { subject.id }

    func applyingAverageMode(weighted: Bool, today: String = SchoolWeek.key(Date())) -> ScopedSubjectSummary {
        guard !weighted else { return self }
        let marksAvailable = count <= marks.count
        let valid = marks.map(JournalMark.init).compactMap { mark -> Int? in
            guard !mark.hasPointMarker || mark.isPointExpired(today: today) else { return nil }
            let value = mark.effectiveValue(today: today)
            return (2...5).contains(value) ? value : nil
        }
        let average: String
        if !marksAvailable { average = "—" }
        else if valid.isEmpty { average = averageText }
        else { average = String(format: "%.2f", Double(valid.reduce(0, +)) / Double(valid.count)) }
        return ScopedSubjectSummary(subject: subject, averageText: average, finalMark: finalMark, marks: marks, count: count)
    }
}

enum StudyPeriodResolver {
    static func applyMode(_ mode: StudyPeriodMode, periods: [StudyPeriodOption], today: String) -> [StudyPeriodOption] {
        guard let keyword = mode.keyword else { return periods }
        let matches = periods.filter { $0.title.lowercased().contains(keyword) }
        if !matches.isEmpty {
            let current = matches.firstIndex { !$0.startDate.isEmpty && $0.startDate <= today && today <= $0.endDate }
                ?? matches.lastIndex { !$0.startDate.isEmpty && $0.startDate <= today } ?? 0
            return matches.enumerated().map { index, p in
                StudyPeriodOption(id: p.id, title: p.title, shortTitle: p.shortTitle, startDate: p.startDate, endDate: p.endDate, isCurrent: index == current)
            }
        }
        guard today.count >= 7, let year = Int(today.prefix(4)), let month = Int(today.dropFirst(5).prefix(2)), (1...12).contains(month) else { return [] }
        let startYear = month >= 9 ? year : year - 1
        let nextYear = startYear + 1
        let ranges: [(String, String, String, String)]
        switch mode {
        case .semesters:
            ranges = [("1 полугодие", "1 полуг.", "\(startYear)-09-01", "\(startYear)-12-30"), ("2 полугодие", "2 полуг.", "\(nextYear)-01-11", "\(nextYear)-05-31")]
        case .trimesters:
            ranges = [("1 триместр", "1 трим.", "\(startYear)-09-01", "\(startYear)-11-20"), ("2 триместр", "2 трим.", "\(startYear)-11-21", "\(nextYear)-02-20"), ("3 триместр", "3 трим.", "\(nextYear)-02-21", "\(nextYear)-05-31")]
        case .modules:
            ranges = [("1 модуль", "1 мод.", "\(startYear)-09-01", "\(startYear)-10-04"), ("2 модуль", "2 мод.", "\(startYear)-10-12", "\(startYear)-11-15"), ("3 модуль", "3 мод.", "\(startYear)-11-23", "\(startYear)-12-30"), ("4 модуль", "4 мод.", "\(nextYear)-01-11", "\(nextYear)-02-21"), ("5 модуль", "5 мод.", "\(nextYear)-03-01", "\(nextYear)-04-11"), ("6 модуль", "6 мод.", "\(nextYear)-04-19", "\(nextYear)-05-31")]
        case .quarters:
            ranges = [("1 четверть", "1 четв.", "\(startYear)-09-01", "\(startYear)-10-23"), ("2 четверть", "2 четв.", "\(startYear)-11-04", "\(startYear)-12-30"), ("3 четверть", "3 четв.", "\(nextYear)-01-11", "\(nextYear)-03-12"), ("4 четверть", "4 четв.", "\(nextYear)-03-22", "\(nextYear)-05-31")]
        case .auto: return periods
        }
        let current = ranges.firstIndex { $0.2 <= today && today <= $0.3 }
            ?? ranges.lastIndex { $0.2 <= today } ?? 0
        return ranges.enumerated().map { index, p in
            StudyPeriodOption(id: "fallback_\(mode.rawValue)_\(index + 1)", title: p.0, shortTitle: p.1, startDate: p.2, endDate: p.3, isCurrent: index == current)
        }
    }
    static func normalizeDate(_ raw: String?) -> String {
        guard let raw else { return "" }
        let trimmed = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(10))
        guard trimmed.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil else { return "" }
        return trimmed
    }

    static func shortenTitle(_ title: String) -> String {
        let lower = title.lowercased()
        if lower.contains("четверт") { return title.replacingOccurrences(of: "четверть", with: "четв.", options: .caseInsensitive) }
        if lower.contains("триместр") { return title.replacingOccurrences(of: "триместр", with: "трим.", options: .caseInsensitive) }
        if lower.contains("полугоди") { return title.replacingOccurrences(of: "полугодие", with: "полуг.", options: .caseInsensitive) }
        if lower.contains("промежуточ") || lower.contains("годов") { return "Итог" }
        return title
    }

    static func isStudyTitle(_ title: String) -> Bool {
        let lower = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return false }
        return !lower.contains("каникул") && !lower.contains("выходн") && !lower.contains("праздн")
    }

    static func resolve(subjects: [SubjectAverage], corePeriods: [CorePeriodDTO], today: String = SchoolWeek.key(Date())) -> [StudyPeriodOption] {
        var coreByTitle: [String: (id: String, title: String, start: String, end: String)] = [:]
        var coreList: [(id: String, title: String, start: String, end: String)] = []
        for p in corePeriods where p.is_vacation != true {
            let title = p.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard isStudyTitle(title) else { continue }
            let start = normalizeDate(p.begin_date)
            let end = normalizeDate(p.end_date)
            let id = p.id.map(String.init) ?? title
            let key = title.lowercased()
            if coreByTitle[key] == nil {
                let entry = (id: id, title: title, start: start, end: end)
                coreByTitle[key] = entry
                coreList.append(entry)
            }
        }

        var subjectRanges: [String: (title: String, start: String, end: String)] = [:]
        var subjectOrder: [String] = []
        for subj in subjects {
            for p in subj.periods ?? [] {
                let title = p.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard isStudyTitle(title) else { continue }
                let key = title.lowercased()
                let start = normalizeDate(p.start_iso ?? p.start)
                let end = normalizeDate(p.end_iso ?? p.end)
                if let existing = subjectRanges[key] {
                    let minStart = [existing.start, start].filter { !$0.isEmpty }.min() ?? ""
                    let maxEnd = [existing.end, end].filter { !$0.isEmpty }.max() ?? ""
                    subjectRanges[key] = (existing.title, minStart, maxEnd)
                } else {
                    subjectRanges[key] = (title, start, end)
                    subjectOrder.append(key)
                }
            }
            if (subj.periods ?? []).isEmpty, let flatTitle = subj.period?.trimmingCharacters(in: .whitespacesAndNewlines), isStudyTitle(flatTitle) {
                let key = flatTitle.lowercased()
                if subjectRanges[key] == nil {
                    subjectRanges[key] = (flatTitle, normalizeDate(subj.start), normalizeDate(subj.end))
                    subjectOrder.append(key)
                }
            }
        }

        let rawOptions: [(id: String, title: String, start: String, end: String)]
        if !subjectOrder.isEmpty {
            rawOptions = subjectOrder.compactMap { key in
                guard let entry = subjectRanges[key] else { return nil }
                let core = coreByTitle[key]
                let start = entry.start.isEmpty ? (core?.start ?? "") : entry.start
                let end = entry.end.isEmpty ? (core?.end ?? "") : entry.end
                return (id: core?.id ?? entry.title, title: entry.title, start: start, end: end)
            }
        } else {
            rawOptions = coreList
        }

        let sorted = rawOptions.sorted {
            let a = $0.start.isEmpty ? "9999-12-31" : $0.start
            let b = $1.start.isEmpty ? "9999-12-31" : $1.start
            return a < b
        }
        guard !sorted.isEmpty else { return [] }

        let currentIndex = sorted.firstIndex { !$0.start.isEmpty && !$0.end.isEmpty && $0.start <= today && today <= $0.end }
            ?? sorted.lastIndex { !$0.start.isEmpty && $0.start <= today }
            ?? 0

        return sorted.enumerated().map { idx, item in
            StudyPeriodOption(
                id: item.id,
                title: item.title,
                shortTitle: shortenTitle(item.title),
                startDate: item.start,
                endDate: item.end,
                isCurrent: idx == currentIndex
            )
        }
    }

    static func scopeSubject(
        _ subject: SubjectAverage,
        period: StudyPeriodOption?,
        allMarks: [Mark],
        today: String = SchoolWeek.key(Date()),
        latestCompletedPeriodID: String? = nil
    ) -> ScopedSubjectSummary {
        let subjectAllMarks = marksForSubject(subject, from: allMarks)
        guard let period else {
            let baseMarks = subjectAllMarks.isEmpty ? (subject.marks ?? []) : subjectAllMarks
            let avg = subject.average?.trimmingCharacters(in: .whitespacesAndNewlines)
            let final = nonEmpty(subject.fixed_value)
            return ScopedSubjectSummary(
                subject: subject,
                averageText: (avg?.isEmpty == false ? avg! : computedAverage(for: baseMarks, today: today)) ?? "—",
                finalMark: final,
                marks: baseMarks,
                count: max(subject.count ?? 0, baseMarks.count)
            )
        }

        let matching = (subject.periods ?? []).first {
            ($0.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
                .localizedCaseInsensitiveCompare(period.title) == .orderedSame
        }

        let start = normalizeDate(matching?.start_iso ?? matching?.start)
        let end = normalizeDate(matching?.end_iso ?? matching?.end)
        let effStart = start.isEmpty ? period.startDate : start
        let effEnd = end.isEmpty ? period.endDate : end

        let basePeriodMarks = matching?.marks ?? []
        let rangedMarks: [Mark]
        if !effStart.isEmpty && !effEnd.isEmpty {
            rangedMarks = subjectAllMarks.filter { mark in
                let d = normalizeDate(mark.date)
                return !d.isEmpty && d >= effStart && d <= effEnd
            }
        } else if matching == nil && (subject.periods ?? []).isEmpty {
            rangedMarks = subjectAllMarks
        } else {
            rangedMarks = []
        }

        var merged = basePeriodMarks
        var seenIDs = Set(basePeriodMarks.map(\.id).filter { $0 > 0 })
        for mark in rangedMarks {
            if mark.id > 0 {
                if seenIDs.insert(mark.id).inserted { merged.append(mark) }
            } else {
                merged.append(mark)
            }
        }
        merged.sort { ($0.date ?? "") > ($1.date ?? "") }

        let avgText: String
        let extraAdded = merged.count > basePeriodMarks.count
        if !extraAdded, let apiAvg = nonEmpty(matching?.value) {
            avgText = apiAvg
        } else if !extraAdded, matching == nil, (subject.periods ?? []).isEmpty, let apiAvg = nonEmpty(subject.average) {
            avgText = apiAvg
        } else {
            avgText = computedAverage(for: merged, today: today) ?? "—"
        }

        let isCompleted = !period.endDate.isEmpty && period.endDate < today
        let matchesFlatPeriod = subject.period?.trimmingCharacters(in: .whitespacesAndNewlines)
            .localizedCaseInsensitiveCompare(period.title) == .orderedSame
        let finalMark: String?
        if let fixed = nonEmpty(matching?.fixed_value) {
            finalMark = fixed
        } else if (subject.periods ?? []).isEmpty && (matchesFlatPeriod || (isCompleted && (latestCompletedPeriodID == nil || period.id == latestCompletedPeriodID))) {
            finalMark = nonEmpty(subject.fixed_value)
        } else {
            finalMark = nil
        }

        return ScopedSubjectSummary(
            subject: subject,
            averageText: avgText,
            finalMark: finalMark,
            marks: merged,
            count: max(matching?.count ?? 0, merged.count)
        )
    }

    private static func nonEmpty(_ raw: String?) -> String? {
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func computedAverage(for marks: [Mark], today: String) -> String? {
        let valid = marks.compactMap { mark -> (Double, Double)? in
            let journal = JournalMark(mark)
            if journal.hasPointMarker && !journal.isPointExpired(today: today) { return nil }
            let value = JournalMark.parseValue(mark.value) ?? (journal.hasPointMarker ? 2 : 0)
            guard (1...5).contains(value) else { return nil }
            let weight = mark.weight ?? 1
            return weight > 0 ? (value, weight) : nil
        }
        guard !valid.isEmpty else { return nil }
        let sum = valid.reduce(0) { $0 + $1.0 * $1.1 }
        let total = valid.reduce(0) { $0 + $1.1 }
        guard total > 0 else { return nil }
        return String(format: "%.2f", sum / total)
    }
}
