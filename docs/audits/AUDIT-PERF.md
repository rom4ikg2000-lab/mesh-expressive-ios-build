# AUDIT-PERF — SwiftUI клиент дневника МЭШ

**Цель:** аудит узких мест производительности на iPhone X (A11, iOS 16.7.12). Код не менялся, сборка не запускалась, замеры не снимались. Где нет измерений, написано «оценка». Источник — чтение репозитория `MeshExpressive/` (локальная копия `C:\Users\SKIBIDIST\WorkBuddy AI\2026-12-05-16-43-55\mesh-expressive-ios`).

## Методология (что измерять)

- **Time Profiler (Instruments)** — какие `body` и вычисляемые свойства потребляют CPU на прокрутке списков и при переключении вкладок.
- **SwiftUI `_printChanges()` / Debug View Hierarchy** — какие вью перерисовываются при каждом `@Published` изменениях `Diary`.
- **Count `DateFormatter` init** в Time Profiler / Instruments — затраты форматирования дат в строках списков.
- **Core Animation / Core Animation FPS** (Инструмент Core Animation) — пропущенные кадры на iPhone X при скролле `List`/`ScrollView`.
- **Network instrument** — дублирующиеся HTTP-запросы при переключении вкладок, возврате в приложение (`.active`) и фоновом обновлении.
- **Xcode Memory Graph Debugger / Allocations** — рост памяти от картинок, кэша ответов, Task.
- **Energy log (Xcode Organizer / Instruments Energy Log)** — фоновые задачи, опросы уведомлений, таймеры.

---

## 1. Ререндеры (один ObservableObject на всё приложение)

### F1. God-объект `Diary` — один `@EnvironmentObject` на все экраны
**Где:** `App.swift:224-873` — `@MainActor final class Diary: ObservableObject` с ~30 `@Published` свойствами (`token`, `region`, `students`, `student`, `lessons`, `homeworks`, `marks`, `subjects`, `corePeriods`, `attendance`, `visits`, `rewards`, `events`, `mealBalance`, `mealOrders`, `gameProfile`, `busy`, `offline`, `errors` и т.д.). Все экраны читают его через `@EnvironmentObject var diary`: `DashboardView`, `WeeklyScheduleView`, `HomeworkListView`, `GradebookView`, `ProfileView`, `SettingsView`, `LessonView`, `HomeworkView`, `AttendanceView`, `VisitsView`, `MealsView`, `PortfolioView`, `GameProfileView`, `SubjectDetail`, `RankView`.

**Почему дорого:** любое изменение любого `@Published` (даже флага `busy`/`offline` или ошибки одного раздела) помечает как dirty все вью, подписанные на `diary`, и SwiftUI пересчитывает их `body`. На iPhone X (A11) полная перерисовка экрана со списками и карточками при каждом тике сети — заметные задержки и пропущенные кадры.

**Чем измерить:** `_printChanges()` в `body` подозрительных вью; Time Profiler показывает время в `body` / `observationRegistrar`; Debug View Hierarchy — число перерисовок при смене `busy` или приёме ответа сети.

**Что менять:** разбить `Diary` на доменные `@Observable` (iOS 16+) или узкие `ObservableObject` с отдельными `@Published`-подмножествами (расписание, оценки, питание, профиль, уведомления). Каждая вью читает только нужные поля; вычисляемые свойства (`overallAverageText`, `dayLessons`, `scopedSubjects`) закешировать/мемоизировать.

**Ожидаемый эффект:**只有 изменение соответствующего домена перерисовывает экран. **L.**

---

### F2. `DashboardView.overallAverageText` — редукция по всем предметам в computed property
**Где:** `DashboardView.swift:28-35` (читает `diary.scopedSubjects`).

**Почему дорого:** `compactMap` + `reduce` по всем средним оценкам при каждом пересчёте `body` главной страницы.

**Чем измерить:** Time Profiler, визит `overallAverageText` при скролле/подписке.

**Что менять:** memoize (хранить последнее вычисленное значение, инвалидировать при изменении `subjects`/`selectedPeriod`).

**Ожидаемый эффект:** **S/M.**

---

### F3. `DashboardView.dayLessons` / `upcomingHomeworks` — фильтрация всего массива в computed
**Где:** `DashboardView.swift:43-52`.

**Почему дорого:** `diary.lessons.filter { $0.dayKey == key }` и `diary.homeworks.filter ... prefix(3)` считаются в computed свойстве, которое входит в `body` `ScrollView`.

**Чем измерить:** Time Profiler при переключении «Сегодня/Завтра» и при приёме расписания.

**Что менять:** предварительно сгруппировать уроки по `dayKey` (словарь) и кэшировать ближайшие ДЗ; не фильтровать полные массивы в теле.

**Ожидаемый эффект:** **M.**

---

### F4. Вычисляемые свойства `Diary` (`studyPeriods`, `selectedPeriod`, `scopedSubjects`, `latestCompletedPeriodID`)
**Где:** `App.swift:283-302`.

**Почему дорого:** зависят от published массивов `subjects`, `corePeriods`, `marks`; пересчитываются при любом изменении любого из них и используются во вкладке «Оценки».

**Чем измерить:** `_printChanges()` на вкладке Оценки.

**Что менять:** кэшировать с инвалидацией при изменении исходных массивов.

**Ожидаемый эффект:** **M.**

---

## 2. Списки: ForEach, ленивость, вычисления в body, форматтеры

### F5. `readableDate()` создаёт два `DateFormatter` на каждый вызов
**Где:** `App.swift:200-208`. Вызывается внутри `ForEach` строк списков: оценки (`mainTabView` стр. 1067, `SubjectDetail` стр. 1292), ДЗ (`DashboardView` стр. 315), посещаемость (`AttendanceView` стр. 189), проходы (`VisitsView` стр. 198), портфолио (`PortfolioView` стр. 1236, `Gradebook` стр. 503/574).

**Почему дорого:** `DateFormatter` — тяжёлый объект; создание двух экземпляров на каждую строку списка при каждом рендере на iPhone X заметно тормозит скролл.

**Чем измерить:** Instruments — count инициализаций `DateFormatter`; Time Profiler показывает время внутри `readableDate`.

**Что менять:** один кэшированный статический форматтер (или `Date.FormattedStyle` / `DateFormatter` по ключу формата); форматировать дату один раз при загрузке модели, а не в `body`.

**Ожидаемый эффект:** **M.**

---

### F6. `dayCaption()` создаёт `DateFormatter` на каждый вызов
**Где:** `WeekViews.swift:10-16`. Вызывается в `WeekHeader` (стр. 32, 49-57) и `homeworkSections` (стр. 267).

**Почему дорого:** форматтер создаётся на каждый заголовок недели и день при каждом рендере planner.

**Чем измерить:** Time Profiler, визиты `dayCaption` при скролле расписания/заданий.

**Что менять:** кэшированный форматтер или готовые строки в модели.

**Ожидаемый эффект:** **S/M.**

---

### F7. `DiaryDatePicker` создаёт `Date.FormatStyle` inline в теле
**Где:** `DiaryLists.swift:41-43`.

**Почему дорого:** `Date.FormatStyle(...)` конструируется при каждой оценке `body` пикера даты.

**Чем измерить:** Time Profiler при открытии `RankView`/пикера даты.

**Что менять:** вынести форматтер в `let` константу вне `body` или использовать `formatted(date:time:)` с кэшированием.

**Ожидаемый эффект:** **S.**

---

### F8. `RankView` — принудительное пересоздание списка через `.id` и `refresh = UUID()`
**Где:** `DiaryLists.swift:53-88`. `.id("\(day.timeIntervalSince1970)/\(subjectID ?? 0)/\(diary.student?.id ?? 0)/\(refresh)")` (стр. 87); `refreshable { refresh = UUID() }` (стр. 88). `place()` вызывается 2–3 раза на строку (73, 79, 82).

**Почему дорого:** смена `refresh` заставляет SwiftUI уничтожать и пересоздавать весь `List` вместо обновления строк; фильтрация и сортировка `ranks` в теле.

**Чем измерить:** Debug View Hierarchy / `_printChanges()` при нажатии «Обновить».

**Что менять:** убрать `.id` с UUID; стабильные идентификаторы строк (`id: \.personId` или комплект); `place()` вычислить один раз в модель строки.

**Ожидаемый эффект:** **M.**

---

### F9. `WeeklyScheduleView` / `HomeworkListView` — вычисления и группировка в теле
**Где:** `WeekViews.swift:135-157`, `HomeworkListView:252-261` (`Dictionary(grouping:)`, фильтрация всего `diary.homeworks`).

**Почему дорого:** группировка и фильтрация выполняются в `body` при каждом рендере; `List` ленива по строкам, но вычисления секций — нет.

**Чем измерить:** Time Profiler при скролле расписания и переключении фильтра ДЗ.

**Что менять:** предварительно сгруппировать_homework_ по датам в `@State`/модели при изменении `diary.homeworks` или фильтра; не группировать в `body`.

**Ожидаемый эффект:** **M.**

---

### F10. `ForEach(..., id: \.offset)` вместо стабильных идентификаторов
**Где:** `LessonView` (строки 1124, 1125), `HomeworkView` (стр. 1155), `DashboardView` (строки 224, 297), `Gradebook` (строки 478, 567), `WeekViews` (стр. 148).

**Почему дорого:** `id: \.offset` нестабилен при вставке/удалении/сортировке — SwiftJS пересоздаёт строки вместо переиспользования. Для чтения критичность низкая, но при обновлении списка造成ет лишнюю перерисовку.

**Чем изменить:** `id: \.id` для моделей, conforming `Identifiable` (`Mark`, `Homework`, `Lesson`).

**Ожидаемый эффект:** **S.**

---

## 3. Запуск: init / App / onAppear, синхронное чтение с диска, размер кэша

### F11. Сеть при холодном запуске в `.task` корня
**Где:** `App.swift:1082-1084`: `.task(id: diary.weekRequest) { await diary.refreshWeek() }`, `.task { if diary.student == nil { try await diary.loadProfile() } }`, `.task { if pendingUpdate == nil { pendingUpdate = await UpdateChecker.check() } }`.

**Почему дорого:** при запуске сразу выполняются сетевые запросы (профиль, расписание, неделя, GitHub API на обновления). На iPhone X это откладывает первый кадр и тратит трафик ещё до того, как пользователь увидел экран.

**Чем измерить:** Xcode Time Profiler при запуске; Network instrument — сколько запросов до `contentView`.

**Что менять:** убрать сеть из `.task` корня; загружать по мере появления экранов (`.task` на конкретных вью) или из кэша; `UpdateChecker.check()` — только по требованию («Проверить обновления»), не при старте.

**Ожидаемый эффект:** **L** (время до первого кадра).

---

### F12. Сеть при каждом возвращении в приложение
**Где:** `App.swift:915-921` — `.onChange(of: scenePhase) { if phase == .active { ... diary.pollNotificationsAndChanges() } }`.

**Почему дорого:** `pollNotificationsAndChanges()` (Notifications.swift:210-277) делает до 3–4 сетевых запроса (`notifications/search`, `fetchClassmates`, `subject_marks/short`) при каждом возвращении из фона.

**Чем измерить:** Network instrument при переходе фон → актив.

**Что менять:** ограничить частоту опроса (минимум интервал между опросами), кэшировать результат и не запрашивать повторно в коротком окне.

**Ожидаемый эффект:** **M/L** (сеть, батарея).

---

### F13. Фоновая задача `.appRefresh` грузит профиль и опрашивает уведомления
**Где:** `App.swift:886-892`, `Notifications.swift:189-197` (`BGAppRefreshTaskRequest` каждые 15 мин при включённых уведомлениях).

**Почему дорого:** фоновая загрузка профиля + опрос при каждой пробуждении системы.

**Чем измерить:** Energy Log, фоновая сетевая активность.

**Что менять:** уменьшить частоту фонового обновления, делать его только при включённых уведомлениях и только liger запрос (без полного профиля).

**Ожидаемый эффект:** **M** (батарея).

---

### F14. Дисковый кэш ответов без ограничения размера
**Где:** `App.swift:365-385` — `cacheDirectory` (`diary-cache` в `ApplicationSupport`) и `cache(data:for:)` пишет в `Task.detached`, но нет лимита размера и очистки по размеру (только полное удаление при `logout`, стр. 361-362).

**Почему дорого:** кэш растёт бесконечно (ответы расписания, оценок, вложений); на слабом устройстве ограниченный диск и медленный флеш.

**Чем измерить:** размер папки `diary-cache` после недели использования.

**Что менять:** лимит размера кэша (например, 50–100 МБ) с LRU-очисткой старых файлов.

**Ожидаемый эффект:** **M** (память/диск).

---

### F15. Синхронное чтение Keychain в инициализации `Diary`
**Где:** `App.swift:226` (`SecureStore.load("mesh_token")` в `@Published var token`), стр. 276 (`profileID`).

**Почему дорого:** `SecItemCopyMatching` синхронно в `init` одиночного объекта — небольшое, но blocks main при старте.

**Чем измерить:** Time Profiler при инициализации `Diary`.

**Что менять:** загружать токен асинхронно/лениво при первом запросе, а не в `init`.

**Ожидаемый эффект:** **S.**

---

## 4. Память: изображения, кэш ответов, утечки Task, подписки

### F16. Изображения без кэширования: `AsyncImage` и `UIImage(data:)`
**Где:** `Gifts.swift:649` — `AsyncImage(url: url)` без кэша, плейсхолдера и приоритета; `StudentCard.swift:87-97, 301` — `UIImage(data:)` и `Image(uiImage:)` (декодирование possibly на главном потоке); `PromoBanner.swift:8` — `Image("card-schedule")` (ассет, ок).

**Почему дорого:** каждая картинка перезагружается и передекодируется при показе; на iPhone X ограниченная оперативная память.

**Чем измерить:** Xcode Memory Graph / Allocations — рост памяти при пролистывании подарков и студенческого билета.

**Что менять:** `AsyncImage` с кэшем (или `CachedAsyncImage`/самописный `ImageLoader` с `NSCache`), декодирование вне главного потока, плейсхолдер.

**Ожидаемый эффект:** **M.**

---

### F17. Нет `URLCache`/`NSCache` для сетевых ответов; дисковый кэш без лимита
**Где:** `App.swift:445-560` (`get`, `requestData`, `fetchExternal` используют `URLSession.shared` без конфигурированного `URLCache`); дисковый кэш в стр. 365-385.

**Почему дорого:** повторные запросы одних и тех же ответов качаются с сети вместо памяти/диска.

**Чем измерить:** Network instrument — повторные одинаковые запросы.

**Что менять:** `URLConfiguration` с `URLCache` (память ~10–20 МБ на iPhone X) + лимит дискового кэша (см. F14).

**Ожидаемый эффект:** **M.**

---

### F18. Task без привязки к жизненному циклу — возможные утечки/выполнение после ухода с экрана
**Где:** кнопки во вью: `HomeworkView` (стр. 1165, 1178), `ProfileView` (стр. 193-204), `SettingsView` (стр. 323-339), `LessonView`, `RankView`; `Task.detached` в `cache()` (App.swift:379).

**Почему дорого:** задачи продолжают работу после того, как вью исчезла; при повторном открытии экрана создаются параллельные задачи.

**Чем измерить:** Instruments — не завершённые `Task`, рост памяти.

**Что менять:** привязывать задачи к `view` через `.task` с `id`/`cancel` или хранить `Task` в вью и отменять в `onDisappear`.

**Ожидаемый эффект:** **S/M.**

---

### F19. Подписки на god-объект во всех вью + NotificationCenter publisher на время жизни
**Где:** `@EnvironmentObject var diary` почти во всех вью; `App.swift:923` — `.onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification))`.

**Почему дорого:** любое изменение любого поля `Diary` будит все вью; publisher остаётся на время жизни `ContentView`.

**Чем измерить:** `_printChanges()` при изменении отдельного поля (например, `mealBalance`).

**Что менять:** узкие Observation-объекты; проверять необходимость подписки на системное уведомление.

**Ожидаемый эффект:** **M.**

---

## 5. Сеть: дубли запросов при переключении вкладок и возврате, отсутствие отмены

### F20. Дубли `refreshWeek` при переключении вкладок
**Где:** `App.swift:1082` (`.task(id: diary.weekRequest)`), `DashboardView.swift:80-85` (`.task(id: diary.student?.id)` → `refreshWeek`), `WeeklyScheduleView.swift:166` (`.task(id: diary.student?.id) { refreshWeek }`), `HomeworkListView.swift:248` (`.refreshable { await diary.refreshWeek() }`), `WeeklyScheduleView:165`, `HomeworkListView:248`.

**Почему дорого:** при переключении между вкладками «Уроки»/«Задания»/«Главная» и возврате в приложение `refreshWeek()` запускается повторно — запросы расписания и домашних работ дублируются (App.swift:639-708: marks, subjects, attendance, calendar events, homeworks).

**Чем измерить:** Network instrument при переключении вкладок.

**Что менять:** дедупликация запросов по ключу (одно inflight на `WeekRequest`); не запускать `refreshWeek`, если неделя уже загружена и не устарела; отменять старую задачу при начале новой.

**Ожидаемый эффект:** **L** (сеть, трафик, батарея).

---

### F21. Отсутствие отмены задач при уходе с экрана
**Где:** `.task` и `.refreshable` на экранах без отмены при `onDisappear` (например, `SubjectDetail.task(id:)` стр. 1301 — отмена частично处理на через `CancellationError`, но общая схема без централизованной отмены).

**Почему дорого:** старые запросы продолжают выполнение и могут записывать состояние в неактуальную вью (гонка состояний).

**Чем измерить:** Instruments — задачи, живые после закрытия экрана.

**Что менять:** отменять `Task` при `onDisappear` / `.task(id:)` смене идентификатора экрана.

**Ожидаемый эффект:** **M.**

---

### F22. `UpdateChecker.check()` при запуске и по кнопке без кэша/отмены
**Где:** `App.swift:1084`, `Update.swift:59-95`, `ProfileView.swift:199-205`.

**Почему дорого:** запрос к GitHub API (`/repos/.../releases?per_page=10`) при каждом запуске и нажатии «Проверить обновления».

**Чем измерить:** Network instrument при запуске.

**Что менять:** проверять обновления раз в N часов (кэш в UserDefaults с таймстампом), только по требованию.

**Ожидаемый эффект:** **S.**

---

## 6. Энергия: фоновые задачи, таймеры, частые обновления

### F23. `pollNotificationsAndChanges()` — до 3–4 запроса на каждое активирование
**Где:** `Notifications.swift:210-277`.

**Почему дорого:** сеть (`notifications/search`, `fetchClassmates`, `subject_marks/short`) + локальные уведомления при каждом `.active` и в фоновом таске. Нет интервала минимальной паузы между опросами.

**Чем измерить:** Energy Log, Network instrument.

**Что менять:** минимальный интервал между опросами (например, не чаще раза в 15–30 мин), кэш снимка оценок, опрос только если прошло достаточно времени.

**Ожидаемый эффект:** **M/L** (батарея).

---

### F24. Фоновое обновление каждые 15 минут при включённых уведомлениях
**Где:** `Notifications.swift:189-197` (`scheduleBackgroundRefresh`).

**Почему дорого:** регулярное пробуждение приложения в фоне.

**Чем измерить:** Energy Log, фоновая сетевая активность.

**Что менять:** увеличить интервал или отключать фоновое обновление, если пользователь не открывал приложение давно.

**Ожидаемый эффект:** **M.**

---

### F25. `significantTimeChangeNotification` → `followPhoneDay()`
**Где:** `App.swift:923`.

**Почему дорого:** срабатывает при смене часового пояса/зимнего времени — нечасто, но лишняя обработка.

**Чем измерить:** не требует измерения (редкое событие).

**Что менять:** оставить, это не горячая точка.

**Ожидаемый эффект:** **S** (не влияет).

---

## Итоговая таблица находок

| ID | Файл:строка | Проблема | Измерить | Изменить | Эффект | Размер |
|---|---|---|---|---|---|---|
| F1 | App.swift:224-873 | God ObservableObject `Diary`, все `@EnvironmentObject` перерисовываются при любом `@Published` | `_printChanges()`, Time Profiler | Разбить на доменные `@Observable`/узкие `ObservableObject` | Высокая | L |
| F2 | DashboardView.swift:28-35 | `overallAverageText` редуцирует все предметы в computed | Time Profiler | Мемоизировать | Средняя | S/M |
| F3 | DashboardView.swift:43-52 | Фильтрация всего `lessons`/`homeworks` в computed `body` | Time Profiler | Предварительная группировка/кэш | Средняя | M |
| F4 | App.swift:283-302 | Вычисляемые `studyPeriods`/`scopedSubjects` и т.п. без кэша | `_printChanges()` | Кэш с инвалидацией | Средняя | M |
| F5 | App.swift:200-208 | `readableDate()`: 2 `DateFormatter` на строку списка | Count DateFormatter init | Один кэшированный форматтер / `Date.FormattedStyle` | Средняя | M |
| F6 | WeekViews.swift:10-16 | `dayCaption()` создаёт форматтер на вызов | Time Profiler | Кэшированный форматтер | Низкая/средняя | S/M |
| F7 | DiaryLists.swift:41-43 | `Date.FormatStyle` inline в `body` пикера | Time Profiler | Вынести в константу | Низкая | S |
| F8 | DiaryLists.swift:87-88 | `RankView` `.id(UUID())` пересоздаёт список, `place()` 2-3x на строку | Debug View Hierarchy | Стабильные id, предварительный расчёт `place` | Средняя | M |
| F9 | WeekViews.swift:135-157, 252-261 | Группировка/фильтрация в `body` списков | Time Profiler | Предварительная группировка в модели | Средняя | M |
| F10 | LessonView:1124, HomeworkView:1155, Gradebook:478 | `id: \.offset` нестабилен | Debug View Hierarchy | `id: \.id` | Низкая | S |
| F11 | App.swift:1082-1084 | Сеть (профиль, неделя, GitHub-обновления) при холодном запуске | Time Profiler при запуске, Network | Убрать сеть из `.task` корня, загружать по мере необходимости | Высокая (первый кадр) | L |
| F12 | App.swift:915-921 | Сеть `pollNotificationsAndChanges` при каждом `.active` | Network instrument | Интервал между опросами, кэш | Высокая | M/L |
| F13 | App.swift:886-892, Notifications.swift:189-197 | Фоновая загрузка профиля + опрос каждые 15 мин | Energy Log | Реже фоновое обновление | Средняя | M |
| F14 | App.swift:365-385 | Дисковый кэш без лимита размера | Размер папки `diary-cache` | LRU-лимит кэша (50-100 МБ) | Средняя | M |
| F15 | App.swift:226, 276 | Синхронный Keychain в `init Diary` | Time Profiler при старте | Ленивая/асинхронная загрузка токена | Низкая | S |
| F16 | Gifts.swift:649, StudentCard.swift:87-97, 301 | Изображения без кэша: `AsyncImage`, `UIImage(data:)` | Memory Graph/Allocations | Кэш изображений, декодирование не на главном потоке | Средняя | M |
| F17 | App.swift:445-560 | Нет `URLCache` для ответов; дубли сетевых запросов | Network instrument | `URLCache` + лимит диска | Средняя | M |
| F18 | Кнопки во вью (`HomeworkView:1165`, `ProfileView:193-204`) | `Task` не отменяется при уходе с экрана | Instruments (живые Task) | Отмена при `onDisappear` / `.task(id:)` | Низкая/средняя | S/M |
| F19 | Все вью с `@EnvironmentObject diary`, App.swift:923 | Подписки на весь объект + NotificationCenter publisher | `_printChanges()` | Узкие Observation-объекты | Средняя | M |
| F20 | App.swift:1082, DashboardView:80-85, WeeklyScheduleView:166, HomeworkListView:248 | Дубли `refreshWeek` при переключении вкладок | Network instrument | Дедупликация inflight по ключу `WeekRequest` | Высокая | L |
| F21 | `.task`/`.refreshable` без отмены | Состояние пишется в неактуальную вью | Instruments | Отмена задач при уходе с экрана | Средняя | M |
| F22 | App.swift:1084, Update.swift:59-95, ProfileView:199-205 | GitHub API при каждом запуске и нажатии | Network instrument | Кэш с таймстампом, по требованию | Низкая | S |
| F23 | Notifications.swift:210-277 | Опрос уведомлений без интервала между запросами | Energy Log, Network | Минимум 15-30 мин между опросами | Средняя/высокая | M/L |
| F24 | Notifications.swift:189-197 | Фоновый таск каждые 15 мин | Energy Log | Реже фоновое обновление | Средняя | M |

---

## Первые пять правок с заметным эффектом на iPhone X

1. **Разбить `Diary` на доменные наблюдения** (`App.swift:224-873`). Одна `@Published` перерисовка всех экранов — главная причина тормозов на A11. Разделить на `@Observable`-объекты по доменам (расписание, оценки, питание, профиль, уведомления) и закешировать вычисляемые свойства. Эффект: **L**.

2. **Убрать сеть с холодного запуска** (`App.swift:1082-1084`). `refreshWeek`, `loadProfile`, `UpdateChecker.check()` в `.task` корня задерживают первый кадр. Загружать по мере появления экранов или из кэша. Эффект: **L** (время до первого кадра).

3. **Заменить `readableDate()` на кэшированный форматтер** (`App.swift:200-208`). Два `DateFormatter` на каждую строку списка убивают скролл на iPhone X. Один форматтер или готовые строки в модели. Эффект: **M**.

4. **Дедуплицировать `refreshWeek` и отменять задачи** (`App.swift:1082`, `WeeklyScheduleView:166`, `HomeworkListView:248`). Переключение вкладок запускает одни и те же запросы расписания/ДЗ повторно. Одно inflight на ключ недели + отмена при уходе с экрана. Эффект: **L** (сеть, трафик).

5. **Ограничить размер дискового кэша и добавить кэш изображений** (`App.swift:365-385`, `Gifts.swift:649`, `StudentCard.swift:87-97`). Кэш растёт бесконечно, картинки перезагружаются — на слабом устройстве это давление на память и флеш. LRU-лимит кэша + `NSCache` для картинок. Эффект: **M**.

---

**Ограничения аудита:** код не менялся, проект не собирался, замеры не сняты. Все оценки эффекта — экспертные, на основе чтения кода и знаний поведения SwiftUI на iPhone X (A11, iOS 16). Перед внесением изменений снять базовые замеры Instruments (Time Profiler, Network, Energy Log, Core Animation) на реальном устройстве iPhone X с iOS 16.7.12.
