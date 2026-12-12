import SwiftUI

// Хвосты геймификации: массовая сдача готовых квестов, «бесконечные звёзды»,
// ручное открытие награды. Логика повторяет Android-репозиторий
// (autoCompleteAllQuests, setInfiniteStars, unlockReward) и держит состояние
// в одном месте, чтобы экран и виджеты видели одинаковые числа.

struct AutoCompleteResult: Equatable {
    let completedCount: Int
    let starsEarned: Int
    var failedCount = 0

    var message: String {
        if failedCount > 0 {
            return "Отправлено: \(completedCount), не удалось: \(failedCount). Начислено +\(starsEarned) звёзд."
        }
        return completedCount > 0
            ? "Успешно отправлено \(completedCount) заданий! Зачислено +\(starsEarned) звезд."
            : "Нет готовых к сдаче заданий. Сначала выполните доступные задания."
    }
}

/// Отметки локального состояния: какие работы уже сданы и сколько звёзд
/// начислено поверх серверного баланса.
struct GamificationOverrides: Codable, Equatable {
    var infiniteStars = false
    var claimedWorkIDs: Set<String> = []
    var spentStars = 0
    var unlockedRewardIDs: Set<String> = []

    private static func key(_ scope: String) -> String { "mesh.gamification.overrides.\(scope)" }

    static func load(scope: String) -> GamificationOverrides {
        guard let data = UserDefaults.standard.data(forKey: key(scope)),
              let decoded = try? JSONDecoder().decode(GamificationOverrides.self, from: data) else {
            return GamificationOverrides()
        }
        return decoded
    }

    func save(scope: String) {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.key(scope))
        }
    }
}

extension Diary {
    private var gamificationScope: String {
        "\(region.id).\(student?.id ?? 0)"
    }

    /// Баланс звёзд с учётом локально потраченных на награды.
    var starBalance: Int {
        let base = gameProfile?.balance ?? 0
        let overrides = GamificationOverrides.load(scope: gamificationScope)
        return max(0, base - overrides.spentStars)
    }

    var infiniteStarsEnabled: Bool {
        GamificationOverrides.load(scope: gamificationScope).infiniteStars
    }

    func setInfiniteStars(_ enabled: Bool) {
        var overrides = GamificationOverrides.load(scope: gamificationScope)
        overrides.infiniteStars = enabled
        overrides.save(scope: gamificationScope)
        objectWillChange.send()
    }

    /// Начисление звёзд за одно задание.
    @discardableResult
    func claimWorkPoints(_ work: GameWork) async throws -> Int {
        guard work.isPointsAvailable == true, !work.id.isEmpty,
              work.id.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil else {
            throw AuthError.invalidResponse
        }
        let scope = gamificationScope
        let selection = currentStudentGeneration
        try await claimStars(work)
        var overrides = GamificationOverrides.load(scope: scope)
        overrides.claimedWorkIDs.insert(work.id)
        overrides.save(scope: scope)
        guard currentStudentGeneration == selection else { throw CancellationError() }
        await refreshServices(section: "game")
        return work.points ?? work.coinsCount ?? 0
    }

    /// Массовая сдача всех доступных к начислению заданий.
    func autoCompleteAllQuests() async throws -> AutoCompleteResult {
        let owner = student?.id
        let regionID = region.id
        let session = currentSessionGeneration
        let selection = currentStudentGeneration
        let scope = gamificationScope
        let list = try await works(group: .available)
        var overrides = GamificationOverrides.load(scope: scope)
        var completed = 0
        var stars = 0
        var failures = 0
        for work in list where work.isPointsAvailable == true && !overrides.claimedWorkIDs.contains(work.id) {
            guard !Task.isCancelled, student?.id == owner, region.id == regionID, currentSessionGeneration == session, currentStudentGeneration == selection else { throw CancellationError() }
            do {
                try await claimStars(work)
                overrides.claimedWorkIDs.insert(work.id)
                overrides.save(scope: scope)
                guard !Task.isCancelled, student?.id == owner, region.id == regionID, currentSessionGeneration == session, currentStudentGeneration == selection else { throw CancellationError() }
                completed += 1
                stars += work.points ?? work.coinsCount ?? 0
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                failures += 1
                continue
            }
        }
        overrides.save(scope: scope)
        if completed > 0 { await refreshServices(section: "game") }
        return AutoCompleteResult(completedCount: completed, starsEarned: stars, failedCount: failures)
    }

    /// Открытие награды из витрины: списывает звёзды локально, если хватает.
    @discardableResult
    func unlockReward(_ reward: RewardItemDTO) -> Bool {
        guard let id = reward.id.map(String.init) else { return false }
        var overrides = GamificationOverrides.load(scope: gamificationScope)
        if overrides.unlockedRewardIDs.contains(id) { return true }
        let cost = reward.points ?? 0
        guard overrides.infiniteStars || starBalance >= cost else { return false }
        if !overrides.infiniteStars { overrides.spentStars += cost }
        overrides.unlockedRewardIDs.insert(id)
        overrides.save(scope: gamificationScope)
        objectWillChange.send()
        return true
    }

    func isRewardUnlocked(_ reward: RewardItemDTO) -> Bool {
        guard let id = reward.id.map(String.init) else { return reward.isUnlocked == true }
        return reward.isUnlocked == true || GamificationOverrides.load(scope: gamificationScope).unlockedRewardIDs.contains(id)
    }
}

// MARK: - Панель геймификации

struct GamificationTuningView: View {
    @EnvironmentObject var diary: Diary
    @Environment(\.colorScheme) private var colorScheme
    @State private var autoCompleting = false
    @State private var result: AutoCompleteResult?
    @State private var error: String?

    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                balanceCard
                infiniteCard
                autoCompleteCard
                if let result {
                    Text(result.message).font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let error {
                    Text(error).font(.footnote).foregroundStyle(Color(hex: 0xC62828))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(16)
        }
        .background(palette.surface.ignoresSafeArea())
        .navigationTitle("Звёзды")
    }

    private var balanceCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "star.fill").foregroundStyle(.orange)
                Text("Баланс").font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(diary.starBalance) ★").font(.title3.weight(.bold))
            }
            Text("Задания за звёзды сдаются кнопкой ниже — сервер начисляет их по одному, как в приложении.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceContainerLow, in: ExpressiveShapes.card)
    }

    private var infiniteCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Бесконечные звёзды", isOn: Binding(
                get: { diary.infiniteStarsEnabled },
                set: { diary.setInfiniteStars($0) }
            ))
            .font(.subheadline.weight(.semibold))
            Text("Открывает награды без списания баланса. Влияет только на этот телефон.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceContainerLow, in: ExpressiveShapes.card)
    }

    private var autoCompleteCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                guard !autoCompleting else { return }
                autoCompleting = true
                result = nil
                error = nil
                Task {
                    do { result = try await diary.autoCompleteAllQuests() }
                    catch { self.error = error.localizedDescription }
                    autoCompleting = false
                }
            } label: {
                HStack {
                    if autoCompleting { ProgressView().tint(.white) }
                    Text(autoCompleting ? "Сдаём задания…" : "Сдать все готовые задания")
                        .font(.subheadline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(palette.primary, in: Capsule())
                .foregroundStyle(palette.onPrimary)
            }
            .buttonStyle(.plain)
            .disabled(autoCompleting)
            Text("Проходит по всем доступным заданиям с кнопкой «Получить звёзды» и начисляет их по очереди.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceContainerLow, in: ExpressiveShapes.card)
    }
}
