import SwiftUI
import UIKit

/// Плавающая панель вкладок в стиле Material 3 Expressive:
/// овальная, приподнята над низом экрана, активная вкладка подсвечена капсулой.
struct ExpressiveTabBar: View {
    @Binding var selected: Int
    @Binding var profileTab: MeshTab
    let tabs: [MeshTab]
    let style: DockStyle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("expressive_spring_physics") private var springPhysics = true
    @AppStorage("expressive_haptics") private var haptics = true
    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(tabs) { item in
                let active = selected == item.mainIndex && (item.mainIndex != 4 || profileTab == item)
                Button {
                    guard !active else { return }
                    withAnimation(reduceMotion || !springPhysics ? nil : .spring(response: 0.35, dampingFraction: 0.76)) {
                        if item.mainIndex == 4 { profileTab = item }
                        selected = item.mainIndex
                    }
                    if haptics { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: item.icon)
                            .font(.system(size: 20, weight: .semibold))
                        if style != .minimal {
                            Text(item.title)
                                .font(.system(size: style == .compact ? 9 : 10, weight: .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    }
                    .frame(maxWidth: 62)
                    .frame(height: style == .compact ? 39 : 46)
                    .foregroundStyle(active ? palette.primary : Color.secondary)
                    .background(
                        Capsule()
                            .fill(active ? palette.primary.opacity(0.16) : Color.clear)
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(active ? [.isSelected] : [])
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
