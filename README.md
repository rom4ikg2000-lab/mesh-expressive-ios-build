# Дневник Expressive для iOS

Экспериментальный iOS-клиент МЭШ для iPhone с iOS 16 и новее. Проект переносит функциональность Android-приложения [mesh_expressive](https://github.com/ametistik1337/mesh_expressive); автор исходного проекта — ametistik1337. Перенос пока не завершён, совместимость отдельных функций с реальным API может отличаться.

Тестовые сборки размещаются в разделе Releases. IPA собирается без подписи; для установки на телефон его необходимо подписать доступным пользователю способом. Учётные данные нельзя отправлять разработчикам: авторизация выполняется на странице mos.ru.

Проект собирается с Xcode и XcodeGen: `swift make-icon.swift`, `xcodegen generate`, затем `xcodebuild -project MeshExpressive.xcodeproj -scheme MeshExpressive -sdk iphoneos CODE_SIGNING_ALLOWED=NO build`. В GitHub Actions дополнительно запускаются тесты на симуляторе iPhone.

Исходный Android-проект распространяется под лицензией MIT; его уведомление приведено в `LICENSE-ANDROID`.

