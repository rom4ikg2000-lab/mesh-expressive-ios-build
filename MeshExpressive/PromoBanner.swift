import SwiftUI

/// Карточка на экране входа: фон приходит из docs/assets/banners/card-schedule.png,
/// а текст рисуется кодом — так он остаётся чётким на любом iPhone.
struct PromoBanner: View {
    var body: some View {
        ZStack(alignment: .leading) {
            Image("card-schedule")
                .resizable()
                .scaledToFill()
                .frame(height: 128)
                .clipped()

            VStack(alignment: .leading, spacing: 5) {
                Text("Неделя целиком")
                    .font(.title3.bold())
                    .foregroundStyle(.white)
                Text("Расписание и задания по дням")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.85))
            }
            .padding(.leading, 22)
            .shadow(radius: 3)
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Расписание и задания по дням")
    }
}
