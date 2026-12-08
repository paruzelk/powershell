# OutlookPOP3Archive 2.6.5 — SAFE-STABLE

Дата: 08.12.2026. SAFE-STABLE — зафиксированная версия Safe для согласованных локальных и RDS POP3-развёртываний. Сохраняются явные ConfirmDev/ConfirmTest параметры, legacy guard и ProductionReady=False. Это не универсальный production permit и не утверждение о проверке всех возможных сред.

## Основание выпуска

Код PowerShell фиксируется без изменений относительно RC2, commit `734c8b8e686bb6590f84c01bf3178b5e78a8a0a1`. [RC2 CI 48030342573](https://github.com/paruzelk/powershell/actions/runs/48030342573): full-ci success, 5121 Pester tests / 168 containers, 0 failed/skipped; ARCH5 43/43; ZIP inventory/hash PASS. Публикация RC2 отдельно завершилась HTTP 403 при Contents: write; артефакт [16154881715](https://github.com/paruzelk/powershell/actions/runs/48030342573/artifacts/16154881715), inner SHA256 `88892d47c1dc4ff2c66dfa055b0b5ac6d745121668633b17331a9fcdf88e1b0b`. Причина отказа публикации не установлена.

[RC1 CI 47835196711](https://github.com/paruzelk/powershell/actions/runs/47835196711): both jobs success, 5113/168. E8 [CI 47804595737](https://github.com/paruzelk/powershell/actions/runs/47804595737): 5109/168. История испытаний сохранена в PROJECT-CONTEXT.md и ARCH8e-ROADMAP.md.

## Эксплуатационная приёмка (границы доказательств)

- Локальный e8: по предыдущему анализу и результатам оператора 23781 Verified, 54 завершённых транзакции, 443 временных Deferred обработаны, естественная смена Outlook после закрытия и восстановление без повторного Move; один historical AV Deferred. EntryID parity для наблюдавшихся папок, не доказательство полного date/rank parity.
- RDS e8: 139 завершённых транзакций, 53331 Verified, 1008 новых Verified после обновления; повторная обработка сложных вложений. 12 отказов финальной очистки TEMP, после recovery не осталось Pending. Не установлено, какой процесс создавал остаточные файлы.
- RDS RC2: повторная сверка двух предоставленных архивов транзакций показала 141/141 Completed, 53873 Executed, 53337 Verified, 53337 index rows, старые 53331 строки индекса совпадают с прежними; 0 duplicate source IDs, 0 duplicate archive IDs в пределах PST, 0 расхождений числа строк по транзакциям, 0 Pending. Новая партия 6/6 verified/reconciled/indexed, 0 Deferred и повторных Move в Resume, PendingCleared=True, NaturalOutlookRestart=False; следующая пустая партия NoEligibleMessages. В новых worker логах нет AttachmentCleanupFailed и AttachmentWorkspaceRetained. ZIP integrity pass. Установленная версия RC2 принята по предыдущему серверному отчёту; журналы не являются независимой проверкой содержимого PST или машинной аттестацией установленного кода.
- Исторические Held по предыдущей сверке: 536, из них 36 Reverified, 476 ArchivePresentOriginalWitnessSuspect, 24 оставшихся StillHeld; это не 536 доказанных потерь и не 536 Verified. Повторное наблюдение не переписывает первоначальные доказательства и индекс.
- Серверная гонка удаления непустого TEMP в RC2 не воспроизвелась. Восемь новых синтетических тестов PASS. Отсутствие ошибки в малой партии не является исчерпывающим live proof.

## Разрешённая эксплуатация и ограничения

Использовать действующие явно согласованные сценарии, резервное копирование, точный исходный локальный POP3 PST, обычный интерактивный пользовательский Windows PowerShell 5.1 STA, классический Outlook 2016–2019. Для RDS только согласованные хосты/группа и тот же сеанс Outlook. Defaults 12 months / YearQuarter / 500 / unlimited long Auto; exclusions и Safe durability сохранены. Не увеличивать область развёртывания без отдельной проверки. ProductionReady=False и прежние DEV consent являются ограничениями интерфейса, а не ошибкой. Сборка Stable означает завершение текущей линии разработки и принятую область применения, не отключение предохранителей.

Остаточные риски: полный Windows logoff и прямое завершение Move worker во время операции не проверены отдельными live испытаниями; upgrade с Pending, real periodic standard-user registration, date/rank parity и multi-POP3 concurrency не сертифицированы. Не включать периодическую задачу без локальной проверки; не обновлять при активном worker/Pending, сначала завершить recovery текущей версией. Не объявлять сомнительные Held проверенными, не повторять неопределённый Move. TEMP остатки защищены ACL и могут содержать чувствительные данные; диагностика и ручное обслуживание, без автоматической рекурсивной очистки. Физическое сжатие PST — штатный Outlook отдельно, без обещания размера. Полное выполнение всех примеров документации в AD/Outlook не подтверждено; CI проверяет интерфейс и no-write примеры, не заменяет live тесты.

## Обновление с RC2

Код не изменяется, повторная установка RC2-пилота только ради имени сборки необязательна. Если нужна единая версия, штатный Update с теми же OU, хостами, группой/GPO и настройками, при остановленных worker и без Pending; резервная копия PST и истории; затем gpupdate и согласованный запуск. Не менять источник/маршруты или чистить журналы. См. [руководство администратора](ADMIN-GUIDE.md), [руководство пользователя](USER-GUIDE.md), [диагностику](TROUBLESHOOTING.md), [CLI](CLI-REFERENCE.md), [RC2](SAFE-STABLE-RC2.md).

## Выпуск

Новый CI: 5121/168 ожидаются, плюс проверка Get-Command/Get-Help, локальных WhatIf и ссылок актуальных руководств, без AD/Outlook. Старые тесты и интеграционные gates без изменений. ZIP только после full-ci PASS, повторная SHA256 проверка в отдельном publish-release job; стабильный тег с commit suffix, --latest=false (репозиторий содержит и другие проекты). При HTTP 403 использовать только проверенный CI artifact, повторить failed job после разрешения причины; не обходить права, не заявлять публикацию успешной без доказательства. Новый commit/CI/ZIP hash проверять на GitHub, не подменять ожидаемыми.

Следующий этап: [FAST0 и отдельная линия Fast](FAST-ROADMAP.md). Текущая Safe база сохраняется; никаких изменений PST или GPO этим выпуском.
