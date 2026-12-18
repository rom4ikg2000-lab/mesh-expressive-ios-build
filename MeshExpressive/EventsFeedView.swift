import SwiftUI

/// Лента событий МЭШ: оценки, задания, комментарии и точки в одном месте.
struct EventsFeedView: View {
    @EnvironmentObject var diary: Diary
    @Environment(\.colorScheme) private var colorScheme
    @State private var items: [ServerNotificationItem] = []
    @State private var loading = true
    @State private var errorMessage: String?
    @State private var onlyUnread = false
    @State private var seen: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "mesh.events.seen") ?? [])

    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }
    private var visible: [ServerNotificationItem] {
        onlyUnread ? items.filter { !seen.contains($0.effectiveID) } : items
    }
    private var unreadCount: Int { items.filter { !seen.contains($0.effectiveID) }.count }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                filterChip("Все", active: !onlyUnread) { onlyUnread = false }
                filterChip("Непрочитанные \(unreadCount)", active: onlyUnread) { onlyUnread = true }
                Spacer()
                if unreadCount > 0 {
                    Button("Прочитано") { markAllRead() }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(ExpressiveBounceButtonStyle())
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(palette.surfaceContainerLow)

            List {
                if loading {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Загрузка ленты…").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .listRowBackground(Color.clear)
                } else if let errorMessage {
                    ExpressiveEmptyState(
                        icon: "wifi.exclamationmark",
                        title: "Лента не загрузилась",
                        subtitle: errorMessage
                    )
                    .listRowBackground(Color.clear)
                    Button("Повторить") { Task { await load() } }
                    .listRowBackground(Color.clear)
                } else if visible.isEmpty {
                    ExpressiveEmptyState(
                        icon: onlyUnread ? "checkmark.circle" : "bell",
                        title: onlyUnread ? "Всё прочитано" : "Событий пока нет",
                        subtitle: onlyUnread ? "Новых оценок и заданий не появилось" : "Здесь появятся оценки, задания и комментарии"
                    )
                    .listRowBackground(Color.clear)
                } else {
                    ForEach(visible, id: \.effectiveID) { item in
                        eventRow(item)
                            .listRowBackground(palette.surfaceContainerLow)
                    }
                }
            }
            .expressiveListStyle()
            .refreshable { await load() }
        }
        .background(palette.surface.ignoresSafeArea())
        .navigationTitle("Лента событий")
        .task { await load() }
    }

    private func filterChip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 13)
                .padding(.vertical, 7)
                .foregroundStyle(active ? palette.onPrimary : Color.secondary)
                .background(active ? palette.primary : Color.secondary.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func icon(for item: ServerNotificationItem) -> String {
        switch item.event_type {
        case let type? where type.contains("mark"): return "star.fill"
        case let type? where type.contains("homework") || type.contains("task"): return "checklist"
        case let type? where type.contains("comment"): return "bubble.left"
        case let type? where type.contains("birthday"): return "gift.fill"
        default: return "bell.fill"
        }
    }

    private func eventRow(_ item: ServerNotificationItem) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon(for: item))
                .font(.subheadline)
                .foregroundStyle(palette.primary)
                .frame(width: 34, height: 34)
                .background(palette.primary.opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(item.effectiveTitle).font(.subheadline.weight(.semibold))
                    Spacer(minLength: 4)
                    if !seen.contains(item.effectiveID) {
                        Circle().fill(palette.primary).frame(width: 7, height: 7)
                            .accessibilityHidden(true)
                    }
                }
                Text(item.effectiveBody).font(.caption).foregroundStyle(.secondary)
                if let date = item.datetime, !date.isEmpty {
                    Text(readableDate(date)).font(.caption2).foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture { markRead(item) }
        .accessibilityElement(children: .combine)
        .accessibilityValue(seen.contains(item.effectiveID) ? Text("Прочитано") : Text("Не прочитано"))
        .accessibilityAction(named: Text("Отметить прочитанным")) { markRead(item) }
    }

    private func markRead(_ item: ServerNotificationItem) {
        var next = seen
        next.insert(item.effectiveID)
        seen = next
        UserDefaults.standard.set(Array(next), forKey: "mesh.events.seen")
    }

    private func markAllRead() {
        let ids = Set(items.map(\.effectiveID))
        seen = ids
        UserDefaults.standard.set(Array(ids), forKey: "mesh.events.seen")
    }

    private func load() async {
        guard let student = diary.student else { return }
        loading = true
        errorMessage = nil
        defer { loading = false }
        do {
            let feed: NotificationFeed = try await diary.get("notifications/search", query: ["student_id": String(student.id)])
            items = feed.items
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
