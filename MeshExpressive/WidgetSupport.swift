import Foundation

// Сборка снимка из состояния Diary. Вызывается после обновления недели,
// оценок и питания; расширение виджета читает его из App Group.

extension WidgetSnapshot {
    @MainActor
    static func make(diary: Diary, now: Date = Date(), preferences: StudyPreferences = .load()) -> WidgetSnapshot {
        let student = diary.student
        let first = student?.first_name?.trimmingCharacters(in: .whitespaces) ?? ""
        let last = student?.last_name?.trimmingCharacters(in: .whitespaces) ?? ""
        let studentName = first.isEmpty ? "Дневник" : (last.isEmpty ? first : "\(first) \(last.prefix(1)).")
        let className = student?.class_name ?? ""

        let marks = diary.scopedSubjects.compactMap {
            Double($0.averageText.replacingOccurrences(of: ",", with: "."))
        }.filter { $0 > 0 }
        let average = marks.isEmpty ? "—" : String(format: "%.2f", marks.reduce(0, +) / Double(marks.count))

        let balance: String
        if let value = diary.mealBalance?.balance {
            balance = String(format: "%.2f ₽", Double(value) / 100)
        } else {
            balance = "—"
        }

        let nowKey = SchoolWeek.key(now)
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.dateFormat = "HH:mm"
        let currentTime = clock.string(from: now)

        let today = preferences.visibleLessons(diary.lessons)
            .filter { $0.dayKey == nowKey && $0.cancelled != true }
            .sorted { ($0.begin_time ?? "") < ($1.begin_time ?? "") }

        func map(_ lesson: Lesson) -> WidgetLesson {
            WidgetLesson(
                id: "\(lesson.subject_name ?? "")-\(lesson.begin_time ?? "")",
                subject: lesson.subject_name ?? "Занятие",
                time: [lesson.begin_time, lesson.end_time].compactMap { $0 }.joined(separator: "–"),
                room: lesson.room_name ?? ""
            )
        }

        let upcoming = today.filter { lesson in
            guard let end = lesson.end_time, !end.isEmpty else { return true }
            return end > currentTime
        }
        let next = upcoming.first.map(map)
        let following = Array(upcoming.dropFirst().prefix(2)).map(map)

        let active = diary.homeworks.filter {
            $0.is_done != true && ($0.dueDay ?? "9999-99-99") >= nowKey
        }
        var subjects: [String] = []
        for homework in active {
            let name = homework.subject_name?.trimmingCharacters(in: .whitespaces) ?? ""
            if !name.isEmpty, !subjects.contains(name) { subjects.append(name) }
        }

        let currentWeek = student.map { WeekRequest(student: $0.id, monday: SchoolWeek(containing: now).startKey) }
        return WidgetSnapshot(
            studentName: studentName,
            className: className,
            average: average,
            mealBalance: balance,
            nextLesson: next,
            followingLessons: following,
            homeworkCount: active.count,
            homeworkSubjects: Array(subjects.prefix(3)),
            updatedAt: now,
            homeworkLoaded: currentWeek != nil && diary.loadedHomework == currentWeek && diary.homeworkListError == nil
        )
    }
}

extension Diary {
    func publishWidgetSnapshot() {
        WidgetStore.save(WidgetSnapshot.make(diary: self))
    }
}
