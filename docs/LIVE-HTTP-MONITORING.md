# Live-мониторинг HTTP-ошибок и скриншоты

Инструкция для iPhone с rootless-jailbreak (проверено на iPhone 8 / iOS 16.7.16). В обычной Xcode-сборке разделы «Скриншот» и «HTTP-ошибки» работают так же; отличия только в способе установки.

## 1. Установка (как сделано в этой сессии)

1. Подключиться по SSH: `ssh mobile@192.168.1.68` (пароль `q`; `sudo` — тот же пароль).
2. Собрать бинарник на устройстве (Swift 5.9.2 + `/var/jb/usr/share/SDKs/iPhoneOS.sdk`); для device-only shim'ов (`PhotosPicker`, `ToolbarItemPlacement.topBar*`) использовать отдельный файл, в репозиторий он не входит.
3. Перед заменой сделать бэкап бандла:
   ```sh
   cd /private/var/containers/Bundle/Application/65C07418-52C8-44CF-B2A0-8098D592848B
   tar -cf /var/mobile/Media/Downloads/mesh-backup.tar MeshExpressive.app
   ```
4. Скопировать новый бинарник, `Info.plist` и шрифты в `MeshExpressive.app`, переподписать тем же entitlements:
   ```sh
   ldid -e <app>/MeshExpressive > entitlements.plist
   ldid -Sentitlements.plist MeshExpressiveApp
   sudo cp MeshExpressiveApp <app>/MeshExpressive
   sudo chown -R _installd:_installd <app>
   ```
5. **Обязательно** перерегистрировать приложение, иначе `uiopen` молча не запускает новую версию:
   ```sh
   uicache -p <app>
   uiopen --bundleid ru.mesh.expressive.ios
   ```
6.xsl Кэш UserDefaults: после правки plist в контейнере выполнить `killall cfprefsd` до запуска.

Контейнер данных: `/var/mobile/Containers/Data/Application/51030F25-2660-4AA4-BAAE-D62B95A0A89C/` (у вас UUID другой — ищите через `.com.apple.mobile_container_manager.metadata.plist`).

## 2. Как отслеживать ошибки в реальном времени

- В приложении при любом ответе ≥400 (и сетевом сбое) в журнал пишутся: код, метод, путь, пользовательское сообщение, тело ответа, время.
- Сверху экрана на 30 секунд появляется баннер «HTTP xxx · сообщение»; тап по нему открывает журнал.
- В профиле: **«HTTP-ошибки и скриншоты»** — список событий, детали, скриншот, экспорт JSON и очистка.
- Журнал на диске: `<container>/Documents/http-error-log.json`. Скриншоты: `<container>/Documents/screenshots/*.png`.

Для диагностики перед запуском можно выставить флаги в `Library/Preferences/ru.mesh.expressive.ios.plist`:
- `mesh_capture_launch` = true — сделать скриншот стартового экрана;
- `mesh_http_probe_once` = true — выполнить разовые реальные запросы к трём сервисам и записать их ответы в тот же журнал.

Флаги сбрасываются приложением после использования.

## 3. Как фиксировать и сохранять скриншоты

- **Вручную:** кнопка камеры слева над нижней панелью; confirms toast «Скриншот сохранён: …». Для этой же цели меню «⋯» в экране журнала.
- **Автоматически:** при HTTP-ошибке скриншот делается через ~0,45 с (чтобы успел появиться баннер) и привязывается к событию; не чаще одного на код статуса в 45 секунд.
- В деталях события есть кнопка «Сохранить в Фото» (нужно разрешение `NSPhotoLibraryAddUsageDescription`). Для экспорта доступен `share sheet` с JSON.
- Выгрузка на компьютер по SFTP:
  ```python
  iphone.get('<container>/Documents/http-error-log.json', 'http-error-log.json')
  iphone.get('<container>/Documents/screenshots/<file>.png', 'screenshots/<file>.png')
  ```

## 4. Формат результата

1. `http-error-log.json` — массив событий:
   ```json
   {
     "status": 403,
     "method": "GET",
     "path": "/api/family/mobile/v1/profile",
     "message": "Доступ запрещён (HTTP 403)…",
     "detail": "{\"message\":\"You're not allowed…\"}",
     "screenshot": "20261218-175956-http-403.png",
     "timestamp": 819298796.1,
     "id": "…"
   }
   ```
   `status: 0` означает сетевой сбой; сообщение берётся из `NetworkErrorMessage`.
2. PNG-скриншоты с时效NAME формата `yyyyMMdd-HHmmss-http-<code>.png` (или `launch.png`, `manual.png`).
3. Краткий markdown-отчёт: что делали, какие статусы поймали, что увидел пользователь, скриншоты, выводы.

## 5. Важное наблюдение

На главном экране ошибки 403/404 часто **не показываются как ошибки**: разделы просто剩 становятся пустыми («Здесь ничего нет», «Активных заданий нет»). Баннер и журнал в этой сборке делают проблему видимой; долгосрочно стоит заменить пустые состояния на «Не удалось загрузить» с кнопкой повтора.
