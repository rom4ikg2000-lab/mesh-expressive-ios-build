import SwiftUI
import Security

// ИИ-помощник для ЦДЗ: свои провайдеры (base URL, ключ, модель) и
// автозаполнение ответов по типам заданий.
// Android-эталон: AiApiService, AiRepository, AiEndpointStore, AiSettingsSection,
// CdzAiAssistantSheet, CdzAiScriptRunner.
//
// Ключи хранятся в Keychain, а не в UserDefaults: это чужие платные токены.

struct AiEndpoint: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var baseURL: String
    var model: String
    var keychainKey: String

    static let defaultOpenAI = AiEndpoint(
        name: "OpenAI",
        baseURL: "https://api.openai.com/v1",
        model: "gpt-4o-mini",
        keychainKey: "ai_key_\(UUID().uuidString)"
    )
}

enum AiKeychain {
    private static let service = "ru.mesh.expressive.ai"

    static func save(_ key: String, for account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        guard !key.isEmpty else { return }
        var attributes = query
        attributes[kSecValueData as String] = Data(key.utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }

    static func load(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(_ account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

enum AiEndpointStore {
    private static let key = "ai_endpoints_v1"

    static func load() -> [AiEndpoint] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let list = try? JSONDecoder().decode([AiEndpoint].self, from: data) else { return [] }
        return list
    }

    static func save(_ list: [AiEndpoint]) {
        guard let data = try? JSONEncoder().encode(list) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}

struct AiChatMessage: Codable { let role: String; let content: String }

struct AiChatRequest: Encodable {
    let model: String
    let messages: [AiChatMessage]
    let temperature: Double
}

struct AiChatChoice: Decodable { let message: AiChatMessage }
struct AiChatResponse: Decodable { let choices: [AiChatChoice]? }
struct AiModelsResponse: Decodable {
    struct Model: Decodable { let id: String }
    let data: [Model]?
}

enum AiError: LocalizedError {
    case missingKey
    case badURL
    case server(Int, String)
    case emptyAnswer

    var errorDescription: String? {
        switch self {
        case .missingKey: return "В настройках ИИ не указан ключ."
        case .badURL: return "Некорректный адрес API."
        case .server(let code, let body): return "ИИ ответил HTTP \(code). \(body.prefix(200))"
        case .emptyAnswer: return "Модель вернула пустой ответ."
        }
    }
}

struct AiClient {
    let endpoint: AiEndpoint

    private var base: String { endpoint.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) }

    func models() async throws -> [String] {
        guard let key = AiKeychain.load(endpoint.keychainKey), !key.isEmpty else { throw AiError.missingKey }
        guard let url = URL(string: base + "/models") else { throw AiError.badURL }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw AiError.server((response as? HTTPURLResponse)?.statusCode ?? 0, String(data: data, encoding: .utf8) ?? "")
        }
        let decoded = try JSONDecoder().decode(AiModelsResponse.self, from: data)
        return (decoded.data ?? []).map(\.id).sorted()
    }

    func complete(system: String, user: String) async throws -> String {
        guard let key = AiKeychain.load(endpoint.keychainKey), !key.isEmpty else { throw AiError.missingKey }
        guard let url = URL(string: base + "/chat/completions") else { throw AiError.badURL }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body = AiChatRequest(
            model: endpoint.model,
            messages: [AiChatMessage(role: "system", content: system), AiChatMessage(role: "user", content: user)],
            temperature: 0.2
        )
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw AiError.server((response as? HTTPURLResponse)?.statusCode ?? 0, String(data: data, encoding: .utf8) ?? "")
        }
        let decoded = try JSONDecoder().decode(AiChatResponse.self, from: data)
        guard let text = decoded.choices?.first?.message.content, !text.isEmpty else { throw AiError.emptyAnswer }
        return text
    }
}

/// Схема ответа по типу задания: повторяет CdzAiScriptRunner, чтобы модель
/// возвращала JSON ровно того вида, который принимает ЦДЗ.
enum AiAnswerSchema {
    /// Тип задания в ЦДЗ — строка, как в Android: `answer/single`, `answer/groups` и т. д.
    static func instruction(for type: String) -> String {
        if type == "answer/single" { return #"{"selected": "<option_id>"}"# }
        if type == "answer/multiple" { return #"{"selected": ["<option_id>"]}"# }
        if ["answer/string", "answer/string/multiple", "answer/number", "answer/number/interval", "answer/free"].contains(type) {
            return #"{"text": "<ответ>"}"#
        }
        if type == "answer/order" { return #"{"order": ["<option_id>"]}"# }
        if type == "answer/order/multiple" { return #"{"order": {"<group_id>": ["<option_id>"]}}"# }
        if type.hasPrefix("answer/match") { return #"{"match": {"<source_id>": "<target_id>"}}"# }
        if type == "answer/groups" { return #"{"groups": {"<group_id>": ["<option_id>"]}}"# }
        if type == "answer/table" { return #"{"table": {"<row>_<column>": "<text>"}}"# }
        if type == "answer/grid" { return #"{"grid": {"<row>_<column>": "<text>"}}"# }
        if type == "answer/inline/choice/single" { return #"{"inline": {"<gap_id>": "<option_id>"}}"# }
        if type == "answer/gap/text/input" { return #"{"gaps": {"<gap_id>": "<text>"}}"# }
        return #"{"text": "<ответ>"}"#
    }

    static let systemPrompt = """
    Ты решаешь задания школьной проверочной работы. Отвечай только JSON без пояснений \
    и без markdown. Используй ровно те идентификаторы, которые есть в задании. \
    Если ответ неоднозначен, выбери наиболее вероятный вариант.
    """
}

struct AiSettingsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var endpoints: [AiEndpoint] = AiEndpointStore.load()
    @State private var editing: AiEndpoint?
    @State private var draftName = ""
    @State private var draftURL = ""
    @State private var draftModel = ""
    @State private var draftKey = ""
    @State private var models: [String] = []
    @State private var status: String?
    @State private var busy = false
    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
        List {
            Section {
                ForEach(endpoints) { endpoint in
                    Button {
                        beginEdit(endpoint)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(endpoint.name).font(.subheadline.weight(.semibold))
                            Text(endpoint.model).font(.caption).foregroundStyle(.secondary)
                            Text(endpoint.baseURL).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            AiKeychain.delete(endpoint.keychainKey)
                            endpoints.removeAll { $0.id == endpoint.id }
                            AiEndpointStore.save(endpoints)
                        } label: { Label("Удалить", systemImage: "trash") }
                    }
                }
            } footer: {
                Text("Ключи хранятся в Keychain. Приложение обращается к API напрямую, без посредников.")
            }

            Section("Новый провайдер") {
                TextField("Название", text: $draftName)
                TextField("Base URL, например https://api.openai.com/v1", text: $draftURL)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("Модель", text: $draftModel)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("API-ключ", text: $draftKey)
                HStack {
                    Button("Сохранить") { addEndpoint() }.disabled(draftURL.isEmpty || draftModel.isEmpty)
                    Spacer()
                    Button("Загрузить модели") { Task { await loadModels() } }.disabled(busy)
                }
                if busy { ProgressView() }
                if let status { Text(status).font(.caption).foregroundStyle(.secondary) }
                if !models.isEmpty {
                    Picker("Модель из списка", selection: $draftModel) {
                        Text("—").tag("")
                        ForEach(models, id: \.self) { Text($0).tag($0) }
                    }
                }
            }

            if let editing {
                Section("Изменить «\(editing.name)»") {
                    TextField("Модель", text: $draftModel)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("Новый ключ (пусто — не менять)", text: $draftKey)
                    Button("Применить") { updateEndpoint(editing) }
                    Button("Отмена", role: .cancel) { self.editing = nil }
                }
            }
        }
        .expressiveListStyle()
        .navigationTitle("Настройки ИИ")
    }

    private func beginEdit(_ endpoint: AiEndpoint) {
        editing = endpoint
        draftModel = endpoint.model
        draftURL = endpoint.baseURL
        draftName = endpoint.name
        draftKey = ""
    }

    private func addEndpoint() {
        let endpoint = AiEndpoint(name: draftName.isEmpty ? "Провайдер" : draftName, baseURL: draftURL, model: draftModel, keychainKey: "ai_key_\(UUID().uuidString)")
        if !draftKey.isEmpty { AiKeychain.save(draftKey, for: endpoint.keychainKey) }
        endpoints.append(endpoint)
        AiEndpointStore.save(endpoints)
        draftName = ""; draftURL = ""; draftKey = ""
    }

    private func updateEndpoint(_ endpoint: AiEndpoint) {
        guard let index = endpoints.firstIndex(where: { $0.id == endpoint.id }) else { return }
        endpoints[index].model = draftModel
        if !draftKey.isEmpty { AiKeychain.save(draftKey, for: endpoint.keychainKey) }
        AiEndpointStore.save(endpoints)
        editing = nil
        draftKey = ""
    }

    private func loadModels() async {
        busy = true; status = nil
        defer { busy = false }
        let probe = AiEndpoint(name: draftName, baseURL: draftURL, model: draftModel, keychainKey: "ai_probe")
        if !draftKey.isEmpty { AiKeychain.save(draftKey, for: probe.keychainKey) }
        do {
            models = try await AiClient(endpoint: probe).models()
            status = models.isEmpty ? "Список моделей пуст." : "Моделей: \(models.count)"
        } catch {
            status = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

/// Шторка «решить с ИИ»: собирает задание в текст, просит JSON, показывает
/// разбор и умеет подставить ответы в открытую попытку.
struct CdzAiAssistantSheet: View {
    let task: CdzTask
    let onApply: (CdzJSON) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var endpoint: AiEndpoint?
    @State private var answer = ""
    @State private var prompt = ""
    @State private var busy = false
    @State private var error: String?
    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let endpoint {
                        Label(endpoint.name + " · " + endpoint.model, systemImage: "sparkles")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("Добавьте провайдера в «Настройки ИИ», чтобы решать задания моделью.")
                            .font(.footnote).foregroundStyle(.orange)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Задание").font(.subheadline.weight(.semibold))
                        Text(task.blocks.first?.text ?? "Задание №\(task.number)").font(.footnote).foregroundStyle(.secondary)
                    }

                    if !prompt.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Запрос к модели").font(.subheadline.weight(.semibold))
                            Text(prompt).font(.caption2.monospaced()).foregroundStyle(.secondary)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(palette.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }

                    if let error { Text(error).font(.footnote).foregroundStyle(.red) }

                    if !answer.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Ответ модели").font(.subheadline.weight(.semibold))
                            Text(answer).font(.caption.monospaced())
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            HStack {
                                Button("Скопировать") { UIPasteboard.general.string = answer }
                                Button("Подставить") {
                                    if let json = Self.jsonObject(from: answer) { onApply(json) }
                                    else { error = "Ответ не похож на JSON — исправьте его вручную." }
                                    if Self.jsonObject(from: answer) != nil { dismiss() }
                                }
                                .buttonStyle(.borderedProminent)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(palette.surface.ignoresSafeArea())
            .navigationTitle("Решить с ИИ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await solve() }
                    } label: {
                        if busy { ProgressView() } else { Text("Решить") }
                    }
                    .disabled(busy || endpoint == nil)
                }
            }
            .task {
                endpoint = AiEndpointStore.load().first
                prompt = Self.prompt(for: task)
            }
        }
    }

    static func prompt(for task: CdzTask) -> String {
        var lines: [String] = []
        lines.append("Тип задания: \(task.type)")
        lines.append("Формат ответа: \(AiAnswerSchema.instruction(for: task.type))")
        lines.append("Номер задания: \(task.number)")
        if !task.blocks.isEmpty {
            lines.append("Текст задания:")
            for block in task.blocks.prefix(8) { lines.append("- \(block.text)") }
        }
        if !task.options.isEmpty {
            lines.append("Варианты (id → текст):")
            for option in task.options.prefix(20) { lines.append("- \(option.id) → \(option.text)") }
        }
        return lines.joined(separator: "\n")
    }

    private func solve() async {
        guard let endpoint else { return }
        busy = true; error = nil
        defer { busy = false }
        do {
            answer = try await AiClient(endpoint: endpoint).complete(system: AiAnswerSchema.systemPrompt, user: prompt)
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// Модель иногда оборачивает JSON в ```json … ``` — вырезаем блок и парсим.
    static func jsonObject(from raw: String) -> CdzJSON? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end {
            text = String(text[start...end])
        }
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? CdzJSON else { return nil }
        return object
    }
}
