import SwiftUI
import UIKit

/// Плавающая панель вкладок в стиле Material 3 Expressive:
/// овальная, приподнята над низом экрана, активная вкладка подсвечена капсулой.
struct ExpressiveTabBar: View {
    @Binding var selected: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    /// Вкладки панели: те же пять разделов, что и в основном TabView.
    private var items: [(title: String, icon: String)] {
        let tabs: [MeshTab] = [.dashboard, .schedule, .homework, .marks, .profile]
        return tabs.map { ($0.title, $0.icon) }
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items.indices, id: \.self) { index in
                let item = items[index]
                Button {
                    guard selected != index else { return }
                    withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.76)) {
                        selected = index
                    }
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: item.icon)
                            .font(.system(size: 20, weight: .semibold))
                        Text(item.title)
                            .font(.system(size: 10, weight: .medium))
                            .lineLimit(1)
                    }
                    .frame(width: 62, height: 46)
                    .foregroundStyle(selected == index ? palette.primary : Color.secondary)
                    .background(
                        Capsule()
                            .fill(selected == index ? palette.primary.opacity(0.16) : Color.clear)
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(selected == index ? [.isSelected] : [])
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 8)
        // «Плотное стекло»: матовое размытие + мягкий блик сверху + тонкая световая кромка.
        .background {
            ZStack {
                Capsule().fill(.regularMaterial)
                Capsule().fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.26), Color.white.opacity(0.04)],
                        startPoint: .top, endPoint: .bottom
                    )
                )
                Capsule().strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.55), Color.white.opacity(0.10)],
                        startPoint: .top, endPoint: .bottom
                    ),
                    lineWidth: 0.8
                )
            }
        }
        .shadow(color: .black.opacity(0.22), radius: 22, x: 0, y: 10)
        .padding(.horizontal, 14)
        .accessibilityElement(children: .contain)
    }
}
