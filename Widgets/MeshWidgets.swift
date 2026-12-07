import SwiftUI
import WidgetKit

struct MeshWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct MeshWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> MeshWidgetEntry {
        MeshWidgetEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (MeshWidgetEntry) -> Void) {
        completion(MeshWidgetEntry(date: Date(), snapshot: WidgetStore.load() ?? .placeholder))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MeshWidgetEntry>) -> Void) {
        let entry = MeshWidgetEntry(date: Date(), snapshot: WidgetStore.load())
        let next = Calendar.current.date(byAdding: .minute, value: 20, to: Date()) ?? Date().addingTimeInterval(1200)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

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
            updatedAt: Date()
        )
    }
}

struct MeshWidget: Widget {
    let kind = "MeshWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MeshWidgetProvider()) { entry in
            MeshWidgetView(entry: entry)
        }
        .configurationDisplayName("Дневник")
        .description("Ближайший урок, домашка и баланс питания.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct MeshWidgetBundle: WidgetBundle {
    var body: some Widget {
        MeshWidget()
    }
}
