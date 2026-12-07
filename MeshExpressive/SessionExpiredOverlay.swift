import SwiftUI

/// Платформенный слой: сессия истекла, но данные ещё есть в кэше.
/// Пользователь сам решает — войти снова, отложить или посмотреть кэш.
struct SessionExpiredOverlay: View {
    @EnvironmentObject var diary: Diary
    @Environment(\.colorScheme) private var colorScheme
    @State private var busy = false
    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "key.badge.clock")
                    .font(.system(size: 34))
                    .foregroundStyle(palette.primary)
                    .frame(width: 68, height: 68)
                    .background(palette.primary.opacity(0.12), in: Circle())

                VStack(spacing: 6) {
                    Text("Сессия истекла").font(.title3.bold())
                    Text("Нужно войти снова. Сохранённые данные остались на устройстве.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                VStack(spacing: 10) {
                    Button {
                        busy = true
                        Task {
                            await diary.retrySession()
                            busy = false
                        }
                    } label: {
                        if busy { ProgressView().frame(maxWidth: .infinity) }
                        else { Text("Войти снова").frame(maxWidth: .infinity) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(busy)

                    HStack(spacing: 10) {
                        Button("Позже") { diary.sessionExpired = false }
                            .frame(maxWidth: .infinity)
                            .buttonStyle(.borderless)
                        Button("Посмотреть кэш") {
                            diary.offline = true
                            diary.sessionExpired = false
                        }
                        .frame(maxWidth: .infinity)
                        .buttonStyle(.borderless)
                    }
                }
            }
            .padding(24)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .shadow(radius: 24)
            .padding(.horizontal, 32)
        }
    }
}
