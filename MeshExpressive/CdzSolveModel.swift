import Foundation
import SwiftUI

enum CdzPhase {
    case idle, loading, game, result
}

@MainActor
final class CdzSolveModel: ObservableObject {
    @Published var phase: CdzPhase = .idle
    @Published var tasks: [CdzTask] = []
    @Published var current = 0
    @Published var answers: [Int64: CdzJSON] = [:]
    @Published var saved: Set<Int64> = []
    @Published var busy = false
    @Published var error: String?
    @Published var message: String?
    @Published var attemptID: Int64 = 0
    @Published var startedAt = Date()
    @Published var resultInfo: CdzAttemptInfo?
    @Published var resultTasks: [CdzResultTask] = []
    @Published var history: [CdzHistoryAttempt] = []
    @Published var challenge = ""
    @Published var pageURL = ""

    private let client = CdzClient()
    private var credentials: CdzCredentials?
    private var draftKey = ""
    private var savedKey = ""
    private var prefillTask: Task<Void, Never>?

    var currentTask: CdzTask? { tasks.indices.contains(current) ? tasks[current] : nil }
    var answeredCount: Int { answers.values.filter { CdzAnswerBuilder.hasAnswer($0) }.count }
    var progress: Double { tasks.isEmpty ? 0 : Double(answeredCount) / Double(tasks.count) }
    var unsavedCount: Int { answers.keys.filter { CdzAnswerBuilder.hasAnswer(answers[$0]) && !saved.contains($0) }.count }

    func isAnswered(_ id: Int64) -> Bool { CdzAnswerBuilder.hasAnswer(answers[id]) }
    func isSaved(_ id: Int64) -> Bool { saved.contains(id) }
    func answer(_ id: Int64) -> CdzJSON { answers[id] ?? [:] }

    func start(url: String, diary: Diary) async {
        guard !busy else { return }
        guard let challenge = CdzParser.challenge(from: url), !challenge.isEmpty else {
            error = CdzError.noChallenge.localizedDescription
            return
        }
        guard let student = diary.student, let token = diary.token, !token.isEmpty else {
            error = CdzError.noSession.localizedDescription
            return
        }
        self.challenge = challenge
        pageURL = CdzParser.pageURL(from: url) ?? "https://uchebnik.mos.ru/exam/challenge/\(challenge)"
        let creds = CdzCredentials(
            token: token,
            personID: String(student.id),
            profileID: diary.currentProfileID == "0" ? String(student.id) : diary.currentProfileID
        )
        credentials = creds
        error = nil
        message = nil
        busy = true
        phase = .loading
        defer { busy = false }
        do {
            let client = self.client
            _ = await client.refresh(creds)
            _ = try? await client.challengeInfo(challenge, pageURL: pageURL, credentials: creds)
            let attempt = try await client.startAttempt(challenge, pageURL: pageURL, credentials: creds)
            attemptID = attempt.cdzInt64("challenge_attempt_id")
            startedAt = Self.parseDate(attempt.cdzString("challenge_attempt_started_at")) ?? Date()
            let parsed = CdzParser.tasks(from: attempt)
            guard !parsed.isEmpty else { throw CdzError.emptyAttempt }
            tasks = parsed
            current = 0
            answers = [:]
            saved = []
            phase = .game
            draftKey = "cdz_draft_\(creds.personID)_\(challenge)_\(attemptID)"
            savedKey = draftKey + "_saved"
            restoreDraft()
            prefillTask?.cancel()
            let historyChallenge = challenge
            prefillTask = Task { [weak self] in
                await self?.prefill(challenge: historyChallenge, creds: creds)
            }
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            phase = .idle
        }
    }

    func select(_ index: Int) {
        guard tasks.indices.contains(index) else { return }
        current = index
    }

    func update(_ taskID: Int64, answer: CdzJSON) {
        if CdzAnswerBuilder.hasAnswer(answer) {
            answers[taskID] = answer
        } else {
            answers.removeValue(forKey: taskID)
        }
        saved.remove(taskID)
        persistDraft()
        message = nil
    }

    func saveCurrent() async {
        guard !busy, let task = currentTask else { return }
        guard isAnswered(task.id) else { message = "Сначала выберите или введите ответ."; return }
        guard let credentials else { return }
        busy = true
        defer { busy = false }
        do {
            try await client.answer(
                taskID: task.id,
                attemptID: attemptID,
                answer: answer(task.id),
                pageURL: pageURL,
                credentials: credentials
            )
            saved.insert(task.id)
            persistDraft()
            message = "Ответ сохранён."
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func finish() async {
        guard !busy, let credentials else { return }
        error = nil
        message = nil
        busy = true
        defer { busy = false }
        do {
            // Everything that is answered but not saved is sent before completion,
            // otherwise the server would silently grade an empty attempt.
            for task in tasks where isAnswered(task.id) && !saved.contains(task.id) {
                try await client.answer(
                    taskID: task.id,
                    attemptID: attemptID,
                    answer: answer(task.id),
                    pageURL: pageURL,
                    credentials: credentials
                )
                saved.insert(task.id)
                persistDraft()
            }
            try await client.complete(challenge, pageURL: pageURL, credentials: credentials)
            let result = try await client.result(challenge, attempt: attemptID, pageURL: pageURL, credentials: credentials)
            resultInfo = CdzParser.attemptInfo(from: result)
            resultTasks = CdzParser.resultTasks(from: result)
            phase = .result
            clearDraft()
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func loadHistory() async {
        guard let credentials else { return }
        do {
            let payload = try await client.history(challenge, pageURL: pageURL, credentials: credentials)
            history = payload.attempts
        } catch {
            // History is auxiliary; the active attempt stays usable.
        }
    }

    func showResult(_ attempt: Int64) async {
        guard let credentials else { return }
        busy = true
        defer { busy = false }
        do {
            let result = try await client.result(challenge, attempt: attempt, pageURL: pageURL, credentials: credentials)
            resultInfo = CdzParser.attemptInfo(from: result)
            resultTasks = CdzParser.resultTasks(from: result)
            phase = .result
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func restart() {
        phase = .idle
        tasks = []
        answers = [:]
        saved = []
        resultInfo = nil
        resultTasks = []
        history = []
        attemptID = 0
        challenge = ""
        pageURL = ""
        error = nil
        message = nil
        current = 0
    }

    // MARK: prefill

    private func prefill(challenge: String, creds: CdzCredentials) async {
        do {
            let payload = try await client.history(challenge, pageURL: pageURL, credentials: creds)
            history = payload.attempts
            var used = 0
            for item in payload.attempts where used < 10 {
                if Task.isCancelled { return }
                used += 1
                guard let result = try? await client.result(challenge, attempt: item.id, pageURL: pageURL, credentials: creds) else { continue }
                let previous = CdzParser.resultTasks(from: result)
                for task in tasks where answers[task.id] == nil {
                    guard let match = previous.first(where: { $0.id == task.id }),
                          let user = match.userAnswer,
                          CdzAnswerBuilder.hasAnswer(user) else { continue }
                    // The server returns the exact answer shape it accepted,
                    // so it can be reused as a draft without translation.
                    answers[task.id] = user
                }
                if !answers.isEmpty { break }
            }
            if !answers.isEmpty {
                persistDraft()
                message = "Ответы прошлых попыток подставлены в черновик."
            }
        } catch {
            // Prefill is best effort.
        }
    }

    // MARK: draft

    private func persistDraft() {
        guard !draftKey.isEmpty else { return }
        let defaults = UserDefaults.standard
        var json: CdzJSON = [:]
        for (key, value) in answers {
            if let data = try? JSONSerialization.data(withJSONObject: value),
               let object = try? JSONSerialization.jsonObject(with: data) {
                json[String(key)] = object
            }
        }
        if let data = try? JSONSerialization.data(withJSONObject: json),
           let string = String(data: data, encoding: .utf8) {
            defaults.set(string, forKey: draftKey)
            defaults.set(saved.map(String.init).joined(separator: ","), forKey: savedKey)
        }
    }

    private func restoreDraft() {
        let defaults = UserDefaults.standard
        guard let raw = defaults.string(forKey: draftKey),
              let data = raw.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? CdzJSON else { return }
        for (key, value) in json {
            guard let id = Int64(key), let answer = CdzValue.dict(value) else { continue }
            answers[id] = answer
        }
        let savedRaw = defaults.string(forKey: savedKey) ?? ""
        saved = Set(savedRaw.split(separator: ",").compactMap { Int64($0) })
        if !answers.isEmpty { message = "Черновик восстановлен." }
    }

    private func clearDraft() {
        guard !draftKey.isEmpty else { return }
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: draftKey)
        defaults.removeObject(forKey: savedKey)
    }

    private static func parseDate(_ raw: String) -> Date? {
        guard !raw.isEmpty else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: raw) ?? ISO8601DateFormatter().date(from: raw)
    }
}
