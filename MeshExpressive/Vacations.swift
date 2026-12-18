import SwiftUI

struct PeriodScheduleItemDTO: Decodable, Equatable {
    let date: String?
    let type: String?
    let title: String?
}

struct VacationPeriodInfo: Identifiable, Equatable {
    let title: String
    let startDate: String
    let endDate: String
    let daysTotal: Int

    var id: String { "\(startDate)-\(endDate)-\(title)" }

    func isCurrent(on date: Date = Date(), timeZone: TimeZone = .autoupdatingCurrent) -> Bool {
        let today = SchoolWeek.key(date, timeZone: timeZone)
        return today >= startDate && today <= endDate
    }

    func isUpcoming(on date: Date = Date(), timeZone: TimeZone = .autoupdatingCurrent) -> Bool {
        let today = SchoolWeek.key(date, timeZone: timeZone)
        return today < startDate
    }

    func daysUntilStart(on date: Date = Date(), timeZone: TimeZone = .autoupdatingCurrent) -> Int? {
        let today = SchoolWeek.key(date, timeZone: timeZone)
        guard today < startDate else { return nil }
        return VacationSchedule.daysBetween(from: today, to: startDate)
    }
}

enum VacationSchedule {
    static func academicYearBounds(for date: Date = Date(), timeZone: TimeZone = .autoupdatingCurrent) -> (from: String, to: String, label: String) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let year = calendar.component(.year, from: date)
        let month = calendar.component(.month, from: date)
        let startYear = month >= 8 ? year : year - 1
        return ("\(startYear)-09-01", "\(startYear + 1)-05-31", "\(startYear)/\(startYear + 1)")
    }

    static func calculate(from items: [PeriodScheduleItemDTO]) -> [VacationPeriodInfo] {
        let vacationDays = items.filter { item in
            let type = item.type?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? "workday"
            let title = item.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return type == "vacation" || title.localizedCaseInsensitiveContains("каникул")
        }
        guard !vacationDays.isEmpty else { return [] }

        var groups: [[(date: String, title: String)]] = []
        var current: [(date: String, title: String)] = []

        for item in vacationDays {
            let day = String((item.date ?? "").prefix(10))
            guard day.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil else { continue }
            let title = item.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            if let last = current.last {
                let diff = daysBetween(from: last.date, to: day) ?? 0
                let sameOrVacation = title == last.title || title.localizedCaseInsensitiveContains("каникул")
                if diff <= 2 && sameOrVacation {
                    current.append((day, title))
                } else {
                    groups.append(current)
                    current = [(day, title)]
                }
            } else {
                current.append((day, title))
            }
        }
        if !current.isEmpty { groups.append(current) }

        return groups.compactMap { group in
            guard let first = group.first, let last = group.last else { return nil }
            let title = first.title.isEmpty ? "Каникулы" : first.title
            return VacationPeriodInfo(title: title, startDate: first.date, endDate: last.date, daysTotal: group.count)
        }
    }

    static func activeOrUpcoming(from vacations: [VacationPeriodInfo], on date: Date = Date(), timeZone: TimeZone = .autoupdatingCurrent) -> VacationPeriodInfo? {
        let today = SchoolWeek.key(date, timeZone: timeZone)
        return vacations.first { $0.endDate >= today } ?? vacations.first
    }

    static func formatRange(start: String, end: String) -> String {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        guard let d1 = parser.date(from: String(start.prefix(10))),
              let d2 = parser.date(from: String(end.prefix(10))) else {
            return "\(start) – \(end)"
        }
        let fStart = DateFormatter()
        fStart.locale = Locale(identifier: "ru_RU")
        fStart.dateFormat = "d MMMM"
        let fEnd = DateFormatter()
        fEnd.locale = Locale(identifier: "ru_RU")
        fEnd.dateFormat = "d MMMM yyyy"
        return "\(fStart.string(from: d1)) – \(fEnd.string(from: d2))"
    }

    fileprivate static func daysBetween(from start: String, to end: String) -> Int? {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = TimeZone(secondsFromGMT: 0)
        parser.dateFormat = "yyyy-MM-dd"
        guard let d1 = parser.date(from: start), let d2 = parser.date(from: end) else { return nil }
        return Calendar(identifier: .gregorian).dateComponents([.day], from: d1, to: d2).day
    }
}

extension Diary {
    func refreshVacations() async {
        guard let student else { return }
        let targetID = student.id
        let bounds = VacationSchedule.academicYearBounds()
        let query = ["student_id": String(targetID), "from": bounds.from, "to": bounds.to]
        vacationsLoading = true
        defer { if self.student?.id == targetID { vacationsLoading = false } }

        do {
            let items: [PeriodScheduleItemDTO]
            do {
                items = try await get("periods_schedules", query: query)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                items = try await get("/api/family/web/v1/periods_schedules", query: query)
            }
            guard self.student?.id == targetID, !Task.isCancelled else { return }
            vacations = VacationSchedule.calculate(from: items)
            vacationsError = nil
        } catch is CancellationError {
            return
        } catch {
            guard self.student?.id == targetID, !Task.isCancelled else { return }
            vacationsError = error.localizedDescription
        }
    }
}

struct VacationsBannerRow: View {
    @EnvironmentObject var diary: Diary
    @Binding var showSheet: Bool

    var body: some View {
        let active = VacationSchedule.activeOrUpcoming(from: diary.vacations)
        Button { showSheet = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "sun.max.fill")
                    .font(.title3)
                    .foregroundStyle(.orange)
                    .frame(width: 34, height: 34)
                    .background(Color.orange.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(active?.title ?? "Каникулы")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    if let active {
                        Text(VacationSchedule.formatRange(start: active.startDate, end: active.endDate))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if diary.vacationsLoading {
                        Text("Загрузка учебного календаря…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if diary.vacationsError != nil {
                        Text("Не удалось загрузить календарь каникул")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Учебный календарь \(VacationSchedule.academicYearBounds().label)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if let active {
                    if active.isCurrent() {
                        Text("Сейчас")
                            .font(.caption.bold())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.green, in: Capsule())
                            .foregroundStyle(.white)
                    } else if let days = active.daysUntilStart(), days > 0 {
                        Text("\(days) дн.")
                            .font(.caption.bold())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.accentColor.opacity(0.14), in: Capsule())
                            .foregroundStyle(Color.accentColor)
                    }
                }
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }
}

struct VacationsSheetView: View {
    @EnvironmentObject var diary: Diary
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Учебный год \(VacationSchedule.academicYearBounds().label)") {
                    if diary.vacationsLoading && diary.vacations.isEmpty {
                        ProgressView("Загрузка каникул")
                    } else if let error = diary.vacationsError, diary.vacations.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Календарь каникул не загрузился. \(error)")
                                .foregroundStyle(.secondary)
                            Button("Повторить") {
                                Task { await diary.refreshVacations() }
                            }
                        }
                    } else if diary.vacations.isEmpty {
                        Text("Каникулы в учебном календаре не указаны.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(diary.vacations) { vac in
                            HStack(alignment: .center, spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(vac.title).font(.headline)
                                    Text(VacationSchedule.formatRange(start: vac.startDate, end: vac.endDate))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 3) {
                                    if vac.isCurrent() {
                                        Text("Сейчас")
                                            .font(.caption.bold())
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(Color.green, in: Capsule())
                                            .foregroundStyle(.white)
                                    } else if let days = vac.daysUntilStart(), days > 0 {
                                        Text("через \(days) дн.")
                                            .font(.caption.bold())
                                            .foregroundStyle(Color.accentColor)
                                    }
                                    Text("\(vac.daysTotal) дн.")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }
            }
            .expressiveListStyle()
            .navigationTitle("Каникулы")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
            .refreshable { await diary.refreshVacations() }
        }
    }
}
