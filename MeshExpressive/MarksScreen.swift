import SwiftUI

// Оценки: группировка по датам, блок «Можно исправить», индикатор комментария,
// фильтр по формам контроля.
// Android-эталон: ui/screens/MarksScreen.kt (FixableMarksGroupCard,
// DateMarksGroupCard, MarkCommentIndicator, MarksViewMode).

// MARK: - Группировка

struct MarkDayGroup: Identifiable {
    let date: String
    let marks: [Mark]
    var id: String { date }
}

enum MarksGrouping {
    /// Точки и задолженности, которые ещё можно закрыть: точка не сгорела.
    /// Android: `hasPoint && !mark.isPointExpired`, дедуп по id, сортировка
    /// по дате точки (пустые в конце), затем по дате оценки сверху вниз.
    static func fixable(_ marks: [Mark], today: String = DateKeys.day(Date())) -> [Mark] {
        var seen = Set<String>()
        return marks
            .filter { isPointLike($0) && !isExpired($0, today: today) }
            .filter { mark in
                let key = mark.id != 0 ? String(mark.id) : "\(mark.subject_name ?? "")_\(mark.date ?? "")_\(mark.value ?? "")"
                return seen.insert(key).inserted
            }
            .sorted { lhs, rhs in
                let left = lhs.point_date.map { JournalMark.dateOnly($0) } ?? "9999-99-99"
                let right = rhs.point_date.map { JournalMark.dateOnly($0) } ?? "9999-99-99"
                if left != right { return left < right }
                return (lhs.date ?? "") > (rhs.date ?? "")
            }
    }

    static func isPointLike(_ mark: Mark) -> Bool {
        JournalMark(mark).hasPointMarker
    }

    /// Точка сгорела: дата закрытия в прошлом, иначе 14 дней от даты урока.
    static func isExpired(_ mark: Mark, today: String = DateKeys.day(Date())) -> Bool {
        JournalMark(mark).isPointExpired(today: today)
    }

    /// Группы по дате, свежие сверху; внутри дня точки поднимаются наверх.
    static func groups(_ marks: [Mark]) -> [MarkDayGroup] {
        var buckets: [String: [Mark]] = [:]
        for mark in marks {
            let key = String((mark.date ?? "").prefix(10))
            buckets[key, default: []].append(mark)
        }
        return buckets.keys.sorted(by: >).map { key in
            let sorted = buckets[key, default: []].sorted { lhs, rhs in
                let lhsPoint = isPointLike(lhs)
                let rhsPoint = isPointLike(rhs)
                if lhsPoint != rhsPoint { return lhsPoint }
                return lhs.id > rhs.id
            }
            return MarkDayGroup(date: key, marks: sorted)
        }
    }

    static func forms(_ marks: [Mark]) -> [String] {
        var seen = Set<String>()
        return marks.compactMap { mark -> String? in
            let form = mark.control_form_name?.trimmingCharacters(in: .whitespaces) ?? ""
            guard !form.isEmpty, seen.insert(form).inserted else { return nil }
            return form
        }.sorted()
    }

    static func matches(_ mark: Mark, value: String?) -> Bool {
        guard let value else { return true }
        return (mark.value ?? "").replacingOccurrences(of: ",", with: ".") == value
    }
}

// MARK: - Экран

struct MarksScreen: View {
    @EnvironmentObject var diary: Diary
    @AppStorage(StudyPreferences.key) private var preferencesData = Data()
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var privacy = PrivacyModeStore.shared
    @State private var selectedForm: String?
    @State private var onlyFixable = false
    @State private var comments: [Int64: String] = [:]
    @State private var showPeriods = true
    @AppStorage("marks_view_mode") private var viewMode = "subjects"

    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    private var scopedMarks: [Mark] {
        var list: [Mark] = []
        let subjects = diary.scopedSubjects
        for scoped in subjects { list.append(contentsOf: scoped.marks) }
        if subjects.isEmpty { list = diary.marks }
        var seen = Set<Int64>()
        return list.filter { seen.insert($0.id).inserted }
    }

    private var filtered: [Mark] {
        scopedMarks.filter { mark in
            if let selectedForm, mark.control_form_name != selectedForm { return false }
            return true
        }
    }

    private var fixable: [Mark] { MarksGrouping.fixable(filtered) }

    private var groups: [MarkDayGroup] {
        onlyFixable ? MarksGrouping.groups(fixable) : MarksGrouping.groups(filtered)
    }

    var body: some View {
        let _ = preferencesData
        ScrollView {
            LazyVStack(spacing: 12) {
                periodRow
                if diary.selectedPeriod?.id.hasPrefix("fallback_") == true {
                    Label("Даты периода приблизительные: школа не передала подходящий вариант.", systemImage: "info.circle")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Picker("Вид оценок", selection: $viewMode) {
                    Text("Предметы").tag("subjects")
                    Text("Даты").tag("dates")
                }.pickerStyle(.segmented)
                if viewMode == "dates" && !MarksGrouping.forms(scopedMarks).isEmpty { formChips }
                if !fixable.isEmpty { fixableCard.privacyMask(privacy.masksMarks) }
                if viewMode == "subjects" && !onlyFixable {
                    if diary.scopedSubjects.isEmpty {
                        emptyState
                    } else {
                        ForEach(diary.scopedSubjects.sorted { ($0.subject.subject_name ?? "").localizedCaseInsensitiveCompare($1.subject.subject_name ?? "") == .orderedAscending }) { subject in
                            subjectCard(subject).privacyMask(privacy.masksMarks)
                        }
                    }
                } else if groups.isEmpty {
                    emptyState
                } else {
                    ForEach(groups) { group in
                        dayCard(group).privacyMask(privacy.masksMarks)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .background { ExpressiveWallpaperBackground() }
        .navigationTitle("Оценки")
        .refreshable { await diary.refresh() }
        .task(id: "\(diary.student?.id ?? 0)/\(diary.currentSessionGeneration)") {
            await loadComments()
        }
    }

    private func subjectCard(_ scoped: ScopedSubjectSummary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            NavigationLink {
                SubjectDetail(subject: scoped.subject, period: diary.selectedPeriod)
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(scoped.subject.subject_name ?? "Предмет").font(.headline).foregroundStyle(.primary)
                        Text("Оценок: \(scoped.count)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(scoped.averageText).font(.headline.monospacedDigit()).foregroundStyle(palette.primary)
                        Text("средний балл").font(.caption2).foregroundStyle(.secondary)
                        if let final = scoped.finalMark { Text("Итог: \(final)").font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
                    }
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }.buttonStyle(.plain)

            if !scoped.marks.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(Array(scoped.marks.prefix(12))) { mark in
                            NavigationLink { MarkDetailView(markID: mark.id, fallback: mark) } label: {
                                ExpressiveMarkPlaque(value: mark.value, weight: mark.weight)
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
            NavigationLink {
                GradeSimulationView(marks: scoped.marks, subject: scoped.subject)
            } label: {
                Label("Калькулятор оценок", systemImage: "function").font(.caption.weight(.semibold))
            }.buttonStyle(.plain).foregroundStyle(palette.primary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceContainerLow, in: ExpressiveShapes.card)
    }

    @ViewBuilder private var periodRow: some View {
        if !diary.studyPeriods.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(diary.studyPeriods) { period in
                        let chosen = diary.selectedPeriod?.id == period.id
                        Button { diary.selectedPeriodID = period.id } label: {
                            Text(period.shortTitle)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .foregroundStyle(chosen ? palette.onPrimary : Color.secondary)
                                .background(chosen ? palette.primary : palette.secondaryContainer, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(chosen ? [.isSelected] : [])
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var formChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                chip("Все формы", active: selectedForm == nil) { selectedForm = nil }
                ForEach(MarksGrouping.forms(scopedMarks), id: \.self) { form in
                    chip(form, active: selectedForm == form) {
                        selectedForm = selectedForm == form ? nil : form
                    }
                }
            }
        }
    }

    private func chip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(active ? palette.primary : palette.surfaceContainerHigh, in: Capsule())
                .foregroundStyle(active ? palette.onPrimary : .secondary)
        }
        .buttonStyle(.plain)
    }

    private var fixableCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Color(hex: 0xC62828))
                Text("Можно исправить").font(.subheadline.weight(.bold))
                Spacer()
                Text("\(fixable.count) \(fixable.count == 1 ? "оценка" : "оценок")")
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color(hex: 0xC62828).opacity(0.12), in: Capsule())
                    .foregroundStyle(Color(hex: 0xC62828))
                Button {
                    onlyFixable.toggle()
                } label: {
                    Image(systemName: onlyFixable ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                        .foregroundStyle(palette.primary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(onlyFixable ? "Показать все оценки" : "Показать только исправимые")
            }
            ForEach(fixable) { mark in
                NavigationLink {
                    MarkDetailView(markID: mark.id, fallback: mark)
                } label: {
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(mark.subject_name ?? "Предмет").font(.subheadline.weight(.semibold))
                            HStack(spacing: 6) {
                                Text(pointBadgeText(mark))
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color(hex: 0xE65100).opacity(0.14), in: Capsule())
                                    .foregroundStyle(Color(hex: 0xE65100))
                                if let date = mark.date, !date.isEmpty {
                                    Text(readableDate(date)).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                        Spacer(minLength: 6)
                        if let weight = mark.weight, weight > 1, weight != 2 {
                            Text("×\(Int(weight))").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        }
                        ExpressiveMarkPlaque(value: mark.value, weight: nil)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceContainerLow, in: ExpressiveShapes.card)
        .overlay(
            ExpressiveShapes.card.stroke(Color(hex: 0xC62828).opacity(0.22), lineWidth: 1)
        )
    }

    private func dayCard(_ group: MarkDayGroup) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(group.date.isEmpty ? "Без даты" : readableDate(group.date))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(group.marks.count)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            ForEach(group.marks) { mark in
                NavigationLink {
                    MarkDetailView(markID: mark.id, fallback: mark)
                } label: {
                    HStack(spacing: 10) {
                        ExpressiveMarkPlaque(value: mark.value, weight: mark.weight)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(mark.subject_name ?? "Предмет").font(.subheadline.weight(.semibold)).lineLimit(1)
                            if let form = mark.control_form_name, !form.isEmpty {
                                Text(form).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 6)
                        if let comment = mark.comment ?? comments[mark.id], !comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            MarkCommentIndicator()
                        }
                    }
                    .padding(.vertical, 2)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceContainerLow, in: ExpressiveShapes.card)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "tray").font(.title2).foregroundStyle(.secondary)
            Text("Здесь ничего нет").font(.subheadline.weight(.semibold))
            Text(onlyFixable ? "Исправимых оценок нет" : "В выбранном учебном периоде выставленных оценок нет")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
    }

    private func pointBadgeText(_ mark: Mark) -> String {
        if let date = JournalMark(mark).pointDeadline() { return "Точка до \(readableDate(date))" }
        return "Точка"
    }

    /// Комментарии приходят только в деталке оценки, поэтому подтягиваем их
    /// по первым 30 оценкам периода и кешируем на время сеанса экрана.
    private func loadComments() async {
        guard let student = diary.student else { return }
        let candidates = filtered.filter { ($0.comment?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) && comments[$0.id] == nil }.prefix(30)
        for mark in candidates {
            if Task.isCancelled { return }
            guard let (data, _) = try? await diary.requestData(
                "/api/family/mobile/v1/marks/\(mark.id)",
                queryItems: [URLQueryItem(name: "person_id", value: String(student.id))],
                headers: ["client-type": "diary-mobile"]
            ) else { continue }
            if let detail = try? JSONDecoder().decode(MarkDetailDTO.self, from: data),
               let comment = detail.comment?.trimmingCharacters(in: .whitespacesAndNewlines),
               !comment.isEmpty {
                comments[mark.id] = comment
            }
        }
    }
}

// MARK: - Индикатор комментария

/// Облачко комментария рядом с оценкой. Ведёт себя как `MarkCommentIndicator`
/// из Android: сама иконка, без текста.
struct MarkCommentIndicator: View {
    @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        let palette = ExpressivePalette(colorScheme: colorScheme)
        Image(systemName: "text.bubble")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(palette.onPrimaryContainer)
            .frame(width: 26, height: 26)
            .background(palette.secondaryContainer, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .accessibilityLabel("Есть комментарий учителя")
    }
}
