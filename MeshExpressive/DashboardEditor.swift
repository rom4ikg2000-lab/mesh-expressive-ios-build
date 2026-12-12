import SwiftUI

// Редактор главного экрана: состав и порядок блоков, скрытие, сброс.
// Android-эталон: DashboardScreen.kt (карточки в настраиваемом порядке,
// длинное нажатие — перетаскивание, «скрыть» и «сбросить»).

enum DashboardBlock: String, CaseIterable, Identifiable, Codable {
    case hero, kpi, college, schedule, homework, meals, vacations

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hero: return "Приветствие"
        case .kpi: return "Средний балл и питание"
        case .college: return "Студбилет и зачётка"
        case .schedule: return "Расписание"
        case .homework: return "Ближайшие задания"
        case .meals: return "Питание"
        case .vacations: return "Каникулы"
        }
    }

    var icon: String {
        switch self {
        case .hero: return "person.crop.circle"
        case .kpi: return "chart.line.uptrend.xyaxis"
        case .college: return "graduationcap"
        case .schedule: return "calendar"
        case .homework: return "checklist"
        case .meals: return "fork.knife"
        case .vacations: return "beach.umbrella"
        }
    }

    /// Блоки, которые есть только у колледжа.
    var collegeOnly: Bool { self == .college }
}

struct DashboardLayout: Codable, Equatable {
    var order: [DashboardBlock] = DashboardBlock.allCases
    var hidden: Set<DashboardBlock> = []

    static let key = "mesh_dashboard_layout_v1"

    static func decode(_ data: Data) -> DashboardLayout {
        guard var layout = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        var seen = Set<DashboardBlock>()
        layout.order = layout.order.filter { seen.insert($0).inserted }
        for block in DashboardBlock.allCases where !layout.order.contains(block) { layout.order.append(block) }
        return layout
    }

    static func load() -> DashboardLayout {
        decode(UserDefaults.standard.data(forKey: key) ?? Data())
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }

    static var reset: DashboardLayout { DashboardLayout() }

    func isVisible(_ block: DashboardBlock) -> Bool { !hidden.contains(block) }

    func visible(college: Bool) -> [DashboardBlock] {
        order.filter { isVisible($0) && (!$0.collegeOnly || college) }
    }

    mutating func move(_ block: DashboardBlock, by offset: Int) {
        guard let index = order.firstIndex(of: block) else { return }
        let target = index + offset
        guard order.indices.contains(target) else { return }
        order.swapAt(index, target)
    }

    mutating func toggle(_ block: DashboardBlock) {
        if hidden.contains(block) { hidden.remove(block) } else { hidden.insert(block) }
    }
}

// MARK: - Экран настройки

struct DashboardEditorView: View {
    @EnvironmentObject var diary: Diary
    @Environment(\.colorScheme) private var colorScheme
    @State private var layout = DashboardLayout.load()
    @State private var confirmReset = false

    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
        List {
            Section {
                ForEach(layout.order) { block in
                    if !block.collegeOnly || diary.region.isCollege {
                        row(block)
                    }
                }
                .onMove { source, destination in
                    layout.order.move(fromOffsets: source, toOffset: destination)
                    layout.save()
                }
            } header: {
                Text("Порядок блоков")
            } footer: {
                Text("Перетащите строку за ручку справа, чтобы поменять порядок. Скрытые блоки не показываются на главной.")
            }

            Section {
                Button("Сбросить к стандартному") { confirmReset = true }
                    .foregroundStyle(Color(hex: 0xC62828))
            }
        }
        .environment(\.editMode, .constant(.active))
        .expressiveListStyle()
        .navigationTitle("Главный экран")
        .confirmationDialog("Вернуть стандартный порядок?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Сбросить", role: .destructive) {
                layout = .reset
                layout.save()
            }
            Button("Отмена", role: .cancel) {}
        }
    }

    private func row(_ block: DashboardBlock) -> some View {
        HStack(spacing: 12) {
            Image(systemName: block.icon)
                .frame(width: 26)
                .foregroundStyle(layout.isVisible(block) ? palette.primary : Color.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(block.title).font(.subheadline.weight(.semibold))
                if layout.hidden.contains(block) {
                    Text("Скрыт").font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Toggle("", isOn: Binding(
                get: { layout.isVisible(block) },
                set: { on in
                    if on { layout.hidden.remove(block) } else { layout.hidden.insert(block) }
                    layout.save()
                }
            ))
            .labelsHidden()
        }
    }
}
