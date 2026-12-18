import SwiftUI
import WidgetKit

// Набор виджетов по мотивам Android Glance: расписание, средний балл, домашка,
// счётчик до урока, сводка, события дня и баланс питания.
// Данные приходят из App Group-снимка, который пишет приложение.

struct MeshWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct MeshWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> MeshWidgetEntry {
        MeshWidgetEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (MeshWidgetEntry) -> Void) {
        completion(MeshWidgetEntry(date: Date(), snapshot: context.isPreview ? (WidgetStore.load() ?? .placeholder) : WidgetStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MeshWidgetEntry>) -> Void) {
        let entry = MeshWidgetEntry(date: Date(), snapshot: WidgetStore.load())
        let next = Calendar.current.date(byAdding: .minute, value: 20, to: Date()) ?? Date().addingTimeInterval(1200)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

/// Счётчик обновляется каждые 5 минут, чтобы минуты до урока не замирали.
struct MeshCountdownProvider: TimelineProvider {
    func placeholder(in context: Context) -> MeshWidgetEntry {
        MeshWidgetEntry(date: Date(), snapshot: .placeholder)
    }
    func getSnapshot(in context: Context, completion: @escaping (MeshWidgetEntry) -> Void) {
        completion(MeshWidgetEntry(date: Date(), snapshot: context.isPreview ? (WidgetStore.load() ?? .placeholder) : WidgetStore.load()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<MeshWidgetEntry>) -> Void) {
        let snapshot = WidgetStore.load()
        let now = Date()
        let entries = stride(from: 0, through: 60, by: 5).map {
            MeshWidgetEntry(date: now.addingTimeInterval(Double($0 * 60)), snapshot: snapshot)
        }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(65 * 60))))
    }
}

// MARK: - Общий каркас

struct MeshWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: MeshWidgetEntry

    var body: some View {
        Group {
            if family == .systemMedium {
                medium
            } else {
                small
            }
        }
        .widgetURL(URL(string: "dnevnik-mes://dashboard"))
        .containerBackgroundCompat()
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 7) {
            header
            Spacer(minLength: 0)
            if let lesson = entry.snapshot?.nextLesson {
                Text(lesson.subject)
                    .font(.headline)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Text(lesson.time)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                if !lesson.room.isEmpty {
                    Text(lesson.room).font(.caption2).foregroundStyle(.secondary)
                }
            } else {
                Text("Уроков нет").font(.headline)
                Text("Расписание на сегодня пустое")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                Image(systemName: "fork.knife").font(.caption2)
                Text(entry.snapshot?.mealBalance ?? "—").font(.caption2.bold())
                Spacer()
                if let count = entry.snapshot?.homeworkCount, count > 0 {
                    Text("ДЗ \(count)").font(.caption2.bold())
                }
            }
            .foregroundStyle(.secondary)
        }
        .padding(2)
    }

    private var medium: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                header
                Spacer(minLength: 0)
                if let lesson = entry.snapshot?.nextLesson {
                    Text(lesson.subject).font(.headline).lineLimit(2)
                    Text(lesson.time).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                } else {
                    Text("Уроков нет").font(.headline)
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Text("Дальше").font(.caption2.bold()).foregroundStyle(.secondary)
                if let following = entry.snapshot?.followingLessons, !following.isEmpty {
                    ForEach(following) { lesson in
                        HStack(spacing: 5) {
                            Text(lesson.time).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                            Text(lesson.subject).font(.caption2).lineLimit(1)
                        }
                    }
                } else {
                    Text("—").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    Image(systemName: "checklist").font(.caption2)
                    Text("ДЗ: \(entry.snapshot?.homeworkCount ?? 0)").font(.caption2.bold())
                    Spacer()
                    Image(systemName: "fork.knife").font(.caption2)
                    Text(entry.snapshot?.mealBalance ?? "—").font(.caption2.bold())
                }
                .foregroundStyle(.secondary)
            }
        }
        .padding(2)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(entry.snapshot?.className.isEmpty == false ? entry.snapshot!.className : "Дневник")
                .font(.caption2.bold())
                .foregroundStyle(Color.accentColor)
            Spacer()
            Text(entry.snapshot?.average ?? "—")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }
}

private extension View {
    @ViewBuilder
    func containerBackgroundCompat() -> some View {
        if #available(iOS 17.0, *) {
            self.containerBackground(for: .widget) {
                LinearGradient(colors: [Color.accentColor.opacity(0.14), Color.clear], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        } else {
            self.background(
                LinearGradient(colors: [Color.accentColor.opacity(0.14), Color.clear], startPoint: .topLeading, endPoint: .bottomTrailing)
            )
        }
    }
}

// MARK: - Отдельные виджеты

struct MarksWidgetView: View {
    let entry: MeshWidgetEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Средний балл").font(.caption2).foregroundStyle(.secondary)
            Text(entry.snapshot?.average.replacingOccurrences(of: ".", with: ",") ?? "—")
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .foregroundStyle(Color.accentColor)
            Spacer(minLength: 0)
            Text(entry.snapshot?.className ?? "").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(2)
        .containerBackgroundCompat()
    }
}

struct HomeworkWidgetView: View {
    let entry: MeshWidgetEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "checklist").font(.caption).foregroundStyle(Color.accentColor)
                Text("Домашка").font(.caption.bold())
                Spacer()
                Text(entry.snapshot?.homeworkLoaded == true ? String(entry.snapshot?.homeworkCount ?? 0) : "—").font(.caption.bold()).foregroundStyle(Color.accentColor)
            }
            if entry.snapshot?.homeworkLoaded != true {
                Text("Открой приложение для загрузки данных").font(.caption2).foregroundStyle(.secondary)
            } else if let subjects = entry.snapshot?.homeworkSubjects, !subjects.isEmpty {
                ForEach(subjects, id: \.self) { subject in
                    Text("· \(subject)").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            } else if (entry.snapshot?.homeworkCount ?? 0) > 0 {
                Text("Открой приложение, чтобы увидеть задания").font(.caption2).foregroundStyle(.secondary)
            } else {
                Text("Всё сдано").font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(2)
        .containerBackgroundCompat()
    }
}

struct CountdownWidgetView: View {
    let entry: MeshWidgetEntry

    private var minutes: Int? {
        guard let time = entry.snapshot?.nextLesson?.time,
              let start = time.split(separator: "–").first else { return nil }
        let parts = start.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        let calendar = Calendar.current
        guard let target = calendar.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: entry.date) else { return nil }
        let secondsRemaining = target.timeIntervalSince(entry.date)
        guard secondsRemaining >= 0 else { return nil }
        return Int(secondsRemaining / 60)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("До урока").font(.caption2).foregroundStyle(.secondary)
            if let minutes, minutes >= 0 {
                Text(minutes < 60 ? "\(minutes) мин" : "\(minutes / 60) ч \(minutes % 60) м")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.accentColor)
                    .minimumScaleFactor(0.7)
            } else {
                Text("—").font(.system(size: 24, weight: .bold, design: .rounded)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Text(entry.snapshot?.nextLesson?.subject ?? "")
                .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(2)
        .containerBackgroundCompat()
    }
}

struct SummaryWidgetView: View {
    let entry: MeshWidgetEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(entry.snapshot?.studentName ?? "Дневник").font(.caption.bold())
            HStack(spacing: 10) {
                metric("Средний", entry.snapshot?.average.replacingOccurrences(of: ".", with: ",") ?? "—")
                metric("Заданий", entry.snapshot?.homeworkLoaded == true ? String(entry.snapshot?.homeworkCount ?? 0) : "—")
                metric("Баланс", entry.snapshot?.mealBalance ?? "—")
            }
            Spacer(minLength: 0)
        }
        .padding(2)
        .containerBackgroundCompat()
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.caption.bold()).foregroundStyle(Color.accentColor).lineLimit(1).minimumScaleFactor(0.7)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct EventsWidgetView: View {
    let entry: MeshWidgetEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Сегодня", systemImage: "bell").font(.caption.bold()).foregroundStyle(Color.accentColor)
            if let next = entry.snapshot?.nextLesson {
                HStack(spacing: 5) {
                    Text(next.time).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    Text(next.subject).font(.caption2.bold()).lineLimit(1)
                }
            }
            ForEach(entry.snapshot?.followingLessons ?? [], id: \.id) { lesson in
                HStack(spacing: 5) {
                    Text(lesson.time).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    Text(lesson.subject).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(2)
        .containerBackgroundCompat()
    }
}

struct BalanceWidgetView: View {
    let entry: MeshWidgetEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: "fork.knife").font(.caption).foregroundStyle(Color.accentColor)
            Text(entry.snapshot?.mealBalance ?? "—")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            Text("Москвёнок").font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(2)
        .containerBackgroundCompat()
    }
}

// MARK: - Конфигурации

struct MeshWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MeshWidget", provider: MeshWidgetProvider()) { entry in
            MeshWidgetView(entry: entry)
        }
        .configurationDisplayName("Дневник")
        .description("Ближайший урок, домашка и баланс питания.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct ScheduleWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ScheduleWidget", provider: MeshWidgetProvider()) { entry in
            MeshWidgetView(entry: entry)
        }
        .configurationDisplayName("Расписание")
        .description("Следующий урок и ещё два занятия.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct MarksWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MarksWidget", provider: MeshWidgetProvider()) { entry in
            MarksWidgetView(entry: entry)
        }
        .configurationDisplayName("Средний балл")
        .description("Текущий средний по выбранному периоду.")
        .supportedFamilies([.systemSmall])
    }
}

struct HomeworkWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HomeworkWidget", provider: MeshWidgetProvider()) { entry in
            HomeworkWidgetView(entry: entry)
        }
        .configurationDisplayName("Домашнее задание")
        .description("Сколько заданий осталось и по каким предметам.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct CountdownWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CountdownWidget", provider: MeshCountdownProvider()) { entry in
            CountdownWidgetView(entry: entry)
        }
        .configurationDisplayName("До урока")
        .description("Сколько минут осталось до следующего занятия.")
        .supportedFamilies([.systemSmall])
    }
}

struct SummaryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SummaryWidget", provider: MeshWidgetProvider()) { entry in
            SummaryWidgetView(entry: entry)
        }
        .configurationDisplayName("Сводка")
        .description("Средний балл, домашка и баланс питания.")
        .supportedFamilies([.systemMedium])
    }
}

struct EventsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "EventsWidget", provider: MeshWidgetProvider()) { entry in
            EventsWidgetView(entry: entry)
        }
        .configurationDisplayName("События дня")
        .description("Ближайшие занятия сегодня.")
        .supportedFamilies([.systemMedium])
    }
}

struct BalanceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "BalanceWidget", provider: MeshWidgetProvider()) { entry in
            BalanceWidgetView(entry: entry)
        }
        .configurationDisplayName("Баланс питания")
        .description("Остаток на счёте Москвёнка.")
        .supportedFamilies([.systemSmall])
    }
}

private extension WidgetSnapshot {
    static var placeholder: WidgetSnapshot {
        WidgetSnapshot(
            studentName: "Анна",
            className: "7 «Б»",
            average: "4.62",
            mealBalance: "350.00 ₽",
            nextLesson: WidgetLesson(id: "1", subject: "Алгебра", time: "09:00–09:45", room: "каб. 214"),
            followingLessons: [
                WidgetLesson(id: "2", subject: "Русский язык", time: "09:55–10:40", room: "каб. 118"),
                WidgetLesson(id: "3", subject: "История", time: "10:55–11:40", room: "каб. 302")
            ],
            homeworkCount: 3,
            homeworkSubjects: ["Алгебра", "История"],
            updatedAt: Date(),
            homeworkLoaded: true
        )
    }
}

@main
struct MeshWidgetBundle: WidgetBundle {
    var body: some Widget {
        MeshWidget()
        ScheduleWidget()
        MarksWidget()
        HomeworkWidget()
        CountdownWidget()
        SummaryWidget()
        EventsWidget()
        BalanceWidget()
    }
}
