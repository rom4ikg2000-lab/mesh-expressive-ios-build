# AUDIT-ARCH — архитектура MeshExpressive (iOS)

**Дата:** 2026-12-06  
**Источник:** `C:\Users\SKIBIDIST\WorkBuddy AI\2026-12-05-16-43-55\mesh-expressive-ios`  
**Режим:** только чтение. Код не менялся, сборка и тесты не запускались, поведение на живом бэкенде не проверялось. Все цифры ниже — статический подсчёт по файлам.

## Вердикт

Приложение выглядит как SwiftUI-клиент, но архитектурно это **один `@MainActor`-объект `Diary`**, который одновременно является session store, HTTP-клиентом, кэшем, доменной моделью и набором feature-API. Отдельного слоя репозиториев нет, а view знает endpoint'ы, HTTP-коды и владеет сетевыми задачами.

Это не вопрос вкуса. Из такой схемы напрямую следуют:

- гонки при logout и смене профиля;
- разное поведение при истёкшем токене в зависимости от экрана;
- ошибки, которые превращаются в «данных нет» или «обновлений нет»;
- тесты, которые проверяют DTO и чистые функции, но не проверяют ни один пользовательский сценарий целиком.

## 1. Метрики

| Показатель | Значение |
|---|---:|
| Production-файлы | 29 `.swift` |
| Production-строки | 9 120 |
| Тестовые файлы / строки | 9 / 1 179 |
| Тестовые функции | 46 |
| `Diary` | 650 строк (`App.swift:224-873`), 32 `@Published` |
| Файлы с `extension Diary` | 11 |
| `App.swift` | 1 310 строк: модели — 1-223, `Diary` — 224-873, app + view — 875-1310 |
| Независимые HTTP-пути | не менее 10 |

«Независимые HTTP-пути» — это `Diary.get`, `requestData`, `fetchExternal`, `schoolData`, `partnerLink`, `gosuslugiRequest`, загрузка вложений портфолио, `MeshAuth.request`, `GosuslugiAuth.postJSON/postForm`, `UpdateChecker.latest`.

## 2. Фактические слои

| Слой | Где живёт сейчас | Что не так |
|---|---|---|
| View | `DashboardView`, `WeekViews`, `App.swift:875-1310`, feature-файлы | Читает десятки полей одного `Diary`, иногда строит API-пути и разбирает HTTP-коды |
| View state | `@State` внутри view | Загрузка, ошибки, отмена и гонки переехали в SwiftUI-body |
| Domain state | `@Published` в `Diary` | Один объект на расписание, оценки, питание, подарки, уведомления |
| Transport | методы `Diary` + `MeshAuth` + `GosuslugiAuth` | 10 путей с разными правилами 401, кэша и заголовков |
| Auth | `MeshAuth`, `GosuslugiAuth`, `refreshTask` | Два single-flight-механизма и три разные политики refresh |
| DTO | часто в файле экрана (`PortfolioDetails.swift:17-68`, `Gifts.swift`, `Gradebook.swift`) | Нет отдельного слоя моделей API |
| Feature API | `extension Diary` в 11 файлах | Каждая фича дописывает методы в общий объект |

## 3. Где намешано и что течёт

### A1. `Diary` — god object и единственная точка входа (P0)

`App.swift:224-873` содержит 32 `@Published`, включая `token`, `region`, `students`, `student`, `lessons`, `homeworks`, `marks`, `subjects`, `attendance`, `visits`, `rewards`, `events`, `mealBalance`, `mealOrders`, `gameProfile`, три loading-флага и семь error-полей. Любое изменение любого из них инвалидирует все view, подписанные на `diary` через `@EnvironmentObject`.

Дополнительно `Diary` — это `@MainActor`-класс, поэтому на главном акторе выполняются не только изменения состояния, но и:

- `JSONDecoder().decode` в `get` (`App.swift:486`);
- вычисление кэш-ключа (`App.swift:366-372`);
- сборка multipart-тела и чтение файла в `uploadHomework` (`App.swift:757-775`);
- разбор ответов в extension-методах, которые возвращают `Data` и декодируют его сами (например, `Classmates.swift:133-138`).

Сетевой `await` главный актор отпускает, но декодирование и подготовка данных — нет. Для больших ответов (неделя расписания, оценки, портфолио) это прямой путь к подтормаживанию на слабом устройстве.

Фичи дописываются в тот же объект: `Vacations.swift:114`, `StudentCard.swift:101`, `Gradebook.swift:262`, `Gifts.swift:115`, `ExamPrep.swift:167`, `PortfolioDetails.swift:124`, `Notifications.swift:209`, `Classmates.swift:116`, `SoftSkills.swift:319`, `Gosuslugi.swift:575`, `StarWorks.swift:17`. Границы фичи нет: чтобы добавить питание, нужно менять общий `Diary`.

### A2. Транспорт размножен, 401 обрабатывается по-разному (P0)

Один и тот же запрос может идти через разные механизмы:

| Путь | Где | 401 / refresh |
|---|---|---|
| `get<T>` | `App.swift:445-489` | `auth.refresh(region:)`, **без учёта Gosuslugi** (`468-481`) |
| `requestData` | `App.swift:491-527` | `refreshAccessToken()`, провайдер учитывается (`513-521`) |
| `fetchExternal` | `App.swift:529-559` | `auth.refresh()` без региона и провайдера (`543-554`) |
| `schoolData` | `App.swift:796-818` | 401 не обрабатывается вообще |
| `partnerLink` | `App.swift:819-841` | 401 не обрабатывается; хост жёстко `school.mos.ru` (`821`) |
| `gosuslugiRequest` | `Gosuslugi.swift:576-601` | свой refresh, без single-flight и без проверки поколения сессии |
| Портфолио-вложение | `PortfolioDetails.swift:132-189` | свой ручной retry на 401 (`153-162`) |
| `MeshAuth.request` | `Auth.swift:94-108` | свой `URLSession.shared` |
| `GosuslugiAuth` | `Gosuslugi.swift:189-219` | свой `URLSession.shared` |
| `UpdateChecker` | `Update.swift:59-75` | отдельный GitHub-клиент |

Следствия:

- при истёкшем токене экран, который ходит через `schoolData` или `setHomeworkDone`, покажет ошибку вместо refresh;
- в Gosuslugi-регионе `get` может пойти в `MeshAuth.refresh` вместо `GosuslugiAuth.refreshSession`;
- `partnerLink` и загрузка вложений портфолио игнорируют региональный `apiSchoolUrl`, хотя комментарий в `App.swift:709-710` обещает обратное;
- тесты могут проверить только те пути, которые используют инжектированный `readSession`.

### A3. View знает про HTTP и endpoint'ы (P1)

Буквально `URLSession` в `body` нет, но граница уже протекла:

- `ResultsView` собирает `/api/portfolio/app/persons/...` (`Results.swift:56,70`);
- `RankView` собирает `/api/ej/rating/v1/rank/class` (`DiaryLists.swift:103-105`);
- `GradeSimulationView` собирает `/api/ej/core/family/v1/school_settings/rounding_limits` (`GradeSimulation.swift:136`);
- `StudentCardView` разбирает `AuthError.server(401/403)` и показывает «нет доступа» (`StudentCard.swift:387-389`);
- `PortfolioDetailView` владеет `Task`, отменой загрузки и состоянием скачивания (`PortfolioDetails.swift:348-379`);
- `HomeworkMaterialsView` вызывает `diary.schoolData` и `diary.partnerLink` (`HomeworkMaterials.swift:103,115`);
- `StarWorks.swift` объявляет `URLSessionTaskDelegate` рядом с view (`StarWorks.swift:64-70`).

То есть view не создаёт `URLSession`, но знает HTTP-семантику, пути и коды. При смене API придётся править экраны; мокать экран без сети нельзя.

### A4. DTO и feature-логика лежат в файлах экранов (P1)

`PortfolioDetails.swift` содержит DTO (`17-68`), сетевой метод `Diary` (`124-190`) и view (`192-381`). `Gosuslugi.swift` содержит OAuth, маппер, `Diary`-extension и UI-части. `Gradebook.swift` — DTO, форматирование оценок, `Diary`-extension и view. `Notifications.swift` — DTO, `UserDefaults`, планировщик уведомлений, `Diary`-extension и `SettingsView`.

Это удобно для быстрого вертикального среза, но плохо для границ: тест DTO тянет весь файл, а изменение сетевого метода и вёрстки происходит в одном диффе.

## 4. Гонки и состояние

### R1. Logout не является барьером: EPGU-запрос может вернуть токен после выхода (P0)

Сценарий:

1. Пользователь выходит: `logout` увеличивает `sessionGeneration`, удаляет токены из Keychain и обнуляет `token` (`App.swift:352-364`).
2. В этот момент уже летит `gosuslugiRequest`. Сервер отвечает 401.
3. `gosuslugiRequest` вызывает `gosuslugiAuth.refreshSession()` и **без проверки `sessionGeneration`** делает `self.token = newToken` (`Gosuslugi.swift:589-597`).
4. `refreshSession` при этом пишет `mesh_token` и `epgu_access_token` обратно в Keychain (`Gosuslugi.swift:332-336,370-375`).

Итог: после logout приложение снова считает пользователя авторизованным, но `student` пуст. Это не теоретическая гонка: `logout` отменяет только `refreshTask`, а обычные запросы не отслеживаются.

Параллельно два 401 от EPGU могут запустить два `refreshSession` без single-flight; последний записавший токен выигрывает.

### R2. Кэш и состояние переживают logout / смену профиля (P0/P1)

- Запись кэша выполняется в `Task.detached` (`App.swift:379-384`). `logout` удаляет каталог (`361-362`), но detached-запись может выполниться после удаления и создать каталог заново с данными старого пользователя.
- Кэш-ключ берёт **изменяемый** `profileID` (`App.swift:370`). Если профиль переключился, пока запрос летел, старый ответ может быть записан в namespace нового профиля.
- Для пути `/profile` ключ вообще равен строке `"profile"` (`370`), без аккаунта и региона.
- `logout` чистит 13 ключей Keychain (`360`), но не удаляет `epgu_device_id` (`Gosuslugi.swift:165-168`), `mesh_seen_notification_ids`/`*.feed`/`*.grades` (`Notifications.swift:94,218-219,241`), `mesh_skipped_release` (`Update.swift:52`). После смены пользователя на устройстве остаются его notification-снимки и пропущенный релиз.
- При смене ученика в `ProfileView` меняется `student`, очищаются периоды и каникулы, запускается `refresh()` (`ProfileView.swift:165-174`), но `lessons`, `homeworks`, `marks`, `subjects` не очищаются. До завершения нового `refreshWeek` на экране могут быть данные предыдущего ребёнка (`App.swift:584-587`).

### R3. Записывающие операции обходят транспорт и не отменяются (P1)

`setHomeworkDone` (`App.swift:718-734`), `uploadHomework` (`757-779`), `deleteHomeworkAttachment` (`780-792`) и `schoolData` (`796-818`) идут через `URLSession.shared`:

- не используют инжектированный `readSession`, поэтому не мокаются;
- не обрабатывают 401;
- `setHomeworkDone` при отсутствии `id`/`token`/`url` молча выходит (`719-720`) — пользователь не узнает, что действие не выполнено;
- `uploadHomework` читает файл и собирает multipart на главном акторе (`761-766`);
- после успешной записи вызывается `refreshWeek()` (`732,778,791`), и если он упадёт, список очистится (`684-688,702-706`) — серверное изменение уже есть, а UI показывает ошибку и пустоту.

### R4. Несколько параллельных загрузок на один экран (P1)

- `GradebookView`: `.task` и `.onChange` запускают `loadAttestation()` независимо (`Gradebook.swift:368-372,385-397,404-412`). Нет поколения, отмены предыдущего запроса и проверки, что ответ соответствует выбранному году/семестру. Поздний ответ может перезаписать ранний, а `loading = false` — снять прогресс, пока второй запрос ещё летит (`600-622`).
- `StudentCardView`: `loadCardAndQr()` и `refreshQrOnly()` оба пишут `state` (`367-407`). Кнопка обновления блокируется только по `qrRefreshing`, а не по идущей загрузке карточки.
- `GiftsView`: `.task(id:)` (`312-314`), кнопки «Повторить» (`340-342,437`) и переключение вкладок запускают новые задачи; каждый раздел имеет свой loading-флаг, но отмены и общего поколения нет.
- `refreshServices`: один `serviceLoading` на все сервисы (`App.swift:844`), `servicesErrors = [:]` стирает ошибки всех разделов при загрузке одного (`847`), нет проверки `student.id`/`sessionGeneration` после `await` — ответ старого ученика может лечь в состояние нового (`843-872`).
- `refreshVacations` не имеет in-flight dedupe; её одновременно могут вызвать `DashboardView` (`80-85`) и `WeeklyScheduleView` (`166`), а проверка `student.id` делается только в конце (`Vacations.swift:115-141`). `vacationsLoading` при этом общий.

### R5. Offline-кэш непрозрачен и не сбрасывается (P2)

`get` падает в кэш только для шести `URLError`-кодов (`App.swift:460`). Если кэш повреждён, ошибка декодирования заменит сетевую ошибку (`461`) — пользователь увидит странный `DecodingError` вместо «нет сети». TTL, версии схемы и метки времени нет. `offline` выставляется в `true` при чтении кэша (`463`), но сбрасывается только в `refresh()` (`593`) и `logout()` (`363`); успешный `get` его не сбрасывает. После одного офлайн-чтения баннер «нет сети» может висеть при восстановленной сети.

### R6. Login не атомарен (P1)

`login` и `loginWithManualToken` сначала записывают `token`, затем вызывают `loadProfile` (`App.swift:333-344,347-351`). Если `loadProfile` падает, `token` уже сохранён и не равен `nil`. `ContentView` считает пользователя вошедшим и показывает основную вкладку, где `student == nil`; ошибка видна только в расписании (`WeekViews.swift:129-131`). Нужно либо коммитить сессию после успешного профиля, либо иметь явное состояние `.authenticatedWithoutProfile`.

## 5. Проглоченные ошибки

Ниже — не все `try?` в проекте, а те, где пользователь видит **ложный успех или пустоту** вместо ошибки.

| Где | Что глотается | Что видит пользователь |
|---|---|---|
| `Notifications.swift:222,245,259` | Лента уведомлений, одноклассники, оценки — все через `try?`; функция возвращает 0 | «Новых событий пока нет» (`Notifications.swift:355-357`), даже если сеть упала |
| `Gosuslugi.swift:621-629` | 10 ответов `202` подряд → `return []` | Пустой дневник без ошибки; `refresh` мапит пустые массивы (`App.swift:608-616`) |
| `Gifts.swift:123` | `try?` при декодировании ответа на ежедневный подарок | `claimDaily` видит `nil` и пишет «Ежедневный подарок получен!» (`Gifts.swift:565-576`) |
| `Gifts.swift:972-980` | Все три начальные загрузки через `try?` | Пустая витрина/класс без ошибки |
| `App.swift:631` | `corePeriods` через `try?` | Периоды молча подменяются fallback-логикой |
| `Update.swift:92` + `ProfileView.swift:199-203` | `try? await latest()` | «Обновлений нет — у вас последняя сборка» при любой сетевой ошибке |
| `Auth.swift:268` | Первый refresh-запрос через `try?`, тело ошибки теряется | Диагностика неудачного refresh исчезает, срабатывает запасной путь |
| `App.swift:719-720` | Guard в `setHomeworkDone` молча выходит | Кнопка «выполнено» ничего не делает и не сообщает почему |

Отдельно: `loadProfile` при `profileID == "0"` делает `try? await get("/api/ej/acl/...profile_info")` (`App.swift:570`). Если этот запрос падает, код идёт дальше и маскирует причину.

## 6. Что тестируется, а что нет

### 6.1. Что реально покрыто

46 тестов в 9 файлах — это в основном **DTO, чистые функции и несколько GET-расширений**:

- `WeekTests` — границы недели, часовой пояс, `dueDay` домашнего задания;
- `FeatureSuiteTests` — каникулы, периоды, вложения портфолио, 403 при скачивании;
- `AcademicExtrasTests` — academic years, soft skills diff, аттестация, сетевые `fetchSoftSkills`/save/delete через `URLProtocol`;
- `SocialFeaturesTests` — студенческий билет и QR, одноклассники, подарки;
- `ExamPrepTests` — формы каталога и fallback-запросы;
- `RegionAndNotificationTests` — rewrite путей, кастомный регион, тихие часы, дедупликация, EPGU-маппинг;
- `ServiceTests` — взвешенное среднее, материалы, рейтинг, ссылки;
- `DecodingTests` — ID, профиль, вложения, календарь, посещения, оценки;
- `GradeForecastTests` — пороги и прогноз.

Это полезные тесты, но они проверяют **нижний слой**, а не сценарии приложения.

### 6.2. Что не покрыто

- `Diary.refresh()`, `refreshWeek()`, `loadProfile()` — оркестрация, поколения, частичные ошибки;
- `login`, `logout`, refresh токена, single-flight, поведение при истёкшем токене;
- кэш, offline-fallback, TTL, смена профиля, очистка после logout;
- `setHomeworkDone`, `uploadHomework`, `deleteHomeworkAttachment`, `schoolData`, `partnerLink`;
- `pollNotificationsAndChanges` (проверяются только чистые helper'ы);
- состояния экранов: `GradebookView`, `StudentCardView`, `GiftsView`, `PortfolioDetailView`;
- маппинг ошибок в пользовательские сообщения;
- гонки и отмена задач.

### 6.3. Почему это структурно трудно тестировать

1. **`Diary` создаёт реальное окружение в инициализаторе.** `token` читается из Keychain, `region` — из `UserDefaults`, `profileID` — из Keychain (`App.swift:226-227,269-276`). Тест может стартовать с токеном реального пользователя, если тесты запускаются на устройстве/симуляторе с установленным приложением.
2. **Инжектируется только `readSession`.** Записывающие методы, `Auth`, `GosuslugiAuth` и `UpdateChecker` используют `URLSession.shared` (`App.swift:729,775,788,813,832`; `Auth.swift:101`; `Gosuslugi.swift:197,214`; `Update.swift:65`). Их нельзя перехватить тем же `URLProtocol`.
3. **Нет инжектируемых часов и хранилищ.** `Date()` и `Calendar.current` зашиты в `Diary` (`App.swift:255,259,266,294,596,625`), `UserDefaults.standard` — в `Notifications`, `Update`, `Regions`, Keychain — через статический `SecureStore`.
4. **View принимает конкретный `Diary`.** `@EnvironmentObject var diary: Diary` и `@ObservedObject var diary: Diary` (`Gradebook.swift:313`) не позволяют подставить протокол или stub. Логика загрузки живёт в `@State` view, а не в view model.
5. **Тестовые моки — глобальные статические.** `FeatureMockURLProtocol.handler`, `SocialFeaturesMockURLProtocol.handler` и аналоги в других файлах (`FeatureSuiteTests.swift:4-26`, `SocialFeaturesTests.swift:4-26`) не безопасны при параллельном запуске и требуют ручного сброса.
6. **CI не гоняет тесты на push.** Тесты запускаются только в `build.yml` по `workflow_dispatch` (`build.yml:2,14-17`). `check.yml` на push лишь печатает версию Xcode (`check.yml:1-10`), поэтому регрессии не блокируются.

## 7. Семь конкретных улучшений

### 1. Вынести транспорт в один `APIClient` (P0)

**Сейчас:** 10 путей, разные 401, разные заголовки, `readSession` и `URLSession.shared` вперемешку.

**Что сделать:** ввести `APIClient` (actor или `nonisolated` сервис) с одним методом `send(_ endpoint:)`. Внутри:

- `Endpoint` с path/method/query/body/auth/region;
- единая сборка заголовков;
- единый 401-single-flight **по провайдеру** (mesh / gosuslugi);
- декодирование вне главного актора;
- typed `APIError` вместо `URLError`/`AuthError`/`DecodingError` вразнобой.

**Критерий готовности:** `rg "URLSession" MeshExpressive` находит только `APIClient` (и, при желании, отдельный `UpdateChecker`); `Diary` больше не хранит `readSession`; тест с пятью одновременными 401 делает один refresh; logout во время refresh не возвращает токен.

### 2. Разделить `Diary` на доменные хранилища (P0)

**Сейчас:** 32 `@Published` в одном объекте.

**Что сделать:** как минимум `SessionStore` (token, region, profileID, `sessionGeneration`), `ScheduleStore` (`selectedDay`, `lessons`, `homeworks`, `weekRequest`), `GradesStore` (`marks`, `subjects`, `corePeriods`), `ServicesStore` (`visits`, `rewards`, `mealBalance`, `gameProfile`), `NotificationsStore`. Ввести протоколы и передавать их во view через environment.

**Критерий готовности:** смена `selectedDay` не инвалидирует экран оценок; смена профиля сразу очищает расписание; ни один view не читает больше 5-7 полей одного объекта.

### 3. Сделать сессию и кэш атомарными (P0)

**Сейчас:** logout, refresh, cache и profile switch живут в разных местах и не знают о поколениях друг друга.

**Что сделать:** ввести `SessionKey` (`region + accountID + studentID + schemaVersion`) и `CacheActor`. Все записи кэша идут через актор с проверкой поколения; logout инвалидирует поколение, отменяет запросы и удаляет каталог **после** того, как актор завершил очередь. Все refresh-пути проверяют `SessionKey` перед записью токена. `logout` чистит Keychain, `UserDefaults`-снимки уведомлений и `epgu_device_id`.

**Критерий готовности:** тест «401 после logout не восстанавливает `mesh_token`»; тест «после logout каталог кэша не появляется снова»; тест «два ученика не видят данные друг друга».

### 4. Ввести `Loadable<T>` и отмену задач на экран (P1)

**Сейчас:** семь error-полей в `Diary`, три loading-флага и локальные `@State` в каждом view.

**Что сделать:** один enum:

```swift
enum Loadable<Value> {
    case idle
    case loading
    case loaded(Value, isStale: Bool)
    case failed(AppError, retry: () async -> Void)
}
```

Плюс хранимая `Task` и правило «новый запрос отменяет предыдущий». Перевести на него `GradebookView`, `StudentCardView`, `GiftsView`, `PortfolioDetailView`, `ExamPrepTasksView`, `LoadedRows`.

**Критерий готовности:** при смене года в зачётке старый ответ не перезаписывает новый; при ошибке последние данные остаются на экране с плашкой «устарело»; повторная загрузка не плодит параллельные запросы.

### 5. Разнести feature-API по репозиториям, а не по `extension Diary` (P1)

**Сейчас:** `extension Diary` в 11 файлах, endpoint'ы в view, DTO в файлах экранов.

**Что сделать:** `ScheduleRepository`, `GradesRepository`, `ServicesRepository`, `GiftsRepository`, `StudentCardRepository`, `NotificationsRepository`, `AuthRepository`. У каждого — протокол и реализация на `APIClient`. DTO — рядом с репозиторием, не в view-файле. View получает view model, а не `Diary`.

**Критерий готовности:** в `ResultsView`, `RankView`, `GradeSimulationView` нет строк API-путей; `StudentCardView` не сравнивает `AuthError.server(401)`; сетевые тесты используют stub-репозиторий, а не `URLProtocol` с глобальным handler.

### 6. Ввести единую политику ошибок и логирование (P1)

**Сейчас:** `try?` в пользовательских сценариях, шесть error-строк, отсутствие логов.

**Что сделать:** `AppError` с категориями `cancelled / offline / unauthorized / http(status) / decoding / validation`; один `userMessage`; запрет `try?` в местах, где пользователь ждёт результат (проверять grep в CI); `OSLog` с категориями `network`, `auth`, `cache`, `notifications`. Для `pollNotificationsAndChanges` возвращать `Result`, а не 0; для EPGU — ошибку по таймауту, а не пустой массив.

**Критерий готовности:** тесты на 500/401/timeout дают видимое сообщение; «Проверить сейчас» при упавшей сети показывает ошибку; `claimDailySystemGift` не выдаёт ошибку декодирования за успех.

### 7. Сделать тестовый harness и включить тесты в CI (P1/P2)

**Сейчас:** только `readSession`; всё остальное — реальные Keychain/UserDefaults/Date; тесты идут вручную.

**Что сделать:** инжектировать `Clock`, `KeychainStoring`, `DefaultsStoring`, `AuthServicing`, `CacheStoring`; дать `Diary`/view model инициализатор с этими зависимостями; моки — экземплярные, не статические; добавить тесты на refresh single-flight, logout, cache fallback, profile switch, notification dedupe, записывающие методы. В CI запускать `xcodebuild test` на push/PR, а не только по кнопке.

**Критерий готовности:** тесты проходят без сети и без реального Keychain, могут идти параллельно; новый баг в logout/refresh ловится тестом, а не ручным прогоном.

## 8. Порядок внедрения

1. **Сначала 1 и 3** — транспорт и атомарная сессия. Это самые опасные дефекты (токен после logout, чужие данные из кэша).
2. **Потом 2 и 4** — разделение состояния и `Loadable`. После них станет видно, какие view действительно нужны.
3. **Затем 5 и 6** — репозитории и ошибки. Это уменьшит diff при следующих фичах.
4. **7 — параллельно с первого шага**, иначе рефакторинг будет вслепую.

Начинать с массового переписывания view не стоит: `Diary` используется везде. Безопаснее «удушение» (strangler): новый `APIClient` и repositories вводятся рядом, а старые методы `Diary` переводятся на них по одному, с тестами на каждый перенесённый путь.

## 9. Границы аудита

- Сборка не запускалась, Instruments не снимался, сетевые ответы не проверялись; это статический разбор.
- `docs/audits/AUDIT-PERF.md` и `docs/audits/AUDIT-UX.md` уже покрывают производительность и визуальные проблемы; здесь они не дублируются.
- Номера строк актуальны для текущей копии; после изменений их нужно перепроверять.
