import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct HttpErrorLogView: View {
    @ObservedObject private var log = HttpErrorLog.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var selected: HttpErrorEvent?
    @State private var showShare = false
    @State private var message: String?

    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
        List {
            if log.events.isEmpty {
                ExpressiveEmptyState(
                    icon: "checkmark.shield",
                    title: "Ошибок нет",
                    subtitle: "Здесь появятся HTTP-ошибки (401, 403, 404, 5xx) и сетевые сбои вместе со скриншотом экрана."
                )
                .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(log.events) { event in
                        Button { selected = event } label: { eventRow(event) }
                            .buttonStyle(.plain)
                    }
                } header: {
                    Text("Всего событий: \(log.events.count)")
                } footer: {
                    Text("Нажмите на событие, чтобы открыть скриншот и ответ сервера. Скриншоты сохраняются в Documents/screenshots.")
                }
            }
        }
        .expressiveListStyle()
        .navigationTitle("HTTP-ошибки")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        if let url = ScreenCapture.capture(label: "manual") {
                            message = "Скриншот сохранён: \(url.lastPathComponent)"
                        } else {
                            message = "Не удалось сделать скриншот"
                        }
                    } label: {
                        Label("Сделать скриншот", systemImage: "camera.viewfinder")
                    }
                    Button {
                        showShare = true
                    } label: {
                        Label("Экспортировать JSON", systemImage: "square.and.arrow.up")
                    }
                    Button(role: .destructive) {
                        log.clear()
                        message = "Журнал и скриншоты ошибок удалены"
                    } label: {
                        Label("Очистить журнал", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(item: $selected) { event in HttpErrorDetailView(event: event) }
        .sheet(isPresented: $showShare) { ShareSheet(url: log.exportFile) }
        .overlay(alignment: .bottom) {
            if let message {
                Text(message)
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.bottom, 20)
                    .onAppear {
                        Task {
                            try? await Task.sleep(nanoseconds: 2_200_000_000)
                            await MainActor.run { self.message = nil }
                        }
                    }
            }
        }
    }

    private func eventRow(_ event: HttpErrorEvent) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(event.statusTitle)
                .font(.caption.bold().monospacedDigit())
                .foregroundStyle(event.isNetwork ? .orange : (event.status >= 500 ? .red : (event.status == 404 ? .secondary : palette.primary)))
                .frame(width: 66, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(event.method).font(.caption2.bold()).foregroundStyle(.secondary)
                    Text(event.shortPath).font(.caption).lineLimit(1)
                }
                Text(event.message).font(.subheadline).foregroundStyle(.primary).lineLimit(2)
                HStack(spacing: 8) {
                    Text(event.timestamp.formatted(date: .abbreviated, time: .standard)).font(.caption2).foregroundStyle(.tertiary)
                    if event.screenshot != nil {
                        Label("скриншот", systemImage: "camera").font(.caption2).foregroundStyle(.tertiary)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

struct HttpErrorDetailView: View {
    let event: HttpErrorEvent
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var savedToPhotos = false

    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(event.statusTitle).font(.title2.bold().monospacedDigit())
                            .foregroundStyle(event.isNetwork ? .orange : palette.primary)
                        Text(event.timestamp.formatted(date: .long, time: .standard))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    infoBlock("Что увидел пользователь", event.message)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Запрос").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text("\(event.method) \(event.path)")
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    if !event.detail.isEmpty {
                        infoBlock("Ответ сервера", event.detail)
                    }

                    if let file = event.screenshot, let image = ScreenCapture.image(at: file) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Скриншот экрана").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            Image(uiImage: image)
                                .resizable().scaledToFit()
                                .cornerRadius(12)
                                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(palette.primary.opacity(0.2), lineWidth: 1) }
                            Button {
                                Task {
                                    let url = ScreenCapture.directory.appendingPathComponent(file)
                                    savedToPhotos = await ScreenCapture.saveToPhotos(url)
                                }
                            } label: {
                                Label(savedToPhotos ? "Сохранено в Фото" : "Сохранить в Фото", systemImage: savedToPhotos ? "checkmark.circle.fill" : "photo")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
                .padding(16)
            }
            .background(palette.surface.ignoresSafeArea())
            .navigationTitle("Детали ошибки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Готово") { dismiss() } } }
        }
    }

    private func infoBlock(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(text).font(.subheadline).textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
