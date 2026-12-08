# OutlookPOP3Archive — 2.6.5-SAFE-STABLE

## Быстрый старт

Архивация старой POP3-почты в локальные PST по годам/кварталам/месяцам. Windows PowerShell 5.1 STA, классический Outlook 2016–2019, обычный пользовательский сеанс. SAFE-STABLE — зафиксированная версия Safe для согласованных локальных и RDS POP3-развёртываний. Сохраняются явные ConfirmDev/ConfirmTest параметры, legacy guard и ProductionReady=False. Это не универсальный production permit и не утверждение о проверке всех возможных сред. Перед запуском: резервная копия, точный POP3 PST, проверенный ZIP.

- [Руководство пользователя](docs/USER-GUIDE.md) — ручной и Auto, выбор срока, Compact.
- [Руководство администратора](docs/ADMIN-GUIDE.md) — RDS/AD/GPO, Update, Task Scheduler.
- [Диагностика](docs/TROUBLESHOOTING.md) — COM, Pending, Deferred, Held.
- [CLI](docs/CLI-REFERENCE.md) — параметры и ограничения.
- [Область приёмки SAFE-STABLE](docs/SAFE-STABLE.md).
- [Роадмап Fast](docs/FAST-ROADMAP.md).
- [Аудит RC1](docs/SAFE-STABLE-RC1-AUDIT.md).
- [RC2: финальная очистка временных вложений](docs/SAFE-STABLE-RC2.md).

~~~powershell
$opts = @{
    SourcePst = 'C:\Users\User\Documents\Outlook Files\user@example.com.pst'
    ProfileName = 'Outlook'
    ConfirmTestArchive = $true
    ConfirmLiveOutlookVerification = $true
    ConfirmDevLongArchive = $true
    IncludeRootMail = $true
    OlderThanMonths = 12
    ArchiveGrouping = 'YearQuarter'
    BatchSize = 500
    MaxBatches = 1
}
.\Core\Diagnostics\Test-OPAOutlookContext.ps1
.\Invoke-OPALiveArchiveBatches.ps1 @opts -WhatIf
.\Invoke-OPALiveArchiveBatches.ps1 @opts
~~~

Дальше — исторические DEV записи, не актуальные инструкции запуска.

## Historical development / История разработки

## Актуальный запуск и документация

ARCH8b1 DEV merges ARCH8b1 + ARCH8b2 at operator request. ARCH8b CI [45996007728](https://github.com/paruzelk/powershell/actions/runs/45996007728) PASS 4969 tests / 168 containers, 0 failed/skipped, UTF-8 BOM PASS. New Install-OPADomain.ps1 supports Install/Update/Repair/Audit/Disable/Uninstall/WhatIf; AD discovery and security group, explicit OU and RDS computer scope, WinRM Kerberos deployment, protected program/launcher ACLs by SID, manifest and hash checks, managed run lease, supported machine GPO Run at user logon (not a generated GPP task), group-token authorization before Outlook, GPO registry settings and Apply permission readback. Existing ARCH8b manual GPP scheduled-task path remains an alternative, not simultaneous. 10 additional planning, payload, lease and static boundary tests; 4979/168 expected, 31 RDS focused. Real domain, GPO, WinRM/ACL, RDS 90GB and logon/maintenance acceptance still pending. No deployment executed by CI; ProductionReady=False.

## ARCH8b1 — объединённый установщик и обслуживание

Требование: единый переносимый Install-OPADomain.ps1, режимы Install/Update/Repair/Audit/Disable/Uninstall, WhatIf. AD domain autodiscovery (или -Domain), explicit OU + computer scope, create/reuse security group POP3Archive, SID-based ACL, authenticated WinRM deployment. Для автоматической настройки применяется штатная компьютерная GPO Run these programs at user logon через Set-GPRegistryValue; отдельный минимальный launcher с проверкой группы до загрузки архиватора. GPO Apply только выбранным RDS computer accounts. Не создавать GPP XML вручную, не изменять loopback, не включать WinRM или RDS role автоматически. Ранее подготовленный GPP вариант сохраняется как альтернативный ручной способ, не одновременно. Программа не удаляет PST, журналы или членство в AD. Disable выключает собственные GPO values и локальный launcher, Uninstall удаляет только активный маркированный runtime, оставляет отключённый launcher и резервные версии для ручного обслуживания, группу и выделенную GPO. Не прерывать активную архивацию; lease охватывает управляемые запуски, ручные запуски вне этой обёртки перед обслуживанием должны быть завершены. Доменная приёмка ARCH8c обязательна. Инструкция: docs/ARCH8b1-DOMAIN-INSTALL.md.

ARCH8b DEV: ARCH8a3a CI [45961810890](https://github.com/paruzelk/powershell/actions/runs/45961810890) PASS 4958/168. Operator real recovery of batch 27 verified/reconciled/indexed 498, deferred 2 including 1 held receipt, no repeated Move, pending cleared. Subsequent Auto returned AllSourcesExhausted, 7262 verified and 6 deferred, 16 cycles (including exhaustion probe), exit 0, Outlook PID 13820 unchanged. Aggregate ARCH8 21228 verified, 40 deferred; last six not classified by subtype. No repeat of accepted live trials. ARCH8b adds explicit group SID scoped RDS pilot with quiet 500/unlimited defaults, attach-only readiness wait, all uniquely discovered POP3 delivery PSTs, repeated token/session gates, existing mutex/leases and deferred policy. 11 new tests in existing containers (runtime 21, long Auto 24; total 4969/168 expected). No live domain/GPO registration or 90GB certification; ProductionReady=False.

## ARCH8b — централизованное развёртывание (27.11.2026)

Одна GPO для RDS и одна доменная группа безопасности POP3Archive. Администратор развёртывает подписанную/доверенную сборку в локальный защищённый от записи пользователями каталог на каждом RDS; задаёт SID группы в параметрах пользовательского задания GPP. При входе члена группы запускается скрытая пользовательская обёртка без пароля и повышения прав; членство повторно проверяется по текущему токену, не по имени группы. Outlook обнаруживается в текущем сеансе; ожидание его готовности ограничено, без запуска или перезапуска Outlook. Автоматически обрабатываются однозначно обнаруженные локальные POP3 delivery PST текущего активного профиля, 500 писем/партия, без общего лимита, 12 месяцев, YearQuarter, Safe, политика исключений ARCH8a3a. Не член группы — без COM/Move. Изменение членства действует после обновления токена (выход/вход). Существующий per-user mutex и directory lease сохраняются; межсерверная параллельность требует раздельных локальных PST и отдельной проверки RDS. Никаких изменений AD/GPO самим скриптом. Инструкция: docs/ARCH8b-RDS-GPO.md. До ARCH8c и RC только ограниченный пилот на тестовых PST, не массовое включение.


ARCH8a3a DEV: ARCH8a3 CI [45961408172](https://github.com/paruzelk/powershell/actions/runs/45961408172) failed before executable tests: PowerShell ParseException in ARCH6Deferred.ps1 line 9; source review also identified duplicated fragments in ARCH7cRecovery.ps1 caused by replacement-string expansion at regex end anchors. Restore exact intended functions and literal regex anchors; no duplicate definitions remain. Keep all 4958 expected tests / 168 containers, all gates and exception policy unchanged. No live test authorization before CI PASS.

ARCH8a3 DEV: ARCH8a2 CI [45956180298](https://github.com/paruzelk/powershell/actions/runs/45956180298) PASS 4953/168; real batch 27 `20261126-204323-bc708a42` has 499 returned, one unsupported attachment deferred, one returned item SubjectMismatch (source ID ending 046D2500). Operator explicitly requires per-item exception isolation even when cause unknown, prioritizes reduction of main PST logical load over a perfect byte-for-byte clone. Long test mode now seals a separate ARCH8a3-held-<transaction>.json ledger for item-local verification failures with original receipt and route, never indexes held rows or counts them as Verified, commits only verified receipt subset in original order, excludes held original IDs from future selection with durable completed proof. Pre-claim unknown individual lookup/property/identity failures deferred with safe type/HResult; no blanket catch for destination, workspace safety, journal or ambiguous Move. A newly detected failure outside a previously sealed disposition blocks its recovery rather than silently rewriting committed proof. Existing source-wide/route/journal integrity gates remain. Five new tests in ARCH4Batch container; expected 4958/168, 100 ARCH4 focused, 21 ARCH8a focused. Pending recovery only first; expected Verified=Reconciled=Indexed=498, Deferred=2 (one pre-Move and one VerificationHeld), MoveInvocations=0. Production closed.

## ARCH8a3 — приоритет непрерывной архивации и изоляция отдельных писем (27.11.2026)

Обязательное требование заказчика: отдельные проблемные письма (одно, два, три и более) не должны останавливать весь цикл Auto лишь потому, что конкретная причина сбоя неизвестна. Цель — уменьшить логический объём основной POP3 PST по возрасту писем, а не получить побайтовый клон. Физическое уменьшение файла выполняется средствами Outlook.

- Изолированная ошибка чтения/проверки конкретного письма до Move: оставить его в источнике, записать ID, папку, причину или тип исключения/HResult в долговечный журнал, исключить из автоматического повторного отбора. Продолжить.
- Уже получен однозначный Move receipt, но проверка отдельного письма не прошла: сохранить исходные свидетельства, путь PST и EntryID, отдельный статус VerificationHeld. Не объявлять Verified, не индексировать как успешное перемещение; не повторять Move и не удалять письмо. Подтверждённые письма завершить, продолжить следующие партии.
- Неподдерживаемое вложение и антивирусные ошибки обрабатывать как ранее; не отключать антивирус. Никаких ручных подтверждений для отдельных исключений.
- Системные ошибки (невозможность установить источник/назначение, повреждение журналов, неопределённый Move без receipt, отказ долговечной записи, массовые сбои чтения) не маскировать под отдельный пропуск. Не выполнять слепой повтор Move. Существующий порог серии ошибок чтения/экспорта 10 и не менее половины партии сохраняется для системной диагностики.
- Verified, Reconciled, Indexed отражают только подтверждённые письма. Deferred включает пред-Move пропуски и отдельные VerificationHeld; NotMoved отражает только не перемещённые. Журнал исключений сохраняется и проверяется при последующих запусках.

Реализация ARCH8a3 DEV: политика включена в explicit long test scope; неизвестные локальные ошибки ограничены фазой получения и проверки свойств исходного письма до выбора назначения. Ошибки инфраструктуры, формирования свидетельства вне доказанной локальной стадии и новые ошибки после запечатывания частичной фиксации пока сохраняют защитную остановку. Не считать это полной приёмкой ТЗ до реальных испытаний, ARCH8b и RC.


ARCH8a2 DEV: ARCH8a1 CI [45848092621](https://github.com/paruzelk/powershell/actions/runs/45848092621) PASS 4951/168; real recovery of `20261126-174835-acf7a0bb` verified/reconciled/indexed 500, MoveInvocations=0, pending cleared. Subsequent autonomous run completed 26 batches (12968 verified, 32 deferred), same Outlook PID 13820. Batch 27 `20261126-204323-bc708a42` Planned=500, Returned=499, NotMoved=1 (unsupported attachment type 5); Archive exit 0; all three Resume workers exit 1 at ARCH4 independent full verification gate before journal/index commit. Supplied diagnostics do not identify the particular failed item or invariant; do not attribute to skipped attachment or relax verification. Add compact failure gate diagnostics (counts, missing/warning IDs) and recorded-ID fingerprint mismatch issue codes; no message bodies or attachment bytes. No change to success criteria, selection, Move, or writer consent. Two synthetic regression tests, 4953/168 expected. Existing pending must be recovered only, no repeat Move. Production closed.

ARCH8a1 DEV: ARCH8a CI [45839594016](https://github.com/paruzelk/powershell/actions/runs/45839594016) PASS 4947/168, ZIP SHA256 `cfa14c45563934078cf0c76b73f81913ebb1c18c54ed74fdaab9b2e869ebd3ee`. Real transaction `20261126-174835-acf7a0bb`, Planned=Returned=500, NotMoved=0, Archive worker PID 3324 exit 0, Outlook PID 13820 unchanged. All three Resume workers exit 1 at `Get-OPAARCH7cInterruptedReview` line 16 via `Get-OPAARCH6DeferredProof` line 21 / Save-OPAARCH6DeferredEvidence / Complete-OPAARCH7cInterruptedBatch. Completed proof readback omitted long scope. Fix readback to select bounded validation using persisted checkpoint Limit (maximum 500), only after Completed and recovery marker checks; retain original prefix, receipt, reconciliation and skip invariants, unchanged explicit live writer consent. Four added synthetic tests (500/500 zero deferred, 499/500 with durable deferred ledger re-read, limit >500, corrupt marker/incomplete reconciliation), 4951/168 expected. Root mail route accepted by operator; 500 messages confirmed. Do not delete pending, PST, or evidence; resume existing transaction only, no new Move. Production closed.

ARCH7g2 CI [45832907881](https://github.com/paruzelk/powershell/actions/runs/45832907881) PASS 4932/167, 13/13 focused, ZIP inventory and all entry hashes PASS, commit `51a37609`, ZIP SHA256 `ee22c3f5867d3698d4b3edde983f7432dc5030a5b9997f59769eb60a1bbfa576`. Operator REAL PASS on workstation 26.11.2026: TaskPlan disabled/unregistered, WhatIf 0, wrong SID 30, Quiet run transaction `20261126-172058-1179eba8`, verified 10, deferred/unprocessed 0, exit 10, same Outlook PID 8468 / session 1 / start 17:20:45, summary Start/Batch/Source/Completed 1038 bytes. No-Outlook code 40, real task registration, GPO and concurrent RDS remain untested.

Operator reports test reset: all test archive PSTs removed after returning all mail to the sole main test delivery PST `info@stios.ru.pst`; transaction journals removed manually. This is a new test baseline, not independently verified restoration or a production recovery procedure. Do not delete evidence/index/archives during ARCH8a; stale residual index or inconsistent archives require review, never automatic reset. Earlier real evidence remains historical; no repeated acceptance of completed stages.

ARCH8a DEV: separately consented long Auto, exact local pinned single POP3 PST, batch 1..500 (default 500), 0 = no aggregate batch cap, optional 1..100 cap for pilot, original Safe/age-only/YearQuarter/attach-only and fresh-worker recovery, no blind retry, original 10/100 mode and RDS wrapper unchanged. CI expected 4947/168; production closed.

[ARCH8a — синтаксис, этапы реального теста и ограничения](docs/2.6.5-arch8a.md). Существующий `-ConfirmDevAutoArchive` без `-ConfirmDevLongArchive` оставляет предел 10/100.

ARCH7g2: ARCH7g1 CI [45829671352](https://github.com/paruzelk/powershell/actions/runs/45829671352) PASS Pester 4932/167 (0 failed/skipped), package gate correctly blocked omitted historical synthetic `Invoke-ARCH3s.ps1`. Verified all 43 tracked root PS1 against the allowlist; this was the only remaining omission. Restore it; keep complete ZIP inventory and SHA-256 gate. No logic change; production closed. Full CI/ZIP pending.

ARCH7g1: ARCH7g CI [45827311417](https://github.com/paruzelk/powershell/actions/runs/45827311417) PASS 4932/167, but published ZIP `14fe9542` omitted `New-OPARdsTaskPlan.ps1`, `Invoke-OPARdsAutoDev.ps1`, `Invoke-OPAAutoDev.ps1` due to stale workflow allowlist (operator CommandNotFoundException). Do not use that ZIP. Add all three to allowlist, require every tracked root PowerShell entrypoint staged, verify full staged ZIP inventory and SHA-256 of every entry, preserve existing explicit critical entrypoint checks. No changes to Auto/Move/recovery behavior. 4932/167 expected; real RDS acceptance pending.

ARCH7f1 CI [45814245735](https://github.com/paruzelk/powershell/actions/runs/45814245735) PASS 4919/166, 10/10 focused, 0 failed/skipped; commit `3400d5da`, ZIP 2099247 bytes, SHA256 `55363961ff227664daf5fdd4793cd1daa4aaf1d7b7d2d5a8e07350c295ebe1a3` (CI log and release digest match). No repeat of prior live tests.

ARCH7g DEV: disabled per-user task definition only; SID-pinned interactive limited user, same-session Outlook owner proof, attach-only existing Auto, no forced termination or external retry, optional daily trigger, 40=Outlook absent. CI 4932/167 expected; no task registration or production permit.

[ARCH7g: синтаксис и RDS/GPO](docs/2.6.5-arch7g.md). `New-OPARdsTaskPlan.ps1 -ConfirmDevAutoArchive` возвращает отключённое XML-определение, не регистрирует задачу.

ARCH7f1: [ARCH7f CI 45813493449](https://github.com/paruzelk/powershell/actions/runs/45813493449) — 9/10 focused; one assertion expected `requires` but guard correctly emitted `require`. Correct only expected exception text; writer safety unchanged. Full CI 4919/166 PASS; no real Outlook retest.

ARCH7f: [Quiet, журналы, паузы и коды выхода](docs/2.6.5-arch7f.md). ARCH7e CI [45638316156](https://github.com/paruzelk/powershell/actions/runs/45638316156) PASS 4909/165; commit `540f5df0`, ZIP SHA256 `fbfca030cdc5f9a364447a1c2c40fce3e364ce67431da94bb5a690c816a4d6ad`. REAL PASS 26.11.2026, transaction `20261126-143718-3dd67c95`, single POP3 `info@stios.ru.pst`, 10 planned/verified/reconciled/indexed, 0 deferred/unprocessed, PendingCleared=True, Outlook PID 7660 unchanged, workers 6460/19172, 13062671 logical bytes, Auto PartialOrBlocked/BatchLimitReached (cap 1). Multi-POP3 real acceptance remains open; no repeat of completed single-source test.

`-Quiet` включает приватный диагностический журнал; отдельная `Invoke-OPAAutoDev.ps1` возвращает коды 0/10/20/30 (только DEV, не разворачивать).

ARCH7e: `-Mode Auto -ConfirmDevAutoArchive` — только если ВСЕ обнаруженные POP3 PST разрешены для реального теста. Предварительно `-WhatIf` (не обнаруживает Outlook, проверяет параметры). Предел 10 писем на партию, до 100 партий на источник за запуск; `-AutoDevMaxBatches 1` для первого испытания. [Подробности и пример](docs/2.6.5-arch7e.md).

Новый тестовый контроллер `Invoke-OPALiveArchiveBatches.ps1` запускает Archive и Resume в отдельных процессах Windows PowerShell 5.1 STA, без перезапуска Outlook. Полный синтаксис и примеры — [ARCH7d](docs/2.6.5-arch7d.md).

Базовая версия метаданных: `0.9.4-rc1-build2.6.3-PREVIEW1` (схемы не менялись); ARCH8a1 — идентификатор DEV-сборки.

25.11.2026: ARCH7b3 `e4c61068` — CI 4872/165 PASS, реальный Archive/Resume 4/4 без перезапуска Outlook принят (транзакция 20261125-161734-1d203d2f). ARCH7c1 — CI 4881/165 PASS, [восстановление](docs/2.6.5-arch7c.md). ARCH7d1 — CI 4895/165 PASS; реальный запуск остановился до worker из-за конфликта $archive/$Archive. ARCH7d2 — CI 4898/165 PASS, совместный REAL PASS ARCH7c/d (20261125-173959-49d4a7fb, 2 verified, 1 deferred, 7 unprocessed, same Outlook). ARCH7e — [ограниченный Auto DEV](docs/2.6.5-arch7e.md), CI и single-POP3 REAL PASS. **ProductionReady=False. Auto без явного DEV-согласия закрыт. Не назначать DEV пользователям через планировщик.**

- [ARCH7e — ограниченный Auto, синтаксис и приёмка](docs/2.6.5-arch7e.md)
- [ARCH7d — контроллер worker, все ключи и реальный тест прерывания](docs/2.6.5-arch7d.md)
- [ARCH7c — восстановление и точный пример Resume](docs/2.6.5-arch7c.md)
- [Целевой Auto и аудит](docs/ARCH7a-AUTO-REQUIREMENTS.md)
- [Установка на RDS, планировщик вручную, PowerShell, GPO](docs/RDS-DEPLOYMENT.md)
- [Конфигурация](docs/CONFIGURATION.md)
- [Роадмап](docs/DELIVERY-ROADMAP.md)

Текущий DEV:
~~~powershell
.\OutlookPOP3Archive.ps1 -Mode Analyze
.\OutlookPOP3Archive.ps1 -Mode Plan -OlderThanMonths 12
$test = @{ProfileName='Outlook';SourcePst='C:\Test\mail.pst';ConfirmTestArchive=$true}
.\OutlookPOP3Archive.ps1 -Mode Archive @test -Limit 10 -WhatIf
.\Invoke-OPAArchiveBatches.ps1 @test -ConfirmOutlookRestart -BatchSize 100 -MaxMessages 100 -WhatIf
~~~

Для реального теста Archive/Resume использовать соответствующий runbook ARCH4/ARCH6. Для ARCH7b–f fresh-worker Resume Outlook не перезапускается. Старый Invoke-OPAArchiveBatches.ps1 может закрыть Outlook; не использовать для RDS.

Будущий Auto после допуска (НЕ запускать сейчас):
~~~powershell
.\OutlookPOP3Archive.ps1 -Mode Auto
.\OutlookPOP3Archive.ps1 -Mode Auto -OlderThanMonths 24
~~~

Целевые defaults: Auto, 12 месяцев, YearQuarter, DisableStoragePolicy=True, DisableArchivePstSizeLimit=True, IncludeRootMail=True, Safe, Continue, все POP3 до исчерпания eligible. Outlook не перезапускается. Размер PST — статистика; контроль свободного места остаётся. Конфигурация в param() основного PS1; CLI override, без JSON/INI. Реализация этих defaults предстоит.

## Полный справочник параметров OutlookPOP3Archive.ps1

Таблица отражает фактический param() ARCH7f, а не будущие defaults. Условия совместимости проверяются кодом. Common parameters PowerShell предоставляются CmdletBinding. WorkerPilot* — исторические DEV диагностики, не для планировщика.

| Ключ | Тип / диапазон | Default DEV | Назначение |
|---|---|---|---|
| `-Mode` | string | 'Analyze' | Analyze/Plan — диагностика; Archive/Resume — явный тест; Auto только с ConfirmDevAutoArchive. |
| `-ConfirmDevAutoArchive` | switch | False | Явное разрешение архивировать ВСЕ обнаруженные POP3 delivery PST как тестовые; только Mode Auto. |
| `-Quiet` | switch | False | DEV Auto: приватный диагностический лог и подавление вспомогательных потоков. |
| `-AutoBatchDelaySeconds` | int (0–300) | 2 | Пауза между подтверждёнными партиями одного PST. |
| `-AutoRecoveryDelaySeconds` | int (5–300) | 5 | Начальный recovery backoff, максимум 300 секунд. |
| `-AutoLogRetentionDays` | int (1–3650) | 30 | Ротация только успешных диагностических summary. |
| `-AutoDevMaxBatches` | int (1–100) | 100 | Только DEV Auto: максимум вызовов контроллера на источник, включая проверку исчерпания. |
| `-ProfileName` | string | не задан | Имя профиля Outlook; для тестового writer обязателен. |
| `-Transaction` | string | не задан | ID транзакции Resume. |
| `-SourcePst` | string | не задан | Точный локальный исходный POP3 PST; обязателен для writer DEV. |
| `-ConfirmTestArchive` | switch | False | Явное согласие на тестовый PST. |
| `-ConfirmLiveOutlookVerification` | switch | False | ARCH7b: тест Archive 1–10 или точный Resume в новом worker; attach-only. Без RecoverLiveInterrupted требуется неизменный Outlook. Не Auto, не контроллер. |
| `-RecoverLiveInterrupted` | switch | False | ARCH7c: только Resume + ConfirmTestArchive + ConfirmLiveOutlookVerification + точный Transaction. Проверка подтверждённого префикса (Move/skip), без новых Move. Разрешён уже естественно перезапущенный Outlook при строгой проверке процессов. |
| `-ARCH7dInterruptAfterReturned` | int (0–9) | 0 | DEV fault point: только подтверждённый live Archive 1–10, значение строго меньше Limit. Завершить worker ошибкой после указанного числа durable Move receipts; не повторять Archive. |
| `-ConfirmComplexAttachments` | switch | False | Экспериментальные MSG/OLE; Archive, Limit/BatchSize ≤10. |
| `-IncludeFolderPath` | string[] | не задан | Массив точных разрешённых путей папок. |
| `-IncludeRootMail` | switch | False | Включить письма непосредственно в корне PST. |
| `-ImportDeferredTransaction` | string | не задан | Импорт исключений завершённой транзакции без Move. |
| `-HistoricalThreatEntryId` | string | не задан | Точный первый необработанный EntryID; три Historical* обязательны вместе. |
| `-HistoricalDetectionId` | string | не задан | GUID обнаружения Defender для исторического hold. |
| `-HistoricalAttachmentName` | string | не задан | Имя вложения Type 1 для исторического hold. |
| `-RecoverInterrupted` | switch | False | Восстановление непрерывной прерванной серии без пропусков. |
| `-ExpectedInterruptedPlanned` | int (1,500) | 0 (не задан) | Ожидаемое число запланированных писем при RecoverInterrupted. |
| `-ExpectedInterruptedReturned` | int (1,500) | 0 (не задан) | Ожидаемое число MoveReturned, меньше Planned. |
| `-WhatIf` | switch | False | Тестовый writer/controller: проверка параметров без COM и постоянной записи; не снимает DEV gate. |
| `-VerboseItems` | switch | False | Подробный вывод по письмам. |
| `-Limit` | int | 0 | DEV Auto: 0 означает партию 10, явно 1–10; DEV Archive требует 1–500, live 1–10. |
| `-ArchiveGrouping` | string | 'YearQuarter' | None/Year/YearQuarter/YearMonth; структура внутри годового PST. |
| `-OlderThanMonths` | int | 12 | Возраст в месяцах; 0 только с IgnoreAge для Archive. |
| `-SourcePstHighWatermarkGB` | double | 40 | Порог legacy size policy. |
| `-SourcePstTargetSizeGB` | double | 35 | Цель legacy size policy. |
| `-DisableStoragePolicy` | switch | False | Отключение legacy size policy. |
| `-MaxArchivePstSizeGB` | double | 10 | Прикладной лимит архивного PST. |
| `-DisableArchivePstSizeLimit` | switch | False | Отключение прикладного лимита; сейчас Archive-only, несовместим с явными MaxArchivePstSizeGB/SafetyMarginGB. |
| `-SafetyMarginGB` | double | 0.5 | Резерв до лимита архива. |
| `-ArchiveDeletedItems` | switch | False | Legacy opt-in удалённых; DEV writer запрещает. |
| `-ArchiveDrafts` | switch | False | Legacy opt-in черновиков; DEV writer запрещает. |
| `-ArchiveJunk` | switch | False | Legacy opt-in спама; DEV writer запрещает. |
| `-IgnoreAge` | switch | False | Явное согласие на отсутствие возрастного порога. |
| `-AutoMaxResumeAttempts` | int (1,100) | 3 | Лимит legacy Auto recovery, не разрешает повтор неизвестного Move. |
| `-DurabilityMode` | string | 'Fast' | Fast/Safe; ARCH4 принудительно Safe. |
| `-TransactionRetentionDays` | int | 7 | Legacy срок очистки Completed; нельзя удалять доказательства исключений. |
| `-DisableTransactionCleanup` | switch | False | Отключение legacy очистки. |
| `-AutoTargetMinimum` | int | 50 | Минимум legacy target-driven batch. |
| `-AutoMaxEmptyBatches` | int | 2 | Лимит пустых партий legacy size policy. |
| `-WorkerPilot` | switch | False | Диагностический DEV canary, не writer. |
| `-ConfirmDevWorkerPilot` | switch | False | Явное подтверждение DEV диагностики. |
| `-WorkerPilotMaxOperations` | int (1,1) | 1 | Одна диагностическая операция. |
| `-WorkerPilotTimeoutSeconds` | int (1,30) | 10 | Таймаут диагностического worker, секунды. |
| `-WorkerPilotKeepArtifacts` | switch | False | Сохранять диагностические артефакты. |
| `-WorkerPilotProbeSynthetic` | switch | False | BW2: чтение одной synthetic fixture. |
| `-WorkerPilotRunId` | string | '' | ID диагностического запуска. |
| `-WorkerPilotSourcePst` | string | '' | Путь synthetic PST. |
| `-WorkerPilotConfirmSourceSizeDifference` | switch | False | BW2c: согласие на изменение размера fixture. |
| `-WorkerPilotExpectedSourceSizeBytes` | long | 0 | Ожидаемый размер synthetic PST в байтах. |
| `-WorkerPilotReviewHistoricalFence` | switch | False | BW4a: read-only исторический Intent. |
| `-WorkerPilotExpectedHistoricalJournalSha256` | string | '' | SHA-256 исторического журнала. |
| `-WorkerPilotReviewPerItemFence` | switch | False | BW4b: проверка per-item evidence. |
| `-WorkerPilotPrimaryPath` | string | '' | Первичное доказательство BW4b. |
| `-WorkerPilotIndependentPath` | string | '' | Независимое доказательство BW4b. |
| `-WorkerPilotReviewOutlookPerItem` | switch | False | BW4c: чтение точного письма в Outlook. |
| `-WorkerPilotCandidateFolderEntryId` | string | '' | EntryID папки. |
| `-WorkerPilotCandidateEntryId` | string | '' | EntryID письма. |
| `-WorkerPilotMaxFolderItems` | int (1,5000) | 1000 | Граница чтения папки. |
| `-WorkerPilotReviewHistoryReplay` | switch | False | BW4d: read-only replay audit. |
| `-WorkerPilotReviewFreshSynthetic` | switch | False | BW4e: фиксация наблюдённой disposable fixture. |
| `-WorkerPilotCandidateReviewId` | string | '' | ID проверки кандидата. |
| `-WorkerPilotExpectedCandidateInternetMessageId` | string | '' | Ожидаемый InternetMessageId. |
| `-WorkerPilotExpectedCandidateSearchKeySha256` | string | '' | SHA-256 SearchKey. |
| `-WorkerPilotExpectedCandidateContentFingerprintSha256` | string | '' | SHA-256 fingerprint. |
| `-WorkerPilotUseTargetedMessageIdReadOnly` | switch | False | BW4e2: DASL Restrict read-only. |
| `-WorkerPilotReviewFreshFixtureScope` | switch | False | BW4f: узкая проверка disposable fixture. |
| `-WorkerPilotExpectedFreshTestId` | string | '' | Ожидаемый ID disposable test. |

## Полный справочник Invoke-OPAArchiveBatches.ps1 (только DEV)

| Ключ | Тип / диапазон | Default DEV | Назначение |
|---|---|---|---|
| `-SourcePst` | string | обязательный | Точный локальный исходный POP3 PST; обязателен для writer DEV. |
| `-ProfileName` | string | обязательный | Имя профиля Outlook; для тестового writer обязателен. |
| `-ConfirmTestArchive` | switch | False | Явное согласие на тестовый PST. |
| `-ConfirmOutlookRestart` | switch | False | Обязательное согласие на закрытие Outlook в тестовом контроллере; НЕ для RDS. |
| `-BatchSize` | int (1,500) | 500 | Размер партии. |
| `-MaxMessages` | int (1,2147483647) | 10000 | Общий лимит успешно проверенных писем. |
| `-MaxBatches` | int (1,100000) | 100 | Максимум партий. |
| `-OlderThanMonths` | int (0,1200) | 12 | Возраст в месяцах; 0 только с IgnoreAge для Archive. |
| `-ArchiveGrouping` | string | 'YearQuarter' | None/Year/YearQuarter/YearMonth; структура внутри годового PST. |
| `-IncludeFolderPath` | string[] | не задан | Массив точных разрешённых путей папок. |
| `-IncludeRootMail` | switch | False | Включить письма непосредственно в корне PST. |
| `-IgnoreAge` | switch | False | Явное согласие на отсутствие возрастного порога. |
| `-ConfirmComplexAttachments` | switch | False | Экспериментальные MSG/OLE; Archive, Limit/BatchSize ≤10. |
| `-MaxArchivePstSizeGB` | double (0.01,1000) | 10 | Прикладной лимит архивного PST. |
| `-SafetyMarginGB` | double (0,100) | 0.5 | Резерв до лимита архива. |
| `-DisableArchivePstSizeLimit` | switch | False | Отключение прикладного лимита; сейчас Archive-only, несовместим с явными MaxArchivePstSizeGB/SafetyMarginGB. |
| `-RestartTimeoutSeconds` | int (5,300) | 60 | Таймаут остановки Outlook, секунды. |
| `-SkipPolicy` | string | 'Continue' | Continue — продолжить после пропуска; Stop — остановиться после партии. |
| `-ImportDeferredTransaction` | string | не задан | Импорт исключений завершённой транзакции без Move. |
| `-HistoricalThreatEntryId` | string | не задан | Точный первый необработанный EntryID; три Historical* обязательны вместе. |
| `-HistoricalDetectionId` | string | не задан | GUID обнаружения Defender для исторического hold. |
| `-HistoricalAttachmentName` | string | не задан | Имя вложения Type 1 для исторического hold. |
| `-RecoverTransaction` | string | не задан | Точный ID для verification-only recovery, без новых Archive options. |
| `-RecoverInterrupted` | switch | False | Восстановление непрерывной прерванной серии без пропусков. |
| `-ExpectedInterruptedPlanned` | int (1,500) | 0 (не задан) | Ожидаемое число запланированных писем при RecoverInterrupted. |
| `-ExpectedInterruptedReturned` | int (1,500) | 0 (не задан) | Ожидаемое число MoveReturned, меньше Planned. |
| `-WhatIf` | switch | False | Тестовый writer/controller: проверка параметров без COM и постоянной записи; не снимает DEV gate. |

## Вспомогательные команды

### Get-OPAArchiveMessageInventory.ps1

~~~powershell
param([Parameter(Mandatory=$true)][string]$SourcePst,
      [Parameter(Mandatory=$true)][string]$ProfileName)
~~~

### Get-OPAArchiveRootInventory.ps1

~~~powershell
param([Parameter(Mandatory=$true)][string]$SourcePst,
      [Parameter(Mandatory=$true)][string]$ProfileName)
~~~

### Export-OPADeferredReport.ps1

~~~powershell
param([Parameter(Mandatory=$true)][string]$SourcePst,
      [Parameter(Mandatory=$true)][string]$ProfileName,
      [Parameter(Mandatory=$true)][string]$OutputDirectory)
~~~

## История разработки и лабораторные runbooks


**ARCH6f3c3 DEV:** [универсальный пропуск локальной ошибки вложения, синтаксис и предохранитель](docs/2.6.5-arch6f3c3.md).

**ARCH6f3c2 DEV:** [антивирусные блокировки, историческое исключение и синтаксис](docs/2.6.5-arch6f3c2.md).

**ARCH6f3c1 DEV:** [восстановление прерванной партии (точный ID и ожидаемые счётчики)](docs/2.6.5-arch6f3c1.md). Не вызывает Move; production closed.

**ARCH6f3a DEV:** [Continue по умолчанию, безопасные пропуски и импорт исторического пропуска](docs/2.6.5-arch6f3a.md). Производственный режим закрыт.

## ARCH6f2 DEV — письма в корне PST

Новый ключ `-IncludeRootMail` разрешает архивацию непосредственно из корня выбранного тестового POP3 PST. Используйте `-IncludeFolderPath '\\info@stios.ru'` для выбора только корня. Маршрут и примеры: [ARCH6f2](docs/2.6.5-arch6f2.md). Без ключа корень не переносится.


## ARCH6ae DEV — запуск и ключи

[Полный синтаксис нового контроллера, восстановления, инвентаризации корня и лимита PST](docs/2.6.5-arch6ae.md). Существующий Archive/Resume сохранён. Новый `Invoke-OPAArchiveBatches.ps1` автоматически обрабатывает партии до 500 писем с общим лимитом выше 500, явным разрешением перезапуска Outlook и проверкой каждого завершённого пакета. `-WhatIf` не обращается к Outlook. Производственный Auto закрыт до ARCH6f.


## ARCH5b DEV

[Исправление очистки MSG и диагностика](docs/2.6.5-arch5b-msg-cleanup.md). При нулевом переносе Resume не нужен; NoPendingBatch — нормальный статус. Сохраняется защита частных временных каталогов.


## ARCH5a DEV

[Рекурсивная проверка вложенных MSG и запуск](docs/2.6.5-arch5a-embedded-message-witness.md). Для типа 5 используется семантический digest вложенного MailItem, а не бинарный SHA контейнера. При нулевом числе Move/claims и подтверждённом завершении выбора транзакция завершается без перезапуска Outlook. Реальный тест ARCH5 выявил нестабильность двух MSG-экспортов; письмо осталось в источнике.


## ARCH5 DEV — новый синтаксис

[Полный запуск, папки, кварталы, MSG/OLE и ограничения](docs/2.6.5-arch5-folder-grouping-attachments.md). ARCH4 подтверждён реальными 598 письмами. ARCH5 использует исходный безопасный Archive/Resume; `-IncludeFolderPath` выбирает точные разрешённые POP3 папки, `-ConfirmComplexAttachments` разрешает экспериментальный побайтовый экспорт MSG/OLE только в партиях 1–10. Обычные вложения до 1 ГиБ; unsupported/unstable экспорт пропускается, после Move несовпадение блокирует commit. Новый русский вывод версии, параметров и прогресса. Production/Auto закрыты.


**Подтверждённый реальный контрольный тест ARCH3:** 10 писем, 12 вложений, независимая проверка после перезапуска Outlook, 10 Reconciled + 10 записей DuplicateIndex, финальный CommitComplete=True. Контрольный релиз `ARCH3x2c-dev-g2955cc8a` сохранён. [Результаты и план интеграции ARCH4 в основной архиватор](docs/ARCH3-COMPLETED-ARCH4.md). Источник `info@stios.ru.pst` является тестовым. Реальные ARCH3 Prepare/Move/Seal/Commit повторять не нужно. Производственный writer пока закрыт.



## ARCH4 — основной архиватор, пакетный режим (DEV)

**Параметры и примеры:** [полный синтаксис и порядок работы ARCH4](docs/2.6.5-arch4-batch-archive.md). Новый явный `-ConfirmTestArchive` + `-SourcePst` + профиль разрешает только контролируемый тестовый `Archive` (1–500 писем) и `Resume` (только независимая проверка и фиксация). Production и Auto закрыты.

~~~powershell
$common = @{ ProfileName='Outlook'; SourcePst='C:\Users\bogoderov_e\Documents\Файлы Outlook\info@stios.ru.pst'; ConfirmTestArchive=$true }
.\OutlookPOP3Archive.ps1 -Mode Archive @common -Limit 100 -OlderThanMonths 60 -ArchiveGrouping Year -WhatIf
.\OutlookPOP3Archive.ps1 -Mode Archive @common -Limit 100 -OlderThanMonths 60 -ArchiveGrouping Year
# Полностью перезапустить Outlook, затем:
.\OutlookPOP3Archive.ps1 -Mode Resume @common
~~~

Новый пакет не может обойти незавершённый старый; `ARCH4.pending` сохраняется до независимой проверки и фиксации. Повтор неизвестного Move запрещён. Нет зависимости от длины/хэша исходного PST, исходного числа писем или исторического SHA индекса. Целевые партии 100/500; первый реальный пакет ещё предстоит проверить на тестовом PST.

### ARCH3x2c — исправление реального preflight (ошибка первого письма)

Пользовательский ARCH3x1b `Status` PASS (`NoRealTenWriterEntry`), но реальный `Audit` остановился с `full original preflight row drift at ordinal 1`: новая live row не возвращала `TargetFolderPath` из проверенных ARCH3w1 Intent и ARCH3v Seal. Исправлена ровно одна проекция: оригинальный маршрут `2020\Входящие` теперь присутствует и сверяется с обоими sealed источниками; полный semantic SHA Body/HTML/вложений и отсутствие проверки размера PST сохраняются. Шесть новых тестов, включая десятистрочный preflight без Outlook. **Никакой Move не выполнялся.** [Команды проверки ARCH3x2c](docs/2.6.5-arch3x2c-preflight-row-contract.md).

### ARCH3x2 unified — исправление ARCH3x1b и независимая проверка после реального batch-10

**Настоящий алгоритм:** никаких сравнений исходного/архивного PST по размеру или полному SHA для допуска переноса; без повторного выбора первых десяти сообщений. Открываем ровно 10 исторически подготовленных конкретных EntryID, проверяем полный оригинальный Body/HTML/recipients/user state/реальные SHA-256 байтов вложений, затем однократный original MailMover. После нового процесса Outlook отдельный `Invoke-ARCH3x2.ps1 -Mode Review` вызывает ORIGINAL `Test-OPAArchiveMoves -ExpectedMoved 10 -RequireSemanticWitness` без требования к общему числу Inbox; `Seal` создаёт защищённое доказательство, `Commit` только по новому разрешению дописывает 10 original Reconciled и индекс, `Recover` — только index/journal, без повторного Move. Исходный ARCH3w1 манифест/журнал **не изменяются**. Все команды и ограничения: [ARCH3x2 unified runbook](docs/2.6.5-arch3x2-unified-live-ten.md).

~~~powershell
.\Invoke-ARCH3x1.ps1 -Mode Status -RunId '093b5ce9-4a90-46fa-b6a5-7cdba61d2f15'
.\Invoke-ARCH3x2.ps1 -Mode Status -RunId '093b5ce9-4a90-46fa-b6a5-7cdba61d2f15'
~~~

### ARCH3x1a — исправлена избыточная блокировка при физическом росте тестового PST

Оператор успешно выполнил ARCH3w1 Prepare/Review: 10/10 исходных Intent, 12 вложений, запечатанные ManifestSha256 `7568fb8...` и JournalSha256 `a70fc0a...`. ARCH3x1 Plan прошёл; Audit был блокирован только потому, что исходный PST увеличился с 7735903232 до 7756473344 байт. Все original Preview/StoreID/Index SHA и EntryID десяти писем остались прежними. В ARCH3x1a только явный внутренний флаг позволяет рост файла до 256 МиБ; ORIGINAL ARCH3v по умолчанию строго проверяет размер, все десять full semantic witnesses/ARCH3w1 исторический Audit SHA и оригинальный ArchiveVerifier остаются обязательными. Исторический Audit digest по исходной длине сохраняется, новый PreflightDigest отдельно привязан к наблюдаемому размеру PST. Никаких архиваций в CI, нет повторного Prepare, нет Resume/Auto; [ARCH3x1a команды и защитные ограничения](docs/2.6.5-arch3x1a-source-pst-physical-growth.md).

### ARCH3x1 — ограниченный однократный реальный TEST-PST batch-10 через ORIGINAL MailMover

Использует десять immutable ARCH3v/ARCH3w1 оригинальных полных SHA и десять Intent; отдельный исходный живой Audit только для чтения возвращает PreflightDigest. После явного -ConfirmTenRealMoves оригинальный MailMover записывает per-item durable claim + ProviderInvocation до ровно одного COM Move, без автоматического повтора. После 10 MoveReturned **Reconciled и shared DuplicateIndex НЕ записываются до отдельного независимого Outlook restart + оригинального ArchiveVerifier**. При любом частичном результате сохранять evidence, не повторять Move. 24 новые Pester; [полный синтаксис и runbook](docs/2.6.5-arch3x1-real-ten-original-mailmover.md). ProductionReady=False.

~~~powershell
.\Invoke-ARCH3x1.ps1 -Mode Status -RunId '093b5ce9-4a90-46fa-b6a5-7cdba61d2f15' | Format-List
~~~

### ARCH3x — десять fake-only original MailMover provider fences, без реального Move

Внутри оригинального MailMover добавлен только синтетический 10-item claim/provider boundary с CreateNew/Flush(true), SHA-цепочкой и остановкой на четырёх аварийных окнах. Исправлен путь dot-source в CLI ARCH3w1 на существующий исходный модуль. Испытания ARCH3s–ARCH3v повторять не нужно. Full interface: [ARCH3x runbook](docs/2.6.5-arch3x-original-ten-provider-fence.md). WriterPermit=False и ProductionReady=False, настоящие Move/PST/Index запрещены.

~~~powershell
.\Invoke-ARCH3x.ps1 -Mode Plan -RunId '093b5ce9-4a90-46fa-b6a5-7cdba61d2f15' | Format-List
$fake = .\Invoke-ARCH3x.ps1 -Mode Synthetic -Fault AfterInvocation -FaultAt 4
.\Invoke-ARCH3x.ps1 -Mode Inspect -Workspace $fake.Workspace | Format-List
~~~

### ARCH3w1 — original ARCH3q/ARCH3r + живой original ArchiveVerifier Part2 вместо бинарного SHA (без Move)

**ARCH3w физически корректно остановил Prepare до записи Intent**: старый SHA Part2 `43cbb...`, новый `468f...`, размер 525312 не изменился. ARCH3w1 сохраняет строгий raw SHA Part1, защищённый ARCH3v seal и 10 original source full semantic SHA; архив Part2 проверяется по immutable историческому ARCH3q `Reconciled`, индексу 501 и исходному ARCH3i witness плюс **текущему живому** оригинальному `Test-OPAArchiveMoves -RequireSemanticWitness` с полным сравнением Body/HTML/вложений. Исторический `ARCH3p` precommit reader после Reconciled **не вызывается**. Никакой физический SHA Part2 не используется для разрешения Intent, пока семантика полностью не проверена; размер Part2 строго 525312. Если хотя бы одна проверка не удалась — никаких записей.

```powershell
$pin=@{
 RunId='093b5ce9-4a90-46fa-b6a5-7cdba61d2f15'
 SealSha256='d071afbff028d4cbadcea69318a6d68009242ac401cd2a91abf08b5ffe9f6799'
 ExpectedAuditSha256='609e60e01082860ec8dfd936510243c812ba2c99b1403685a3d96c3718000a21'
 ExpectedPreviewSha256='d9bc37c5f87aace732adb122d89488eb44111b7333ebf3b5d33c087766a42e57'
 ExpectedOriginalIndexSha256='5ada35eb30f34ff60dc4b89f23aa071b72cc0b98e5ff57299d61f1714b13d7ae'
}
.\Invoke-ARCH3w1.ps1 -Mode Plan @pin | Format-List
$audit=.\Invoke-ARCH3w1.ps1 -Mode Audit @pin
$audit | Format-List
.\Invoke-ARCH3w1.ps1 -Mode Prepare @pin -ExpectedPrepareDigest $audit.PrepareDigest -ConfirmPrepareIntent -WhatIf | Format-List
# Только после проверки Audit и WhatIf; новый digest ARCH3w1, НЕ старый 7f4d...:
$prepared=.\Invoke-ARCH3w1.ps1 -Mode Prepare @pin -ExpectedPrepareDigest $audit.PrepareDigest -ConfirmPrepareIntent -Confirm:$false
.\Invoke-ARCH3w1.ps1 -Mode Review -RunId $pin.RunId -SealSha256 $pin.SealSha256 -ManifestSha256 $prepared.ManifestSha256 -JournalSha256 $prepared.JournalSha256 | Format-List
```

[ARCH3w1: полный синтаксис, оригинальный архивный verifier Part2, строгие ограничения и история исходных SHA](docs/2.6.5-arch3w1-semantic-part2-proof.md). Сохранено `WriterPermit=False`, `ProductionReady=False`, `MoveClaimed=False`, `AutomaticMoveRetryAllowed=False`.



### ARCH3w — 10 REAL TEST-PST original OperationJournal Intent в защищённом LOCALAPPDATA (без Move)

Оператор подтвердил реальный ARCH3v `Seal → independent Review`, десять полных исходных original ARCH2b semantic SHA, 12 вложений, `SealSha256=d071afb...`. ARCH3w повторно проверяет **все десять** исходных сообщений original ARCH3u + ARCH2b, SHA существующих частей `Archive-2020.pst` и `Archive-2020-02.pst`, неизменность общего `DuplicateIndex` и свободный `Archive-2020-03.pst`. Затем **только отдельно подтверждаемый** `Prepare` создаёт protected manifest + десять ORIGINAL `Write-OPAOperationJournalEvent -Phase Intent`; новый PST, общий индекс, COM Move и MoveClaimed остаются закрытыми. Повторять Prepare после любой частичной записи **запрещено**.

```powershell
$pin=@{
 RunId='093b5ce9-4a90-46fa-b6a5-7cdba61d2f15'
 SealSha256='d071afbff028d4cbadcea69318a6d68009242ac401cd2a91abf08b5ffe9f6799'
 ExpectedAuditSha256='609e60e01082860ec8dfd936510243c812ba2c99b1403685a3d96c3718000a21'
 ExpectedPreviewSha256='d9bc37c5f87aace732adb122d89488eb44111b7333ebf3b5d33c087766a42e57'
 ExpectedOriginalIndexSha256='5ada35eb30f34ff60dc4b89f23aa071b72cc0b98e5ff57299d61f1714b13d7ae'
}
.\Invoke-ARCH3w.ps1 -Mode Plan @pin | Format-List
$audit=.\Invoke-ARCH3w.ps1 -Mode Audit @pin
$audit | Format-List
.\Invoke-ARCH3w.ps1 -Mode Prepare @pin -ExpectedPrepareDigest $audit.PrepareDigest -ConfirmPrepareIntent -WhatIf | Format-List
# Только после проверки Plan/Audit/WhatIf:
$prepared=.\Invoke-ARCH3w.ps1 -Mode Prepare @pin -ExpectedPrepareDigest $audit.PrepareDigest -ConfirmPrepareIntent -Confirm:$false
.\Invoke-ARCH3w.ps1 -Mode Review -RunId $pin.RunId -SealSha256 $pin.SealSha256 -ManifestSha256 $prepared.ManifestSha256 -JournalSha256 $prepared.JournalSha256 | Format-List
```

[Полный синтаксис ARCH3w, аварийные ограничения, параметры и исходные SHA](docs/2.6.5-arch3w-ten-original-intents.md). `ProductionReady=False`, `WriterPermit=False`, `MoveClaimed=False`, `Archive/Resume/Auto` запрещены.



### ARCH3v — полные оригинальные SHA256 для 10 РЕАЛЬНЫХ TEST-PST сообщений без Move (DEV)

После успешного ARCH3u `Plan/Inventory`: **точно та же партия** 10 писем POP3 Inbox (2020), 12 вложений, исходный shared `DuplicateIndex` 501, `Archive-2020-03.pst` только preview. ARCH3v повторяет ARCH3u и использует ORIGINAL `Get-OPA265ARCH2bMailSemanticWitness` для Body/HTML/recipients/state и реального `SaveAsFile` attachment byte SHA; отдельная защищённая запись *только evidence* возможна после внешнего `AuditSha256`. Никакого `MailItem.Move`, new PST, OperationJournal или DuplicateIndex записи; `WriterPermit=False`, `ProductionReady=False`.

```powershell
$pin=@{
 RunId='093b5ce9-4a90-46fa-b6a5-7cdba61d2f15'
 SourcePst='C:\Users\bogoderov_e\Documents\Файлы Outlook\info@stios.ru.pst'
 ExpectedPreviewSha256='d9bc37c5f87aace732adb122d89488eb44111b7333ebf3b5d33c087766a42e57'
 ExpectedSourceStoreIdSha256='c6f1cb064a78b6d8c676ace07d6ae8202f2477046e48d17baeade82581837ca3'
 ExpectedOriginalIndexSha256='5ada35eb30f34ff60dc4b89f23aa071b72cc0b98e5ff57299d61f1714b13d7ae'
 ExpectedSourcePstLengthBytes=7735903232
}
.\Invoke-ARCH3v.ps1 -Mode Plan -RunId $pin.RunId -SourcePst $pin.SourcePst | Format-List
$audit=.\Invoke-ARCH3v.ps1 -Mode Audit @pin
$audit | Format-List
.\Invoke-ARCH3v.ps1 -Mode Seal @pin -ExpectedAuditSha256 $audit.AuditSha256 -ConfirmEvidenceWrite -WhatIf | Format-List
# ONLY after independent check:
$sealed=.\Invoke-ARCH3v.ps1 -Mode Seal @pin -ExpectedAuditSha256 $audit.AuditSha256 -ConfirmEvidenceWrite -Confirm:$false
.\Invoke-ARCH3v.ps1 -Mode Review -RunId $pin.RunId -SealSha256 $sealed.SealSha256 | Format-List
```

[Полный синтаксис, контрольные значения, риски и runbook ARCH3v](docs/2.6.5-arch3v-real-ten-full-semantic-witness.md). Review не подключается к Outlook; `Seal` **не разрешает** Move. На естественный дрейф PST/индекса/выборки — STOP. Отдельный ARCH3w понадобится для защищённого durable Intent до какого-либо Move.



### ARCH3u — реальный тестовый POP3 PST, предварительный batch-10 без Move

Тестовый `info@stios.ru.pst` разрешён для **чтения**: новый ARCH3u находит 10 ещё не индексированных исходных Inbox MailItems одного года через ORIGINAL `ArchiveSelector`, проверяет исходный POP3 StoreID и повторно читает каждый EntryID, оригинальный `DuplicateIndex` и имеющиеся годовые части, строит оригинальные `ARCH3b` контракты на **следующую свободную часть архива**. `Plan` не подключается к Outlook; `Inventory` обращается к Outlook только для чтения. Без durable witness, Intent, PST/Journal/Index writer; `WriterPermit=False`, `ProductionReady=False`.

```powershell
$run=[guid]::NewGuid().ToString('D')
$source='C:\Users\bogoderov_e\Documents\Файлы Outlook\info@stios.ru.pst'
.\Invoke-ARCH3u.ps1 -Mode Plan -RunId $run -SourcePst $source | Format-List
# PowerShell 5.1 -STA; Outlook профиля Outlook уже запущен
.\Invoke-ARCH3u.ps1 -Mode Inventory -RunId $run -SourcePst $source | Format-List
```

[ARCH3u: полный синтаксис, runbook и предупреждения](docs/2.6.5-arch3u-real-test-pst-ten-readonly-preflight.md). Следующий отдельный этап ARCH3v — полные ARCH2b witness и durable evidence до любого реального Move; текущий `Archive/Resume/Auto` заблокирован.



### ARCH3t — восстановление только частичного TEMP DuplicateIndex после original verifier (без Outlook)

ARCH3s уже выполняет оригинальный `ArchiveVerifier` на 10 fake Outlook MailItems и затем создаёт original TEMP `OperationJournal` и `DuplicateIndex`. ARCH3t добавляет независимый `Audit` и явно разрешаемый `Recover` **только недостающих index entries** из состояния `10 Reconciled / 2 Indexed`. Требуются исходные SHA256 и повторный оригинальный fake-verifier; повреждённые, дублированные или незавершённые записи блокируются. **Нет Move, реального PST и разрешения на production.**

```powershell
$partial = .\Invoke-ARCH3s.ps1 -Mode Integration -JournalFault AfterIndexAppend -FaultAt 2
$audit = .\Invoke-ARCH3t.ps1 -Mode Audit -Workspace $partial.OriginalJournalWorkspace
.\Invoke-ARCH3t.ps1 -Mode Recover -Workspace $audit.Workspace -ExpectedJournalSha256 $audit.OriginalJournalSha256 -ExpectedIndexSha256 $audit.OriginalIndexSha256 -ConfirmSyntheticRecovery -WhatIf
$done = .\Invoke-ARCH3t.ps1 -Mode Recover -Workspace $audit.Workspace -ExpectedJournalSha256 $audit.OriginalJournalSha256 -ExpectedIndexSha256 $audit.OriginalIndexSha256 -ConfirmSyntheticRecovery -Confirm:$false
$done | Format-List
```

[Полный синтаксис и fail-closed правила ARCH3t](docs/2.6.5-arch3t-synthetic-index-only-recovery.md). `WriterPermit=False`, `ProductionReady=False`; отдельный реальный batch-10 пока не разрешён.

### ARCH3s — оригинальный `ArchiveVerifier` на десяти fake Outlook MailItems (без реальных PST)

Развивает успешный ARCH3r: не модифицируя original `ArchiveVerifier.ps1`, запускает `Test-OPAArchiveMoves` на десяти fake MailItem с реальным оригинальным ARCH2b full semantic SHA (Body/HTML/Recipients/attachment `SaveAsFile`), source absent и exactly 10 destination objects. Только после полного PASS разрешена **TEMP-only** интеграция original OperationJournal / DuplicateIndex. Для следующего этапа остаётся восстановление частичного пакетного commit и затем отдельно авторизованный реальный тестовый batch; `WriterPermit=False`.

```powershell
.\Invoke-ARCH3s.ps1 -Mode VerifierOnly | Format-List
.\Invoke-ARCH3s.ps1 -Mode Integration | Format-List
.\Invoke-ARCH3s.ps1 -Mode Integration -VerifierFault AttachmentDrift -FaultAt 4 | Format-List
.\Invoke-ARCH3s.ps1 -Mode Integration -JournalFault AfterIndexAppend -FaultAt 2 | Format-List
```

Все ключи, значения, ожидаемые статусы и пределы: [ARCH3s](docs/2.6.5-arch3s-original-verifier-fake-ten.md). Существующий завершённый ARCH3q journal/index checkpoint не меняется.

### ARCH3r — завершённый реальный checkpoint ARCH3q и 10 синтетических писем (CI-only)

Оператор завершил реальный ARCH3o → ARCH3p → ARCH3q: **один реальный `MailItem.Move`**, новый PID Outlook и ORIGINAL `ArchiveVerifier` подтвердили source absent / archive one / полный semantic match; оригинальный `OperationJournal` содержит `Intent → Reconciled`, общий `DuplicateIndex` увеличился **500 → 501**, независимый `Readback` PASS. ARCH3r проверяет эти результаты в `Plan/Audit` со строгими закреплёнными SHA и реализует `Synthetic10` только в **OS TEMP** через оригинальный full semantic comparer, OperationJournal и DuplicateIndex. На реальный архив и индекс ARCH3r ничего не записывает.

```powershell
.\Invoke-ARCH3r.ps1 -Mode Synthetic10 | Format-List
.\Invoke-ARCH3r.ps1 -Mode Synthetic10 -InjectFault ProviderUnknown -FaultAt 4 | Format-List
```

Примечание: синтетический прогон **не является** полным Outlook `Test-OPAArchiveMoves` на десяти сообщениях; `WriterPermit=False`, `ProductionReady=False`. [Команды, точные SHA, полные ключи и границы ARCH3r](docs/2.6.5-arch3r-completed-checkpoint-and-synthetic-ten.md).

### ARCH3q — после реального ARCH3p: оригинальный Reconciled + общий DuplicateIndex 501

Реальный ARCH3o Move и ARCH3p независимый postrestart `ArchiveVerifier` подтверждены. ARCH3q добавляет защищённый `Seal`, затем **отдельное** решение `Commit`: оригинальный `OperationJournal -Phase Reconciled` и лишь после независимого readback — оригинальный append-only `DuplicateIndex`, переход 500 → 501, затем final SHA и readback. `Recover` умеет завершить частичный index-commit **без второго Reconciled и без `Move()`**. `Plan`, `Status`, `Review` не пишут.

```powershell
$pin=@{RunId='9d276dc4-a0e6-4e74-891f-81502fafe7db'; IntentSha256='f0860d55c5939498094832a8b924dbca9b65532cf53f8234f4aeda97ab631a2b'; JournalSha256='a19f113a6454b1d17333c9a53fc22d065876754b9fbab3167087487d0b2b981e'}
.\Invoke-ARCH3q.ps1 -Mode Plan @pin | Format-List
.\Invoke-ARCH3q.ps1 -Mode Status @pin | Format-List
.\Invoke-ARCH3q.ps1 -Mode Seal @pin -ConfirmSeal -WhatIf | Format-List
```

**Сначала только Plan/Status/WhatIf.** Режим `Commit` действительно изменяет оригинальный журнал и индекс, поэтому выполняется отдельно после принятия Seal. Полный синтаксис: [ARCH3q](docs/2.6.5-arch3q-original-postrestart-journal-index-commit.md). `ProductionReady=False`.

### ARCH3p — независимый реальный Outlook restart + ORIGINAL ArchiveVerifier (READ ONLY)

После подтверждения ARCH3o `Audit`, `WhatIf`, `Status` создан независимый **PostRestartReview**: сверка исходного защищённого ARCH3j Intent/Journal и ARCH3o `WriterEntry → DestinationReady → MoveClaimed → ProviderInvocation → (MoveReturned)`, обязательное подтверждение НОВОГО процесса Outlook, ровно одной записи в уже созданной Part2 и полного semantic witness оригинальным `Test-OPAArchiveMoves`. Если COM вернул результат, но `MoveReturned` не записался, можно расследовать исходный outcome **без повтора Move**. `DuplicateIndex` и original `OperationJournal` остаются без изменений.

```powershell
$pin=@{RunId='9d276dc4-a0e6-4e74-891f-81502fafe7db';IntentSha256='f0860d55c5939498094832a8b924dbca9b65532cf53f8234f4aeda97ab631a2b';JournalSha256='a19f113a6454b1d17333c9a53fc22d065876754b9fbab3167087487d0b2b981e'}
# Выполнять ПОСЛЕ единственного ARCH3o Move и настоящего restart Outlook:
.\Invoke-ARCH3p.ps1 -Mode Plan @pin | Format-List
.\Invoke-ARCH3p.ps1 -Mode Review @pin | Format-List
```

**Не выполняйте ARCH3p Review до реального Move**: ещё нет `MoveClaimed`, проверка остановится. [Контракт и полные параметры ARCH3p](docs/2.6.5-arch3p-independent-postrestart-original-verifier.md). `WriterPermit=False`, `ProductionReady=False`.

### ARCH3o — защищённый ровно один реальный Move ТЕСТОВОГО POP3 PST (DEV)

Разработан новый ограниченный one-shot путь **внутри оригинального `MailMover.ps1`**: новый Year2020 Part2, без открытия Part1, неизменяемый `WriterEntry` до PST, `MoveClaimed` и `ProviderInvocation` до единственного Outlook COM `Move`, без записи в общий `DuplicateIndex` и без `OperationJournal Reconciled` до независимого настоящего Outlook restart. `Move` является **разрушительной тестовой операцией**, требует explicit `-ConfirmOneRealMove`, не допускает retry. `ProductionReady=False`.

```powershell
$pin=@{RunId='9d276dc4-a0e6-4e74-891f-81502fafe7db'; IntentSha256='f0860d55c5939498094832a8b924dbca9b65532cf53f8234f4aeda97ab631a2b'; JournalSha256='a19f113a6454b1d17333c9a53fc22d065876754b9fbab3167087487d0b2b981e'}
.\Invoke-ARCH3o.ps1 -Mode Plan @pin | Format-List
.\Invoke-ARCH3o.ps1 -Mode Audit @pin | Format-List
.\Invoke-ARCH3o.ps1 -Mode Move @pin -ConfirmOneRealMove -WhatIf | Format-List
.\Invoke-ARCH3o.ps1 -Mode Status @pin | Format-List
```

**Реальный `-Mode Move` не запускать до просмотра `Plan`/`Audit` и планирования независимой проверки после перезапуска Outlook.** [Подробный контракт, синтаксис и предупреждения ARCH3o](docs/2.6.5-arch3o-one-real-original-mover.md).

### ARCH3n — original ARCH3j Intent ↔ original synthetic Year Part2 (READ ONLY)

Синтетическая принудительная Part2 из ARCH3m привязана к существующим *неизменным* реальным ARCH3j PrepareIntent, OperationJournal, ARCH3i full witness и original DuplicateIndex. Проверяются exact RunId, SHA, единственная Part1 271360 байт, свободная Part2 и 500 индексных записей. Реальный `Move` по-прежнему ЗАБЛОКИРОВАН.

```powershell
$pin=@{RunId='9d276dc4-a0e6-4e74-891f-81502fafe7db'; IntentSha256='f0860d55c5939498094832a8b924dbca9b65532cf53f8234f4aeda97ab631a2b'; JournalSha256='a19f113a6454b1d17333c9a53fc22d065876754b9fbab3167087487d0b2b981e'}
.\Invoke-ARCH3n.ps1 -Mode Plan @pin | Format-List
.\Invoke-ARCH3n.ps1 -Mode Audit @pin | Format-List
```

[Подробные проверки и полный синтаксис ARCH3n](docs/2.6.5-arch3n-pinned-real-intent-bridge.md). `WriterPermit=False`, `ProductionReady=False`.

### ARCH3m — оригинальный Part2 ДО создания PST (только синтетика)

Внутри исходного Get-OPAArchiveDestination под строгими ARCH3d+ARCH3l fake TEMP границами -ARCH3mSyntheticForcePart2 проверяет exact Year2020 Part2 ДО New-OPAArchivePst, не открывая Part1. Оригинальная синтетическая цепочка PrepareIntent → DestinationReady → SourceWitnessAnchored → MoveClaimed → MoveReturned не добавляет записи в shared DuplicateIndex и запрещает retry.

~~~powershell
Invoke-Pester -Path .\Tests\Archive\ARCH3mOriginalPart2PreAllocation.Tests.ps1 -Output Detailed
.\Invoke-CI.ps1
~~~

[Описание, синтаксис новых флагов, безопасность](docs/2.6.5-arch3m-original-part2-preallocation-synthetic.md). Реальный Outlook Move запрещён; existing ARCH3j Prepare не повторять.


### ARCH3l — защищённая граница original MailMover для Part2 (только синтетика)

Операторский ARCH3k real `Plan` и `Audit` PASS: исходное письмо, оригинальный full witness, 500 записей `DuplicateIndex`, Year2020/Part2 подтверждены; общий `Move-OPAItemsWithLimit` опасен из-за выбора существующей Part1 и индексной синхронизации до перезапуска Outlook. **ARCH3l в исходном MailMover** добавляет `-ARCH3lSyntheticPart2Boundary`, доступный только вместе с `-ARCH3dSyntheticBoundary` в изолированной TEMP-фикстуре; запрещает index-heal, проверяет Part2 и целевую папку до fake MoveClaimed и не меняет оригинальное поведение без флага.

```powershell
Invoke-Pester -Path .\Tests\Archive\ARCH3lOriginalPart2SyntheticGate.Tests.ps1 -Output Detailed
.\Invoke-CI.ps1
```

**Только синтетика; реального Move нет, PST/Index не затрагиваются.** [Контракт и ограничения ARCH3l](docs/2.6.5-arch3l-original-part2-synthetic-gate.md).

### ARCH3k — source-backed контроль границы оригинального MailMover (DEV, READ ONLY)

**Реальный ARCH3j прошёл:** original `PrepareIntent` и ORIGINAL `OperationJournal Intent` записаны и независимо проверены, SHA256 сохранены. ARCH3k сверяет их с исходным full witness, тестовым POP3 Inbox, Original Year/Part2 и 500-записным shared DuplicateIndex. Аудитор фиксирует реальные препятствия к прямому вызову стандартного массового `Move-OPAItemsWithLimit`: он может выбрать старую Part1 и записать общий DuplicateIndex до независимого перезапуска Outlook. **Никакой новый writer не включён.**

```powershell
$pin=@{RunId='9d276dc4-a0e6-4e74-891f-81502fafe7db';IntentSha256='f0860d55c5939498094832a8b924dbca9b65532cf53f8234f4aeda97ab631a2b';JournalSha256='a19f113a6454b1d17333c9a53fc22d065876754b9fbab3167087487d0b2b981e'}
.\Invoke-ARCH3k.ps1 -Mode Plan @pin | Format-List
.\Invoke-ARCH3k.ps1 -Mode Audit @pin | Format-List
```

[Полный синтаксис, объяснение ограничений и дальнейшая интеграция](docs/2.6.5-arch3k-original-mover-live-boundary.md). `WriterPermit=False`, `MoveClaimed=False`, `ProductionReady=False`.

### ARCH3j — реальный One-Shot PrepareIntent на тестовом PST (DEV, без Move)

После успешного `ARCH3i1 Review` зафиксирован оригинальный полный semantic witness и неизменяемый файл. ARCH3j строит строго один оригинальный Year/Part маршрут в **свободную** `Archive-2020-02.pst`, проверяет существующую Part1 (271360 байт) и исходный общий DuplicateIndex **только на чтение**. Отсутствие индекса или совпадение исходного EntryID блокирует подготовку. Режим `Prepare` с явным разрешением записывает **только** запечатанный `PrepareIntent` и ORIGINAL OperationJournal `Phase=Intent` до любых будущих PST-изменений; сам `Move()` отсутствует.

```powershell
$run=[guid]::NewGuid().ToString('D')
$pin=@{RunId=$run;SealRunId='3773bcd7-5a07-4c31-8ce5-dfb16ddd30bf';SealSha256='5f5a86b6c1aba8a3d2ee328a36a5632f8edf1e89fdda8e7fd728688fe881b2a4'}
.\Invoke-ARCH3j.ps1 -Mode Plan @pin | Format-List
$audit= .\Invoke-ARCH3j.ps1 -Mode Audit @pin
$audit | Format-List
```

**Если Audit заблокировал исходный DuplicateIndex, не вызывайте Prepare.** [Полный синтаксис ARCH3j, примеры Prepare/Review, ограничения](docs/2.6.5-arch3j-real-oneshot-prepare-intent.md). `WriterPermit=False`, оригинальный MailMover Move и массовые режимы закрыты.

### ARCH3i1 — исправлено чтение Review без даты (DEV)

Реальный ARCH3i Seal успешно создал полный witness RunId 3773bcd7-5a07-4c31-8ce5-dfb16ddd30bf с SHA256 файла 5f5a86b6c1aba8a3d2ee328a36a5632f8edf1e89fdda8e7fd728688fe881b2a4. Отдельный Review падал при передаче NULL в DateTime. ARCH3i1 исправляет публичную передачу параметров и добавляет два end-to-end теста. **Seal не повторять.**

```powershell
.\Invoke-ARCH3i.ps1 -Mode Review `
    -RunId '3773bcd7-5a07-4c31-8ce5-dfb16ddd30bf' `
    -SealSha256 '5f5a86b6c1aba8a3d2ee328a36a5632f8edf1e89fdda8e7fd728688fe881b2a4' | Format-List
```

[Полное описание хотфикса](docs/2.6.5-arch3i1-review-date-binding-fix.md). WriterPermit=False, PST не меняется, Move закрыт.

### ARCH3i — полный оригинальный semantic witness в защищённом файле (DEV)

Оператор подтвердил исходный полный ARCH3h semantic SHA256 **8782b410253f54cc5374661077cdfc9279bcfba12805f0dab42b461320cb999c**. ARCH3i повторно получает полный original ARCH2b witness и сверяет его с этим SHA, затем сохраняет в приватном **LOCALAPPDATA**, через CreateNew/Flush(true), с независимой SHA256-проверкой чтения. **Только evidence JSON, без Move, PST и Index**. Новый GUID RunId обязателен, запись не повторяется; Review не открывает Outlook. [Примеры запуска и все параметры](docs/2.6.5-arch3i-sealed-full-original-witness.md).

### ARCH3h — оригинальный полный semantic witness реального тестового письма (DEV, read-only)

Реальная проверка ARCH3g подтвердила `ExactInboxItemIndependentlyLocated=True`, `AttachmentCount=0`, существующую 2020 Part 1 (271360 байт), точные StoreID SHA256 / Folder EntryID и исходный размер PST (7694763008 байт). ARCH3h закрепляет все эти признаки и повторно открывает оригинал для полного semantic witness — **только чтение, без Move и без изменений существующего PST**.

[Команды для запуска и полный синтаксис ключей ARCH3h](docs/2.6.5-arch3h-real-original-semantic-witness.md). Подтверждение семантики источника — ещё не независимая пострестартовая сверка назначения. `Archive/Resume/Auto` остаются закрытыми.

### ARCH3g — существующий Archive-2020.pst обнаружен: защищённый Plan/Audit (DEV)

**ARCH3f операторская приёмка PASS:** для `info@stios.ru.pst` подтверждены `ProfileName=Outlook`, `Pop3ScopeApproved=True`, `Items.Count=26726`, 10 старых писем за 2020 год. При следующей проверке оператор подтвердил, что `Archive-2020.pst` **уже существует**. ARCH3g не перемещает сообщения: он считывает оригинальные годовые части с диска, строго проверяет точный Inbox `EntryID` и фактический счётчик вложений только через открытый Outlook. Предлагаемый путь `Archive-2020-02.pst` — лишь предварительное имя, не разрешение на создание или запись. [Все параметры и команды ARCH3g](docs/2.6.5-arch3g-existing-year-pst-collision-gate.md).

```powershell
$source = 'C:\Users\bogoderov_e\Documents\Файлы Outlook\info@stios.ru.pst'
$id = '00000000E1878292411BC64291BD506DCEFD2A35E4FC3B00'
.\Invoke-ARCH3g.ps1 -Mode Plan -SourcePst $source -SourceEntryId $id -ArchiveYear 2020 | Format-List
$audit = .\Invoke-ARCH3g.ps1 -Mode Audit -SourcePst $source -SourceEntryId $id -ArchiveYear 2020
$audit | Format-List
```

### ARCH3f — реальный тестовый `info@stios.ru.pst`, безопасная инвентаризация (DEV)


**Реальная операторская проверка 13.11.2026:** `Plan` и `Inventory` на тестовом PST завершились без ошибок; исходный Outlook/POP3 scope подтверждён, один непустой eligible Inbox (`Items.Count=26726`), 10 кандидатов за 2020 год, реальный перенос не выполнялся. [Подробная запись приёмки](docs/2.6.5-arch3f-live-operator-acceptance-20261113.md).

**Примеры ARCH3f (Windows PowerShell 5.1, STA):**

```powershell
$source = 'C:\Users\bogoderov_e\Documents\Файлы Outlook\info@stios.ru.pst'
.\Invoke-ARCH3f.ps1 -Mode Plan -SourcePst $source | Format-List
$inventory = .\Invoke-ARCH3f.ps1 -Mode Inventory -SourcePst $source -SamplePerFolder 5 -MaxFolders 64 -OlderThanMonths 0
$inventory.Folders | Format-Table SourceFolderPath,ItemsCount,SentLike -AutoSize
$inventory.YearSampleCounts | Format-Table Year,SampleCount -AutoSize
$inventory.Candidates | Format-Table ArchiveYear,PlannedArchivePart1Pst,PlannedTargetFolderPath -AutoSize
```

**Все ключи `Invoke-ARCH3f.ps1` на текущем шаге:**

| Ключ | Тип / диапазон | Умолчание | Назначение |
| --- | --- | --- | --- |
| `-Mode` | `Plan` / `Inventory` | `Plan` | План без Outlook либо строго read-only инвентаризация реального тестового PST |
| `-SourcePst` | `string`, обязательный | нет | Локальный файл с точным именем `info@stios.ru.pst` |
| `-SamplePerFolder` | `int`, 1–20 | 5 | Верхний предел выборки кандидатов в каждой папке |
| `-MaxFolders` | `int`, 1–128 | 64 | Максимальное число непустых подходящих почтовых папок |
| `-OlderThanMonths` | `int`, 0–120 | 0 | Отбор старых писем, 0 означает без фильтра возраста |
| `-WhatIf` | общий параметр PowerShell | False | Дополнительная защита; оба режима и без неё не пишут PST |
| `-Verbose`, `-Debug`, `-ErrorAction` | общие параметры PowerShell | стандартные | Диагностика и обработка ошибок |



**В ARCH3f используется существующий оператором обозначенный тестовый PST с реальными письмами.** Новый `Invoke-ARCH3f.ps1 -Mode Plan|Inventory` проверяет исходный POP3-аккаунт (оригинальная проверка ARCH2d), перебирает Inbox/Sent/пользовательские папки с оригинальной системой исключений и выбирает ограниченные образцы писем через исходный `ArchiveSelector`. Даты SentOn и существующее именование `Archive-2020.pst`, `Archive-2021.pst` сохраняются. Это пока **только реальная read-only проверка Outlook**: не вызываются `Move`, `AddStoreEx`, запись PST/журналов/индекса; годовая статистика относится к образцу, не ко всем письмам. Реальные пилоты на этом PST разрешены решением оператора, но отдельный одноразовый runtime-path и пострестартовая сверка ещё не готовы. [Инструкции, все параметры и примеры](docs/2.6.5-arch3f-real-test-pst-preflight.md); [разрешение использовать существующий тестовый PST](docs/2.6.5-arch3f-test-pst-authorization.md). `Archive/Resume/Auto` остаются закрытыми.



### ARCH3f — `info@stios.ru.pst` является тестовым источником (решение оператора)

**13.11.2026:** оператор уточнил: файл `C:\Users\bogoderov_e\Documents\Файлы Outlook\info@stios.ru.pst` — **тестовый PST с реальными письмами**. Именно его можно использовать для следующих контролируемых *реальных* ARCH3f-пилотов (Inbox / Sent / вложенные папки / разные годы), не требуя обязательно нового одноразового PST. При необходимости оператор способен повторно скачать почту по IMAP; однако это не гарантия восстановления локальных POP3-only писем, отправленных, пользовательских папок и метаданных. **Использование источника разрешено после runtime-gates; массовый `Archive/Resume/Auto`, повтор неопределённого `Move`, удаление PST и журнальных доказательств этим решением не разрешены.** Предпочтительна закрытая резервная копия PST перед новым пилотом. Подробные условия и переопределение ARCH3f: [классификация тестового PST](docs/2.6.5-arch3f-test-pst-authorization.md).


### ARCH3e — исходный ArchiveVerifier и DuplicateIndex, запись только после проверки (DEV)

[ARCH3e: original verifier → Reconciled → DuplicateIndex, только synthetic](docs/2.6.5-arch3e-original-verifier-index-gate.md). `Core/Archive/ARCH3ePostRestartIndexGate.ps1` связывает внешне закреплённый `MoveReturned` из исходного `MailMover` с настоящим `Test-OPAArchiveMoves -RequireSemanticWitness` и полным original ARCH2b Body/HTML/attachments. На изолированной тестовой папке нужен source-zero/archive-one; затем через **оригинальные** `Write-OPAOperationJournalEvent -Phase Reconciled` и `Add-OPADuplicateEntry` с принудительным fsync/readback коммитится только фиктивный индекс в TEMP. Нет настоящего Outlook, PST или independent live restart; user CLI `Invoke-ARCH3e.ps1 -Mode Plan|Audit` полностью read-only. `Archive/Resume/Auto` по-прежнему закрыты. Следующий шаг — отдельный disposable PST с реальным Outlook restart для новых интеграционных сочетаний, затем проверка 90 ГБ.


### ARCH3d — protected boundary hooks прямо в существующем MailMover (DEV)

[ARCH3d: оригинальный mover, фиктивный COM, неизменяемый PrepareIntent и Stop-before-index](docs/2.6.5-arch3d-original-mover-boundary-hooks.md). Внутри исходного `Move-OPAItemsWithLimit` появились protected hooks: `PrepareIntent` до вызова `Get-OPAArchiveDestination`, привязка возвращённого оригинальным кодом годового PST/части и folder, полный старый ARCH2b source witness, синтетическая durable заявка до оригинального `MailItem.Move`, квитанция после возврата, остановка ДО записи в `DuplicateIndex`, поскольку независимая сверка после перезапуска Outlook ещё не интегрирована. В Pester оригинальная функция проходит этот путь с фиктивными COM-объектами и подменёнными небезопасными зависимостями. `-ARCH3dSyntheticBoundary` допускает только синтетический отсутствующий POP3 PST внутри `$env:TEMP\ARCH3D-SYNTHETIC-...` и fake StoreID; реальный Outlook/PST и `Resume` отвергаются. Для оператора есть только read-only `Invoke-ARCH3d.ps1 -Mode Plan|Audit`. Старый `Archive/Resume/Auto` остаётся заблокированным. Исправлен шум `Set-Alias` в ARCH3c WhatIf при загрузке модуля.


### ARCH3c — синтетические защищённые файловые квитанции с оригинальным OperationJournal (DEV)

[ARCH3c: durable SHA-цепочка и исходный журнал](docs/2.6.5-arch3c-durable-original-operation-journal.md). В отдельной папке `ARCH3C-SYNTHETIC-...` внутри OS TEMP создаются семь одноразовых JSON-фаз (`FileMode.CreateNew`, `Flush(true)`) и финальная внешне закрепляемая SHA256 печать, которая также включает SHA256 **оригинального** `OperationJournal.ps1`. Используются оригинальные `Write-OPAOperationJournalEvent`/`Read-OPAOperationJournal`/`Resolve-OPAOperationRecovery`. Проверяются обрыв после заявки Move, подмена квитанций и повреждение хвоста журнала, всегда без replay и production-разрешения. `Invoke-ARCH3c.ps1` Plan/SyntheticWrite/Evidence. **Только синтетика: реальные PST, legacy `MailMover`, транзакция и `DuplicateIndex` не изменяются; WriterPermit=False, Archive/Resume/Auto блокированы.** Следующий этап — реальная интеграция проверяемых связей в исходный двигательный путь с изолированными тестами.


### ARCH3b — контракт операции поверх существующего MailMover (read-only DEV)

[ARCH3b: контракт исходного кандидата, года/PST и безопасной операции](docs/2.6.5-arch3b-original-mover-contract.md). Новый `Core/Archive/ARCH3bOriginalMoverContract.ps1` не заменяет архиватор и не открывает PST. Он формирует устойчивый SHA256 `OperationId` из исходного `ArchiveSelector`, исходного StoreID/EntryID, года/part и путей, вычисляемых **уже существующими** `Get-OPAArchivePartPath` и `Get-OPAArchiveTargetPath`. Чистая модель фаз требует durable `PrepareIntent` **до** создания PST, source witness до `MoveClaimed`, независимую пострестартовую семантическую проверку до записи индекса; неопределённый COM результат не разрешает retry. `Invoke-ARCH3b.ps1 -Mode Plan|SyntheticPreview|SyntheticCrashReview` — только чтение и синтетика. Основной `MailMover` и `Archive/Resume/Auto` пока не включены.


### ARCH3a — продолжаем существующий архиватор, а не создаём новый (DEV)

**[ADR ARCH3-001](docs/ADR-ARCH3-001-reuse-existing-archiver.md)** фиксирует обязательное архитектурное решение: сохранить существующий `OutlookPOP3Archive.ps1` и уже написанные `ArchiveGrouping` (Year/YearQuarter/YearMonth), `ArchivePlanner` (рекурсивные POP3 Inbox/Sent/пользовательские папки), `SystemFolders` (Outbox исключён), `MailMover` (годовые PST/лимиты/rollover), `ArchiveTransaction`, `OperationJournal`, `DuplicateIndex`, `ArchiveVerifier`. Проверенные ARCH2d5 claims, SHA-квитанции и независимую сверку **интегрировать в один исходный движок**, не писать третий архиватор. Уже реализованное семантическое сравнение в legacy `ArchiveVerifier` при `-RequireSemanticWitness` сохраняется; необходимо усилить сквозной приёмкой после перезапуска и безопасной работой с прерываниями.

[ARCH3a read-only аудит и пример маршрутизации](docs/2.6.5-arch3a-existing-pipeline-audit.md): `Invoke-ARCH3a.ps1 -Mode Plan`, `-Mode Audit`, `-Mode RoutingExamples -SourcePst <path>`. Ни один режим не открывает PST, не вызывает COM Move и не изменяет журналы. Массовый Archive/Resume/Auto и production permit по-прежнему закрыты.


### ARCH2d5 — проверяемая реальная партия из 100 писем, SHA-256 цепочка (DEV)

После успешного реального ARCH2d4 `10/10` — [операторский протокол ARCH2d5](docs/2.6.5-arch2d5-real-batch100.md). `Invoke-ARCH2d5.ps1` поддерживает Plan/Inventory/Prepare/MoveBatch/Evidence/Reconcile для **ровно 100 настоящих** писем существующего POP3 Inbox в **новый** PST назначения. Для каждого исходного письма заранее сохраняются SHA256 Body/HTML/получателей/состояния/байтов вложений, затем второй полный read-only preflight; перед каждым реальным COM Move — immutable force-flushed claim. SHA256 квитанции включается в следующую заявку; каждые десять писем завершаются checkpoint, затем создаётся финальная печать, чей **SHA256 оператор сохраняет независимо от PST** и передаёт для Reconcile. При любом сбое — STOP без повторного Move/Resume. `Evidence` читает лишь журналы; `Reconcile` проверяет архив после реального перезапуска Outlook. Старые ARCH2c4a/ARCH2d PST/заявки не изменяются. Массовый Archive/Resume/Auto остаётся заблокированным.


### ARCH2d4 — независимая read-only экспертиза завершённых и частичных партий (DEV)

После реального ARCH2d `10/10` добавлен [ARCH2d4 диагностический протокол](docs/2.6.5-arch2d4-readonly-forensics.md): `Invoke-ARCH2d4.ps1 -Mode Plan/Evidence/LiveAudit`. `Evidence` сверяет операторские SHA256 исходного manifest и batch claim, а также все десять индивидуальных заявок/квитанций, их SHA-связи, порядок и идентификаторы без Outlook. `LiveAudit` только читает уже подключённые PST через существующий Outlook и повторно сравнивает оригинальные Body, HTML, получателей, статус и SHA256 фактических байтов поддерживаемых вложений (кратковременные защищённые TEMP-копии). **Без** COM Move, Delete, Save, Copy, AddStoreEx и записи прежних доказательств. Неполные и повреждённые квитанции требуют ручной проверки; отдельные квитанции старого ARCH2d не имеют внешних исторических SHA pin, поэтому проверяется только их текущая внутренняя согласованность. Возобновление/повтор запрещены; массовые Archive/Resume/Auto остаются закрыты.


### ARCH2d3 — синтетические аварийные сценарии, без Outlook (DEV)

После реального ARCH2d `10/10` (RunId `23ee0a5b-4780-45a2-9ef6-e12992b418f4`) добавлен [ARCH2d3 тестовый протокол](docs/2.6.5-arch2d3-fault-injection.md): 57 сценариев (19 отказов × письма 1, 5, 10) с реальными force-flushed `CreateNew` журналами **только в отдельном синтетическом scratch-каталоге**, фальшивыми COM состояниями и обязательным `AutomaticRetryAllowed=False`. Проверяются обрывы до и после COM, частичные журналы, неоднозначность исхода, несоответствия семантических SHA-256. Основной ARCH2d и сохранённая фактическая партия не запускаются повторно; никаких новых реальных Move/PST в CI. `Invoke-ARCH2d3.ps1 -Mode Plan` только читает; для локального моделирования `-Mode Simulate -SandboxRoot <existing scratch>`. ARCH2d4 — будущая независимая классификация аварийных исходов; до неё 100-письменный production-тест не разрешён.


### ARCH2d — ограниченная партия из 10 реальных POP3 писем (DEV)

[Операторский протокол ARCH2d](docs/2.6.5-arch2d-bounded-real-batch10.md). Новый `Invoke-ARCH2d.ps1` выбирает строго 10 реальных писем `info@stios.ru.pst\Входящие`, сохраняет исходный SHA256 Body/HTML/Recipients/State/байтов вложений, создаёт один новый **целевой архивный** PST, фиксирует глобальный batch claim и отдельный force-flushed claim **до каждого** реального `MailItem.Move()`. `MoveBatch` запускается ровно один раз; при любой ошибке останавливается без retry, весь результат независимо проверяется после перезапуска Outlook. Успешный ARCH2c4a RunId и его файлы не используются и не изменяются. Основные режимы `Archive/Resume/Auto` запрещены. CI не означает готовности к 90 ГБ.


### ARCH2c4a — hotfix загрузки зависимостей

Исправлена обнаруженная при реальном `Prepare` ошибка `Get-OPAInternetMessageId is not recognized`. Операторский `Invoke-ARCH2c4.ps1` теперь загружает исходные `Core/Runtime/ComManager.ps1` и `Core/Archive/ArchiveSelector.ps1` *до* `ARCH2bSemanticWitness.ps1`. Добавлена интеграционная регрессия, вызывающая реальный исходный семантический witness с эмуляцией существующего Unicode-письма и вложения. При ранее наблюдавшемся исключении код завершался **до** создания PST, намерения и Move: RunId `18585296-c1f6-4859-97d1-1f9d272b9e07` можно сохранить после read-only проверки отсутствия артефактов. Основной Archive/Resume/Auto закрыт. См. [runbook ARCH2c4](docs/2.6.5-arch2c4-real-pop3-one-shot.md).


## ARCH2c4 — один реальный перенос из POP3 Inbox (строго DEV)

[Пошаговый операторский протокол ARCH2c4](docs/2.6.5-arch2c4-real-pop3-one-shot.md). В отличие от ARCH2c3, источник — существующий `info@stios.ru.pst` и выбранное реальное письмо. Предыдущие удалённые BW4k test PST не требуются. Новый отдельный PST создаётся только **как архив результата**, с неизменяемой заявкой, свежим SHA-256 Body/HTML/Recipients/вложений и единственным разрешённым `MailItem.Move()`. После перезапуска Outlook — только независимая read-only сверка. Есть глобальная заявка, запрещающая вторую попытку даже с новым RunId. Основной `Archive/Resume/Auto` по-прежнему закрыт. Поддержка этого одноразового эксперимента не означает готовность 90 ГБ архивации.


## ARCH2c3 — реальный Outlook COM: одноразовый PST, только чтение

Подготовлен [операторский протокол ARCH2c3](docs/2.6.5-arch2c3-disposable-com-probe.md): `Plan` без Outlook, `Inventory` уже смонтированного изолированного PST, `Probe` одного синтетического by-value вложения через реальный `Attachment.SaveAsFile` в приватном TEMP (ARCH2c2) с независимой SHA-256 проверкой, и `PostRestartProbe` после реального перезапуска Outlook. Нет подключения/создания PST, MailItem.Copy/Move/Delete/Save и удаления источника. **CI не имеет Outlook и не выполняет реальный COM**: DEV, целевые 3804 теста/128 контейнеров. `Archive`, `Resume`, `Auto` запрещены ARCH2a до отдельной приёмки.


## ARCH2c2 — защищённые временные файлы и эксклюзивная lease (DEV)

[ARCH2c2 runbook](docs/2.6.5-arch2c2-private-acl-lease.md). Основной witness вложений использует каталог с приватным Windows DACL, созданным атомарно, и временную `.opa-lease` с `FileShare.None`. При обычном завершении каталог очищается **без рекурсии**; для аварийных остатков существует только read-only инвентаризация с `LeaseState`, не автоматическое удаление. Это подэтап ARCH2c с синтетическими проверками (цель: 3778 тестов/127 контейнеров). Нет реального Outlook/PST CI, нет разрешения на production. `Archive`, `Resume`, `Auto` остаются заблокированы защитой ARCH2a.


## ARCH2c1 — временные копии вложений изолированы (DEV / NO WRITER)

Новый подэтап ARCH2c1: [runbook](docs/2.6.5-arch2c1-temp-isolation.md). Изменён реальный `Core/Archive/ARCH2bSemanticWitness.ps1`: каждая проверка содержимого вложений использует собственный GUID workspace в TEMP, при обычных исключениях удаляет копии и **нерекурсивно** удаляет пустой workspace. Добавлена read-only инвентаризация workspace, которые могли остаться после аварии; автоматического удаления чужих/активных/непроверенных каталогов нет. Реальный Outlook COM и crash/restart еще не сертифицированы. `Archive`, `Resume`, `Auto` остаются закрыты защитой ARCH2a, включая `-WhatIf`.


## ARCH2b — встроенная в основной архиватор проверка содержимого (DEV)

**Текущая линия 2.6.5-ARCH2b:** [полный runbook](docs/2.6.5-arch2b-semantic-verifier.md). Теперь оригинальный `MailItem` получает pre-Move свидетельство (Subject, адреса/Recipients, Body/HTMLBody, даты, UnRead и SHA256 байтов вложений), которое записывается в `Move Started` до COM. `ArchiveVerifier.ps1` независимо сверяет целевой PST с исходным witness, а `MailItem.Size` хранится только диагностически. Это **встраивание ранее проверенного BW4j/BW4k подхода**, не новая MAPI-форензика. Неподдерживаемые вложения и отсутствие оригинальных хешей блокируют проверку.

**ВНИМАНИЕ:** `Archive`, `Resume`, `Auto` в этом DEV-билде всё ещё **заблокированы** защитой ARCH2a; не отключать guard и не запускать на 90 ГБ до живого disposable PST acceptance. `Attachment.SaveAsFile` использует временный файл для чтения бинарных байтов; авария может оставить временную копию вложения. Следующий шаг ARCH2c — контролируемый полный интеграционный тест, cleanup и recovery.



## ARCH2a — защита основного Move/Resume от неоднозначного COM-исхода

**Новый DEV-билд 2.6.5-ARCH2a:** [описание и ограничения](docs/2.6.5-arch2a-move-outcome-fence.md). Это реальное изменение основного `MailMover.ps1`: завершение batch при исключении `MailItem.Move()`, надёжная запись `Move Started` до COM, `Move Indeterminate` вместо `Skipped`, отказ от `Resume` по неполному/неоднозначному original journal. До интеграции полного семантического verifier в ARCH2b режимы **`-Mode Archive`, `-Mode Resume`, `-Mode Auto` заблокированы на входе**, включая `-WhatIf`. Existing `Analyze` / `Plan` остаются доступны. Это **не production RC** и **не разрешение архивировать 90 ГБ**. Не удалять этот guard ради обхода.

Восстановление контекста проекта: [PROJECT-HANDOFF-ARCH1](docs/PROJECT-HANDOFF-ARCH1.md), [ADR COM boundary](docs/ADR-ARCH1-OUTLOOK-COM-BOUNDARY.md), [DELIVERY-ROADMAP](docs/DELIVERY-ROADMAP.md). Никакого нового BW4k7v2a9 из-за необъяснённого `MailItem.Size` или `PR_MESSAGE_FLAGS`.



## Обязательное направление после BW4k7v2a8: ARCH1, не продолжение MAPI форензики

**ПЕРЕД СЛЕДУЮЩИМ БИЛДОМ:** читать [постоянный handoff](docs/PROJECT-HANDOFF-ARCH1.md), [ADR COM boundary и stop-rule](docs/ADR-ARCH1-OUTLOOK-COM-BOUNDARY.md), [roadmap до RC](docs/DELIVERY-ROADMAP.md) и [фактический аудит основного кода](docs/ARCH1-IMPLEMENTATION-AUDIT.md). При потере контекста **не возвращаться к новым BW4k7v2a9 и исследованию Size/FLAGS без конкретной потери пользовательских данных**. Функциональный следующий этап — ARCH2: отладка основного `MailMover.ps1`, исключение неоднозначного silent skip и интеграция уже имеющихся семантических проверок в `ArchiveVerifier.ps1`.

**Важно:** по существующему коду есть прямой режим `-Mode Archive`, который вызывает `MailItem.Move()` и может менять письма даже при `RELEASE.Integration.ArchiveWorkerEnabled=false`. ARCH1 только читает код, не разрешает production. Это **отдельная внешняя DEV-сборка 2.6.5-ARCH1**, но внутренний `Core/Version.ps1` / `RELEASE.Build=2.6.3-PREVIEW1` пока сохраняется ради совместимости существующих тестов; синхронизация внутреннего build — отдельная задача перед RC.

**Read-only аудит:**
~~~powershell
.\Core\Diagnostics\Invoke-OPA265ARCH1DeliveryReadinessAudit.ps1 -Mode Plan | Format-List
$arch1 = .\Core\Diagnostics\Invoke-OPA265ARCH1DeliveryReadinessAudit.ps1 -Mode Audit
$arch1.Readiness | Format-List *
$arch1.Readiness.AuditRows | Format-Table -AutoSize
~~~



Application: `0.9.4-rc1-build2.6.3-PREVIEW1`. Target: Windows PowerShell 5.1, Outlook 2016/2019.

**Status:** 2.6.3-PREVIEW1 development candidate: read-only interrupted Move reconciliation; CI pending. Production `Archive`, `Resume`, `Plan` and `Auto` still use the existing FIX13b Outlook COM code. Mail movement is **not delegated** to a worker. Keep FIX13b as the tested archiving baseline.

**New diagnostic BW4k7v2a1 (existing Outlook test profile):** For a one-item pilot without a second Outlook profile, see [existing-profile runbook](docs/2.6.5-bw4k7v2a1-existing-profile-pilot.md). The script attaches one new Unicode disposable PST to the existing `Outlook` POP3 profile and creates one item only in an explicitly identified folder. Requires exact approval; no old PST writes, no Move/Send/Delete, no production worker.

**NEW BW4k7v2a2 read-only forensic diagnostic:** The real BW4k7v2a1 test returned a post-save target-identity mismatch for suite `2c15cb7c-4c09-4bcf-bca1-9fec458af3a5`; this does not identify the original predicate or prove a wrong PST. Do not retry its CreatePilot. [Read-only forensic runbook](docs/2.6.5-bw4k7v2a2-failed-pilot-readonly-forensics.md) reads only the named disposable test PST folder and original intent, never saves, mounts or moves mail.

**NEW BW4k7v2a3 read-only Drafts forensic:** The previous BW4k7v2a2 real Outlook test proved zero messages in the expected disposable test PST folder, while the first MailItem.Save had returned without error. [Exact-subject existing-Store Drafts runbook](docs/2.6.5-bw4k7v2a3-drafts-location-readonly.md) searches only the failed SuiteId synthetic Subject in currently mounted store-specific Drafts folders; it never writes, mounts, retries or scans unrelated mail content.

**BW4k7v2a4 DEV (single synthetic one-shot Move experiment):** After the prior BW4k7v2a3 read-only diagnosis found the original test letter in default Drafts, this new [two-consent one-shot Move runbook](docs/2.6.5-bw4k7v2a4-one-shot-move.md) creates a **new** GUID-scoped disposable PST and **one new synthetic default Draft** (which can sync to IMAP), records a SHA256-sealed original content witness, then requires a separate explicit approval and writes a durable claim **before one** MailItem.Move. Old test fixture and original POP3 mail never selected; no retries; production Archive/Resume/Auto still disabled.

**NEW BW4k7v2a5 read-only failed CreatePilot count forensics:** Operator BW4k7v2a4 `CreatePilot` failed after an actual MailItem.Save and verified parent StoreID/FolderID, inside combined `source.Count == 1 && target.Count == 0` assertion. The original SuiteId `7451b8f5-6404-4496-ae7b-5b1cdfb9063a` is quarantined; [new original-suite numeric Restrict-vs-manual count diagnostic](docs/2.6.5-bw4k7v2a5-failed-createpilot-count-readonly.md) performs only read-only, bounded direct Subject enumeration of existing default Drafts and exact disposable PST test folder. No original attempts or messages replayed, created, moved, or deleted.

**BW4k7v2a6 read-only semantic Body investigation:** The live BW4k7v2a5 operator output conclusively found the original new synthetic Draft with correct source and destination cardinalities but `BodyMatchesExpected=False`. New [pinned original-suite read-only Body integrity forensic](docs/2.6.5-bw4k7v2a6-body-integrity-readonly.md) compares deterministic expected Body with SHA-256, UTF-8 byte lengths, CR/LF patterns and two MAPI readbacks. It never prints observed Body or signatures, never writes Outlook or moves any mail. Any Body mismatch remains a SEM-001 blocker, not a move waiver.

**BW4k7v2a7 DEV new one-time synthetic Outlook Move:** The real BW4k7v2a6 result found an exact 82-byte source template prefix plus a 3-character whitespace suffix after `MailItem.Save()`, with stable twice-read actual Body SHA256. [New isolated one-shot runbook](docs/2.6.5-bw4k7v2a7-postsave-synthetic-baseline.md) captures the actual post-Save Body as immutable pre-Move witness via EntryID (not immediate Items.Restrict), allows only narrow known three-character synthetic fixture suffix, and independently checks source-one/target-zero before separate operator-approved Move. Old Suites preserved; SEM-001 not waived; production remains disabled.

**BW4k7v2a8 original one-shot MAPI attachment forensics:** Actual operator BW4k7v2a7 cross-store `MailItem.Move()` from new test Drafts to disposable PST succeeded and independently reconciled after Outlook restart (source 0, destination 1, full tested semantic content SHA preserved). **PR_MESSAGE_FLAGS 9 → 25** (only `MSGFLAG_HASATTACH` bit 0x10 changed), **MailItem.Size 1952 → 2076** (+124 bytes), so SEM-001 remains blocked. [New read-only original-fixture diagnostic](docs/2.6.5-bw4k7v2a8-readonly-attachment-attribution.md) pins original manifest/claim/return SHA hashes and destination EntryID, checks `PR_HASATTACH`, actual `Attachments.Count`, optional hidden/method flags and `PR_MESSAGE_SIZE` without exposing attachment names, file bytes or email bodies. No Move/retry, no PST write, no source attachment inventory invention, no production worker.

## Purpose and safety rules

- Archive old messages from **POP3** PST stores only; IMAP accounts are never archived.
- `Sent Items` and recursively nested user mail folders are included; Sent-like folders use `SentOn` when available. Deleted, Drafts, Junk subtrees are excluded by default; **Outbox is always excluded**.
- Selection defaults to 12 months; `-OlderThanMonths 0` requires `-IgnoreAge` for Plan/Archive/Auto.
- Archive PSTs rotate by year and part (`Archive-YYYY.pst`, `Archive-YYYY-02.pst`, etc.) with `MaxArchivePstSizeGB` and `SafetyMarginGB`.
- Every move is journaled; Resume uses the persisted plan and independent Outlook COM verification to avoid unverified duplicate moves. Safe mode strengthens journal flush durability.
- Auto uses high/target watermark plus a durable, per-source verified logical-progress ledger (`*.auto-storage.state`). Compact is **advisory only**, never executed automatically.
- Never delete transaction checkpoints, step journals, duplicate indexes or Auto progress state to clear an error.

## Common commands

```powershell
.\Invoke-CI.ps1
.\OutlookPOP3Archive.ps1 -Mode Analyze -ProfileName 'Outlook'
.\OutlookPOP3Archive.ps1 -Mode Plan -ProfileName 'Outlook' -Limit 50
.\OutlookPOP3Archive.ps1 -Mode Auto -ProfileName 'Outlook' -WhatIf
.\OutlookPOP3Archive.ps1 -Mode Archive -ProfileName 'Outlook' -Limit 50 -DurabilityMode Safe
.\OutlookPOP3Archive.ps1 -Mode Resume -ProfileName 'Outlook' -Transaction '<TransactionId>'
```

## Worker 2.6.3 (diagnostic only)

```powershell
.\Invoke-OPAWorkerSelfTest.ps1
.\Invoke-OPAWorkerSelfTest.ps1 -IncludeOutlookProbe -TimeoutSeconds 30
```

`Invoke-OPAWorkerControlledOperation` provides an outcome with `Status` (`Succeeded`, `Failed` or `Indeterminate`), `FailureKind`, `WorkerProcessId`, `RequestId`, deadline and duration. Timeout, crash and invalid response are **Indeterminate** and always require reconciliation before any future mutation retry. It never automatically retries; worker operations remain `Ping`, `Echo`, `Fail`, `Crash`, `Delay`, and opt-in read-only `ProbeOutlook`.

**Important:** A worker kill cannot prove a COM side effect did not finish. A future worker-driven `MailItem.Move` needs durable intent, independent source/destination reconciliation, and explicit safety gates before production use. Outlook.exe is not killed by this worker host.

See `docs/TESTING.md`, `docs/ARCHITECTURE.md`, `docs/RECOVERY.md`, `docs/CONFIGURATION.md`, `docs/OPERATION-JOURNAL.md` and `docs/RELEASING.md`.

## 2.6.2 Durable Operation Journal preview

An optional diagnostic-only API `Core/Worker/WorkerOperationJournal.ps1` writes a flushed `Intent` before dispatching the STA Worker and a second durable event after a confirmed outcome. Replay refuses automatic retry after an indeterminate worker result, missing completion, corrupted journal or truncated tail. It does not route real mail moves, and a worker success is not evidence that `MailItem.Move()` occurred.

Before publishing a release package, Windows PowerShell 5.1 must pass `Invoke-CI.ps1 -ExpectedBuild '2.6.3-PREVIEW1'` including PSScriptAnalyzer/Pester. Produce only the OutlookPOP3Archive project ZIP using `New-OPABuildPackage.ps1` after that check; `docs/RELEASING.md` contains the checklist.

## 2.6.3 read-only interrupted Move evidence

`Core/Archive/MoveReconciliation.ps1` scans caller-selected, already mounted POP3 source and destination folders, verifies identities against the durable MailMove Intent, and classifies source-only, destination candidate, both present, missing, ambiguous and incomplete states. Even a unique destination fingerprint is **not proof** of a completed Move. The API never moves mail, writes journal completion, or enables automatic retry; it is not wired into the existing FIX13b production Resume/Auto path. See `docs/2.6.3-interrupted-move.md`.

## Live COM integration test (disposable PSTs)

`Core/Diagnostics/Invoke-OPA263LivePstTest.ps1` creates two **new temporary PSTs** and runs controlled copy/move diagnostics on a message cloned from the specified **test-only** donor PST. The donor's original message is never moved/deleted, but Outlook Copy temporarily writes a duplicate to its folder (if interrupted that duplicate may remain). The script is opt-in with `-Execute` and leaves its journal/PST evidence intact. The new reconciliation module still never issues a retry. Details: `docs/2.6.3-interrupted-move.md`.

## 2.6.3 independent process restart verification

The opt-in live COM harness leaves an unresolved Intent and both temporary PSTs mounted. To check restart replay with a **fresh PowerShell process**, run `Core/Diagnostics/Test-OPA263RestartReadOnly.ps1` against the specific generated `*.operations.jsonl` file. The script attaches to already running Outlook, locates stores by persisted StoreID/PST path, resolves existing folders and independently classifies their contents. It never writes to a PST, attaches a new store, changes the journal, retries a Move, or marks a transaction completed. See `docs/TESTING.md`.

### 2.6.4-LIVE5 (test-only independent crash journal review)

Read-only synthetic-only LIVE4 run reconciliation: see [LIVE5 runbook](docs/2.6.4-live5-independent-reconciliation.md). No automatic recovery, Worker production activation, or journal completion. Windows PS5.1 CI 583/39 pending.

### 2.6.4-LIVE6 (opt-in synthetic-only journal resolution)

See [LIVE6 runbook](docs/2.6.4-live6-controlled-journal-resolution.md). Only explicit pinned, independently confirmed post-Move crash evidence allows ONE journal-only Reconciled append. Otherwise read-only review. No MailItem.Move, production Worker enablement, or automatic retry. Windows PS5.1 CI 614/40 pending.

### 2.6.4-LIVE6a — separate manual size evidence gate

After cross-PST Move, MAPI MailItem.Size can differ from its original source-side value. The LIVE6a [read-only review runbook](docs/2.6.4-live6a-cross-pst-size-review.md) reports both sizes and prohibits any journal write without additional explicit approval and the exact destination byte count. Native Windows CI 631/40 pending; production Worker remains disabled.

### 2.6.5 bounded Worker canary (DEV only)

[Operational runbook](docs/2.6.5-bounded-worker-canary.md). The Archive/Resume CLI now includes a strictly bounded, explicit -WhatIf -WorkerPilot -ConfirmDevWorkerPilot **Ping-only** process isolation canary and stops before any COM/PST/transaction mutation. It does not archive/resume or enable real mail Move through Worker. Default FIX13b production path and worker integration flags remain unchanged. Native Windows CI target: 674 Pester tests in 41 containers.

### 2.6.5-BW2 isolated read-only Outlook probe (DEV)

[Runbook](docs/2.6.5-bw2-synthetic-readonly-probe.md). Explicit -WorkerPilotProbeSynthetic plus existing BW1 strict -WhatIf/consent gates permits a single isolated child Worker to **read only** exact previously-created LIVE3 synthetic source/archive folders and journal/claim identity, including a LIVE6a Reconciled journal. No Move, PST mutation, production archive routing, or automatic retry. Windows CI 718/42 pending.

### 2.6.5-BW2a - fail-closed diagnostic hotfix (DEV)

[Runbook](docs/2.6.5-bw2a-failclosed-diagnostics.md). First real BW2 read-only canary stopped safely but masked the original Worker error. This DEV hotfix surfaces bounded status and COM stage without auto retry, Move, PST changes or production integration. Windows CI target 732/43.

### 2.6.5-BW2b - strict source fingerprint evidence (DEV)

[Diagnostic runbook](docs/2.6.5-bw2b-source-fingerprint-evidence.md). After BW2a confirmed a real Outlook source MailItem fingerprint mismatch, BW2b reports *separately* source EntryID equality (plus exact SHA-256 hashes) and source MailItem.Size compared with durable Intent. Strict fail-closed guards remain intact; no size waiver, no automatic retry, Move or production activation. Windows CI 756/44 target.

### 2.6.5-BW2c source size review (DEV)

[Runbook](docs/2.6.5-bw2c-explicit-source-size-consent.md). Explicit, manually pinned *read-only only* acknowledgment of the proven source MailItem.Size drift 1436 to 1808 on the one pre-Move LIVE4 synthetic fixture, preserving strict EntryID/RunId/OperationId/journal checks. Neither automatically retries nor performs Move or journal updates. Native Windows CI target 784/45.

### 2.6.5-BW3 — crash-safe one-shot synthetic Worker (DEV)

[Runbook](docs/2.6.5-bw3-crash-safe-synthetic-one-shot.md). Dedicated **operator-only** synthetic Move controller with filesystem-only -Review, then explicit -Execute/-ConfirmBW3SyntheticMove and operator-pinned journal SHA256. For a **NEW** LIVE3 synthetic fixture only: durable controller dispatch claim before child, durable Worker attempt claim before one Move, no retry and no automatic journal completion. Production Archive/Resume/Auto and FIX13b remain unchanged. Windows PS5.1 CI target 822/46. Real Outlook Move is **not executed or authorized by building this DEV stage**.

### 2.6.5-BW3a — automatic PID assignment hotfix (DEV)

[Runbook](docs/2.6.5-bw3a-reserved-pid-crash.md). The first manually approved BW3 synthetic run stopped after durably recording its dispatch claim but before launching the Worker because controller code attempted to assign read-only PowerShell `$PID`. BW3a uses `$workerProcessId`; adds native Windows AST guards. **Never replay RunId e2399ba1-38e9-48e8-bf43-d39cc1c19edb**. New one-shot test needs a new operator-approved fixture and a separate approval; production remains off. Windows CI target 837/47.

### 2.6.5-BW3b — independent post-Move synthetic evidence audit (DEV, read-only)

[Runbook](docs/2.6.5-bw3b-independent-postmove-audit.md). A dedicated native Windows PowerShell 5.1 -Review-only inspector checks the ONE already successful BW3a synthetic Move: Worker-request correlation, exact durable claims and unchanged Intent journal, archived MailItem EntryID via independent COM lookup, class, parent folder, Subject/InternetMessageId and source=0/archive=1. No Move, store mount, journal write or implicit archive-size consent. Production FIX13b unchanged. Native Windows CI target 880/48.

### 2.6.5-BW3c — Russian PST path hotfix for independent read-only audit

[Runbook](docs/2.6.5-bw3c-unicode-path-fix.md). The first real BW3b audit stopped before COM: native Windows PowerShell 5.1 misread a BOM-less UTF-8 Cyrillic SourcePst literal as ANSI. BW3c replaces it with the EXACT same run-specific pinned Unicode path built from ASCII-only code points and adds 12 regression tests. Native Windows CI target 892/49. No Worker dispatch, MailItem.Move, PST modification or journal write. Production unchanged.

### Обязательное ТЗ по кодировке PowerShell

[Техническое задание — ТЗ-ENC-001](docs/TECHNICAL_SPECIFICATION.md): **весь новый и изменённый PowerShell-код** (`.ps1`, `.psm1`, `.psd1`) должен быть сохранён в **UTF-8 с BOM (EF BB BF)**, включая файлы, содержащие только ASCII. Windows PowerShell 5.1 без BOM может искажать Unicode/кириллицу. Настройка редактора — `.editorconfig`. `Invoke-CI.ps1` проверяет байты **до Pester** и отклоняет новые либо изменённые BOM-less файлы. Для 82 старых неизменённых файлов действует фиксированный переходный SHA-256; журналы JSON/JSONL не перекодировать автоматически. Production FIX13b остаётся без изменений.

### 2.6.5-BW3d - archived synthetic size evidence (DEV, read-only)

[Runbook](docs/2.6.5-bw3d-synthetic-size-readonly-audit.md). The previously confirmed synthetic BW3a Move has +8 bytes archive MAPI size drift (Intent 1436, archived 1444). BW3d reruns independent BW3b proof, reads only the existing archived synthetic MailItem Body/Attachments/MessageClass/size and optional PR_MESSAGE_SIZE, checks original durable artifact SHA256 before/after and outputs diagnostic text hashes. No new Move, size consent, content-byte-equivalence claim or Reconciled; production FIX13b unchanged. Native PS5.1 CI target 942/51 and mandatory UTF-8 BOM source gate.

### 2.6.5-BW3e - exact synthetic archived Body tail audit (DEV, read-only)

[Runbook](docs/2.6.5-bw3e-synthetic-body-tail-readonly-audit.md). The BW3d observed Body UTF8 SHA256 agrees with the fixture baseline text followed by exactly SPACE (32), CR (13), LF (10). BW3e independently rereads only the pinned archived synthetic MailItem and checks the entire Body text, length, final three Unicode code units and UTF8 SHA256. Runs existing BW3d/BW3b read-only identity/claims checks and rehashes all original evidence; raw Body is not printed. The +8-byte archived size drift is NOT automatically explained, approved or reconciled. Mandatory UTF-8 BOM source gate; Windows PS5.1 CI target 980/52. Production FIX13b unchanged.

### 2.6.5-BW3f - manual size decision dossier (DEV, read-only)

[Runbook](docs/2.6.5-bw3f-human-size-decision-dossier.md). For the exact already-confirmed historical synthetic BW3a Move, BW3f reruns BW3e/BW3d/BW3b read-only audits, hashes all six original journal/request/scope/dispatch/attempt/controller files before and after, and emits a **no-consent human review dossier**. Original Intent=1436, archive=1444 (+8 bytes, cause undetermined), Body baseline+SPACE/CR/LF, zero attachments. A passing dossier **does not** approve size drift, establish byte equality or authorize Reconciled. Mandatory UTF-8 BOM; Windows PS5.1 CI target 1030/53; production unchanged.

### 2.6.5-BW3g - one-time separate manual +8 byte acceptance (DEV only)

[Runbook](docs/2.6.5-bw3g-durable-manual-size-acceptance.md). Following explicit operator acceptance for the single historical synthetic RunId, BW3g adds read-only `-Review` and a one-shot explicit `-Record -ExactSizeAcceptance ...` command. Only a NEW standalone UTF-8 JSON consent file is written, via FileMode.CreateNew and forced flush. It pins historical evidence and six original SHA256s but does not modify the unresolved Intent, claims or PST and cannot authorize Reconciled or production. PowerShell code UTF-8 BOM, Windows PS5.1 CI target 1084/54.

### 2.6.5-BW3g1 — PowerShell switch `-Record` collision hotfix (DEV)

The actual BW3g read-only check PASSED. The subsequent explicit one-shot `-Record` attempt STOPPED before disk creation because PowerShell 5.1 treats switch parameter `$Record` and local `$record` as the **same case-insensitive variable**. BW3g1 renames only the object local to `$sizeAcceptanceEntry`. Check whether the exact acceptance JSON path exists using read-only `Test-Path`; never delete a present/partial file or automatically retry. Re-run `-Review` using BW3g1 after CI; new `-Record` requires a new separate operator approval after confirming absence and evidence integrity. Mandatory source BOM; native Windows PS5.1 test gate target 1090/55. Original PST, journal Intent and claims unchanged by hotfix.

### 2.6.5-BW3h — independent read-only seven-evidence chain audit (DEV)

[Runbook](docs/2.6.5-bw3h-independent-chain-readonly-audit.md). BW3h rechecks exact original Intent and six durable claims/fixture files plus separately recorded **single-synthetic +8 byte acceptance JSON** hard-pinned to its user-observed SHA256. It reruns BW3g1 → BW3f → BW3e → BW3d → BW3b read-only Outlook audit and rehashes all seven files before/after. No new approval or journal Reconciled, no Move, file writes or production change. PS5.1 CI target 1142/56; UTF-8 BOM source.

### 2.6.5-BW3i — journal reconciliation preflight READ-ONLY (DEV)

[Runbook](docs/2.6.5-bw3i-journal-reconciliation-readonly-preflight.md). BW3i reruns BW3h (all seven user-verified historical evidence files) and independently reviews original single-Intent journal append safety and existing LIVE6 `-Review` only. It verifies absence of any `live6-resolution.claim`, the journal's pinned bytes, and the exact hypothetical next `Reconciled` sequence 2, but never writes, creates a claim, moves mail or grants journal permission. Historical manual +8-byte size consent is not permission for `Reconciled`. Windows PowerShell 5.1 DEV CI target: 1212 tests / 57 containers. All new PS code UTF-8 with BOM.

### 2.6.5-BW3i1 — legacy LIVE6 cannot certify historical BW3a crash provenance (READ ONLY)

[Runbook](docs/2.6.5-bw3i1-legacy-live6-compatibility-readonly.md). Local BW3i: Pester 1212/57 PASS, actual Outlook `-Review` STOP at old LIVE6 classification. Historical BW3a Worker one-shot was **not** a LIVE4 controlled-crash fixture and lacks the three legacy crash-specific artifacts. BW3i1 strictly checks that mismatch (including the exact failed LIVE6 read-only schema), the seven intact BW3h evidence files and unchanged original Intent; it issues a **blocked executor** compatibility verdict. Never run `LIVE6 -Execute` for BW3a, fabricate crash artifacts, append Reconciled or create a new Move. DEV CI target 1250/58, mandatory UTF-8 BOM.

### BW3j — separate BW3a scoped journal resolution DESIGN (read-only DEV)

[Runbook](docs/2.6.5-bw3j-bw3-scoped-journal-resolution-readonly-design.md). Verified BW3i1 proved legacy LIVE6 inapplicable. BW3j (no LIVE4/LIVE5/LIVE6 calls) rechecks one exact historical synthetic Intent, both currently absent resolution claim slots, all seven original evidence SHA256s and the full read-only BW3h Outlook chain. Outputs ONLY an in-memory design contract: hypothetical Reconciled sequence 2, **no writer, no journal-write permission**, no Move or production. Native Windows PowerShell 5.1 DEV CI target 1301 tests / 59 containers, mandatory UTF-8 BOM.

### BW3k - isolated TEMP-only synthetic journal one-shot crash tests (DEV)

[Runbook](docs/2.6.5-bw3k-sandbox-oneshot-journal-crash-test.md). BW3k creates NEW synthetic journal fixtures strictly under OS TEMP. A durable CreateNew claim fences retries; exclusive journal lock and pinned SHA256 precede append of synthetic Reconciled sequence 2; replay is verified. Crash injection after claim, partial append and after append preserves evidence and blocks retry. No historical BW3a RunId/PST/Intent path is accepted, no Outlook COM, no MailItem.Move, no real journal writer or historical authorization. Native PS5.1 CI target: 1355 tests / 60 containers. New PS sources UTF-8 BOM.

### BW3l — historical BW3a Intent byte-copy Reconciled rehearsal (DEV, ORIGINAL READ ONLY)

[Runbook](docs/2.6.5-bw3l-historical-intent-copy-rehearsal.md). Reruns BW3j independent Outlook review and validates seven durable hashes and pinned one-Intent bytes; constructs a new exact byte-copy in a fresh OS TEMP OPA-BW3l-Copy-{GUID} folder, appends Reconciled only to that COPY using a permanent CreateNew claim, exclusive lock and SHA256 check. Original journal/PST/claims NEVER opened for write; no historical-run writer or permit. Offline regression target 1429 Pester tests / 61 containers on native Windows PowerShell 5.1; UTF-8 BOM.

### BW3m — independent historical journal writer security review (ORIGINAL READ ONLY)

[Runbook](docs/2.6.5-bw3m-historical-writer-security-review.md). BW3m re-runs BW3l/BW3j on exact historical Outlook evidence, then independently reads the NEW TEMP COPY claim, original one-Intent byte prefix, terminal Reconciled and recovery replay. All seven ORIGINAL hashes and one original Intent revalidated before/after. No original journal writer, claim creation, PST write, Move, retry or production. +62 fail-closed PS5.1 tests; expected 1491/62; UTF-8 BOM. -Review writes a NEW isolated TEMP COPY through BW3l only.

### BW4a — Option B historic Intent isolation for future Worker Archive/Resume (DEV)

[Runbook](docs/2.6.5-bw4a-option-b-historical-worker-fence.md). After BW3m local 1491/62 and actual Outlook PASS, Option B preserves the original single historical BW3a Intent. Adds a strictly opt-in -WorkerPilotReviewHistoricalFence (Archive/Resume only) **before COM, Worker dispatch or MailMover** and standalone no-Outlook -Review. Verifies seven historical immutable SHA256s, exact one Intent, absence of resolution claims; blocks historic RunId/OperationId/EntryID/journal identity and shared PST pending BW4b per-item fencing. Unrelated new candidates are NOT authorized by BW4a. No new journal, claim, PST write or production activation. Native PS5.1 CI target 1572/63, 81 new tests; TZ-ENC-001 enforced.

## BW4c DEV read-only Outlook/MAPI per-item review

The opt-in `-WorkerPilotReviewOutlookPerItem` route reads ONE exact synthetic candidate from an already-running Outlook profile using two MAPI lookup paths and verifies historical BW3a evidence before and after. It never mounts a PST or calls Move, and is not externally independent evidence. See [BW4c read-only guide](docs/2.6.5-bw4c-outlook-dual-path-readonly.md). Original historical Intent remains unresolved and quarantined; Worker Archive/Resume/Auto remains disabled.

## BW4d DEV: read-only prior LIVE3/LIVE4 replay fence

Use the explicit `-WorkerPilotReviewHistoryReplay` opt-in route to compare the BW4c exact MailItem readback with the available bounded LOCAL TEMP LIVE3/LIVE4 operation journals. Prior synthetic IDs remain blocked even if the journal is missing. Zero matches is not Move permission; no production Worker or historical writer. See [BW4d guide](docs/2.6.5-bw4d-history-replay-readonly.md).

## BW4d1 Outlook folder ID diagnostics (DEV hotfix)

The same explicit -WorkerPilotReviewHistoryReplay route now compares hexadecimal Outlook EntryIDs and StoreIDs without hex-letter-case false negatives, and distinguishes folder identity failures precisely. It does not fall back to another store or allow a Move. See [BW4d1 guide](docs/2.6.5-bw4d1-folder-id-hotfix.md).

## BW4e read-only fresh synthetic candidate evidence (DEV)

The explicit `-WorkerPilotReviewFreshSynthetic` route re-reads an already selected, NEW disposable synthetic test mail and cross-checks exact prior BW4c InternetMessageId, PR_SEARCH_KEY SHA256 and content-field SHA256, then invokes BW4d replay-history quarantine. It never proves complete history, issues a Move permit, or enables production Worker. See [BW4e guide](docs/2.6.5-bw4e-fresh-synthetic-premoval-readonly.md).

## BW4e1 DEV read-only -Review switch hotfix

The BW4e diagnostic no longer overwrites the case-insensitive `[switch]$Review` parameter with its PSCustomObject BW4d result. Use the same `-WorkerPilotReviewFreshSynthetic` command from BW4e; a previously used LIVE3 item is correctly blocked. See [BW4e1 guide](docs/2.6.5-bw4e1-review-switch-collision-hotfix.md). No journal writes, Worker, retry or Move.

## BW4e2 DEV: targeted read-only MAPI lookup in large POP3 Inbox

For an Inbox larger than 5000 messages, do NOT increase the original full-enumeration limit. The explicit `-WorkerPilotUseTargetedMessageIdReadOnly` switch replaces the second read path with exact `Items.Restrict` on the already observed MAPI InternetMessageId, requires exactly one match and preserves BW4d/BW4e historical no-Move rules. See [BW4e2 procedure](docs/2.6.5-bw4e2-targeted-large-folder-readonly.md). Outlook support must be checked locally; CI alone does not authorize Move.

## BW4f exact disposable test fixture scope (read-only DEV)

The opt-in `-WorkerPilotReviewFreshFixtureScope` route requires exact operator-created test subject/body GUID, no attachments and both BW4e2 Outlook read paths with preserved BW3a and LIVE3/4 evidence. A positive match is **never** a Move permit; production Archive/Resume/Auto Worker remains disabled. See [BW4f procedure](docs/2.6.5-bw4f-exact-fresh-fixture-scope-readonly.md).

## BW4g — DEV-only explicit disposable one-shot cross-PST Move

Separate native PowerShell 5.1 STA script `Core/Diagnostics/Invoke-OPA265BW4gOneShotDisposableMove.ps1` accepts read-only `-Review` and an explicitly approved `-Execute -ConfirmOneShotDisposableMove`. Runs BW4f + BW4e2 + BW4d original historical checks, requires a new empty GUID-named disposable PST/folder and writes a durable no-retry claim before one `MailItem.Move`. Production Archive/Resume/Auto Worker stays disabled. See [BW4g instructions](docs/2.6.5-bw4g-one-shot-disposable-move.md).

## BW4g1 — isolated one-shot disposable Move (BW4f3 merged)

BW4g1 integrates locally verified BW4f3 exact trailing-space test fixture recognition into the isolated BW4g experimental one-shot cross-PST Move controller. `-Review` is read-only. `-Execute -ConfirmOneShotDisposableMove` writes an immutable once-only user claim BEFORE one `MailItem.Move`, with no automatic retry, no historical journal updates or production Worker activation. Use only a NEW empty test PST and the exact operator synthetic GUID. See [BW4g1 usage](docs/2.6.5-bw4g1-merged-one-shot.md).

## BW4h — independent read-only post-Move reconciliation

After one confirmed BW4g1 `MailItem.Move` return, run BW4h to hash and validate the persistent claim, recheck original BW3a Intent and seven evidence files, independently verify zero source and exactly one destination message, and compare pinned identity/fingerprints. Any size/content or SearchKey drift requires manual review; **never retry Move** or modify the original historical journal. See `docs/2.6.5-bw4h-independent-move-reconciliation.md`.

## BW4h1 — diagnostic-only MAPI Size vs content drift

After BW4h confirms zero source/one destination but reports `MoveObservedButMAPIFieldFingerprintDriftNeedsManualReview`, BW4h1 re-runs all read-only historical and claim checks, recomputes exactly the five-field BW4c SHA256, and scans a bounded ±256 observed `MailItem.Size` window to test whether only message size explains the hash mismatch. No Move, no acceptance record or journal writes, and no source byte-equality claim. See `docs/2.6.5-bw4h1-field-drift-readonly.md`.

## BW4h2 — durable before/after field evidence for FUTURE disposable moves

BW4h2 has a separate opt-in SourceReview, one-shot SourceCapture and read-only DestinationCompare. Capture a new disposable fixture **before** any BW4g Move claim: Size, per-field SHA256 for Subject/Sender/Body/ReceivedUtcTicks and overall five-field content SHA256. The write-once file is stored only under per-user AppData, not in source PST or historical journals. After a separately authorized Move, DestinationCompare requires its independently preserved SHA256 pin and exact old BW4g claim and reports content-vs-MAPI-size drift without ever retrying Move. Already-moved BW4g1 TestId cannot be retrospectively captured. See `docs/2.6.5-bw4h2-durable-five-field-evidence.md`.

## BW4i — exact disposable one-fixture controlled Size drift acknowledgment

BW4i never runs MailItem.Move. For existing TestId `841545a1-b5fa-4c69-964a-8c0318981d52`, an explicit read-only `Review` re-runs BW4h2 source-zero/destination-one, individual Subject/Sender/Body/ReceivedTime SHA256 and known exact `8760 → 8798` bytes with pinned pre-Move source and irreversible attempt claim. Only a separately explicit `Accept -ConfirmExactSizeDrift` can create a per-user immutable manual acknowledgment JSON; `Verify` requires independently saved decision SHA256 and re-audits. The acknowledgment is not journal reconciliation, a general Size waiver, byte-for-byte proof or production authorization. See `docs/2.6.5-bw4i-exact-size-drift-acknowledgment.md`.

## BW4j — multi-format synthetic suite (DEV safety foundation)

BW4j adds `NewPlan`, `SourceReview`, `SourceCapture`, `DestinationReview` for five fresh disposable messages including Cyrillic, HTML and 1 KiB / 256 KiB attachments. SHA256 is computed independently for plain body, HTML body and attachment bytes. The suite and each source witness are saved once, never overwritten. The full source-zero/target-one read-only comparison is available after a **separately authorized** move. No automated sending, draft generation, new multi-message one-shot Move controller or crash/resume batch automation is enabled in this build. Original BW3a journal and prior BW4g/BW4i witnesses remain quarantined. See `docs/2.6.5-bw4j-multiformat-suite-readonly.md`.

## BW4j6 — GitHub Actions isolated synthetic engine (experimental)

Checkpoint branch `checkpoint/outlookpop3archive-2.6.5-bw4j-ci-pass-g5e458c92` pins previous BW4j (commit `5e458c921aa3c1aaf9aad5cc4bc124984d788cd5`). This BW4j6 branch adds synthetic-only one-shot move claims, independent SHA256 receipts and five-item summary, crash injection and fail-closed never-retry. Its mandatory matrix runs only on GitHub Actions Windows PS5.1 runner; no Outlook COM or PST accessed. Synthetic +38 Size delta is a hypothesis based on prior two real mails, not empirical evidence for HTML/attachments/large mail. Final real Outlook testing requires a separate gated build after CI and manual confirmation. See `docs/2.6.5-bw4j6-synthetic-ci-rollforward.md`.

## SEM-001 — Outlook-standard logical-message preservation (normative requirement)

**Effective 2026-11-02.** Archive complete Outlook MailItem objects by supported COM/MAPI operations, **not** by byte-identical PST or all-MAPI-property copying. A changed `MailItem.Size`/`PR_MESSAGE_SIZE` is a separate diagnostic signal and cannot alone reject or approve an archive. Completion requires independent source-zero/target-one verification plus content (subject/sender/recipients, plain/HTML, headers, dates/class, important read/status flags) and **attachment bytes SHA-256**. Outgoing POP3 **Sent Items** and user folders must be preserved in yearly archive PSTs with safe size-aware rollover. Never automatically retry `Move` after an attempt claim/crash; keep journal and original witness immutable. Physical shrinking/Compact is independent of successful logical archival.

BW4k7a real `Attachment1K` source size changed **8122 -> 8634 (+512)**, while both live reads verified the exact 1024-byte attachment SHA-256 and all other BW4j witness fields; **no Move, Claim, size waiver or production permit**. BW4k7b adds a read-only semantic integrity policy, **not** a generic waiver or executable archival worker. Requirements: [technical specification](docs/TECHNICAL_SPECIFICATION.md), [SEM-001 normative policy](docs/SEMANTIC-INTEGRITY-POLICY.md), [architecture](docs/ARCHITECTURE.md), [testing](docs/TESTING.md).

## BW4k7c — isolated +512 source-size manual acknowledgment (DEV only)

[Runbook](docs/2.6.5-bw4k7c-exact-source-size-decision.md). Adds strict `Review` / explicit-once `Accept` / independent `Verify` for the already documented original `Attachment1K` source `8122 -> 8634` (+512 bytes). Requires immutable original five-source witnesses and all three past Move Claims, verifies full existing BW4k7b source semantic evidence twice before optional separate UTF-8 BOM CreateNew / Flush(true) SHA256 decision record. `-WhatIf` makes no decision write. **No source witness reset, journal writer, global size waiver, MailItem.Move, auto-retry, or production enablement.**

## BW4k7d — read-only recipient/flags evidence

[Runbook](docs/2.6.5-bw4k7d-recipients-flags-readonly.md). Exact previously accepted Attachment1K decision SHA `29c0c00ed73afe8b154888d335dbed24935d41fdd8cebcc82fd02dcf4afb22b6` verified before/after. Outlook recipients and significant user state hashed via two read-only witnesses, never Move, Capture, journal write, existing decision rewrite, or production.

## BW4k7e — immutable semantic source snapshot (DEV)

[Runbook](docs/2.6.5-bw4k7e-immutable-semantic-source.md). Adds new separate original recipient and user-state SHA256 snapshot only, pinned to verified BW4k7c size decision and BW4k7d two Outlook source reads. `Review` and `Verify` only read; explicit operator-once `Capture` writes BOM JSON CreateNew/Flush(true), never modifies existing original source witnesses/Claim/journals or executes Move. No production enablement.

## BW4k7f — pre-existing empty target PST read-only gate

[Runbook](docs/2.6.5-bw4k7f-empty-target-no-move.md): exact original Attachment1K source-one/target-zero, two independent BW4k7e immutable source snapshot verifications and existing uniquely mounted empty disposable PST/folder. No target creation/mount, no claim or MailItem.Move, no retry or production. Verified semantic snapshot SHA-256 `fa6fbc343a16c0d19a9fa369b0bcb595d40647fbd8e9a6c9b66ea4851761e4ac`.

## BW4k7g — test-only Attachment1K one-shot Move and independent post-Move audit

[Runbook](docs/2.6.5-bw4k7g-one-shot-attachment-move.md). Re-verifies BW4k7f and exact immutable BW4k7c (+512) and BW4k7e (recipients/state) source evidence. `Review` and `Execute -WhatIf` are read-only; only an independently and explicitly operator-approved `Execute` may durably create one irreversible SHA-256 Claim in the existing BW4k1 claim location, then invoke exactly one Outlook MailItem.Move. Never retry an attempted Move. Separate independent read-only postmove source-zero/destination-one, To/Cc/Bcc/user-state/body/attachment SHA audit. Not production-ready.

## BW4k7h — read-only post-Move raw MAPI flags vs Outlook user-state attribution

[Runbook](docs/2.6.5-bw4k7h-postmove-state-attribution.md): user-reported BW4k7g real disposable Attachment1K postmove audit has source=0/destination=1; complete body, recipient and attachment SHA match but **FullUserStateSha256Matches=False**. BW4k7h independently rechecks the *immutable* original BW4k7e SHA and irreversible BW4k7g Claim, recomputes archived user's exact ten COM state fields and MAPI flag digest, and substitutes **only original PR_MESSAGE_FLAGS=65555** to isolate a raw-provider-flag change. No automatic semantic waiver, no Move/Claim write or retry, no production.

## BW4k7i — read-only archived mail integrity after true Outlook restart

[Runbook](docs/2.6.5-bw4k7i-reopen-integrity-readonly.md). Original disposable Attachment1K real Move Claim and its postmove content/recipient SHA comparison remain immutable; full raw MAPI flags changed from 0x00010013 to 0x00000011. Known MSGFLAG_UNMODIFIED=0x00000002 is a storage modification-state bit, but 0x00010000 remains unknown and **not waived**. New Review/Capture/VerifyAfterReopen diagnostic stores ONE separate UTF8-BOM immutable evidence baseline (FileMode.CreateNew+Flush(true)) and requires a truly new OUTLOOK.EXE StartTime before repeating read-only source-zero/target-one, body/attachment/recipients/user-state audit; never repeat Move or enable production.

## BW4k7j — read-only PR_MESSAGE_FLAGS documented vs unresolved bit investigation

[Runbook](docs/2.6.5-bw4k7j-mapi-flag-investigation.md). Microsoft [MS-OXCMSG] defines `mfUnmodified=0x00000002` for `PR_MESSAGE_FLAGS`, but the **different-property** constant `STORE_HTML_OK=0x00010000` cannot identify the unknown `PR_MESSAGE_FLAGS` bit `0x00010000`. The exact original Attachment1K archive and immutable Claim/BW4k7i reopened baseline SHA are verified again, all changed bits classified individually with no automatic waiver. **No Move, Capture, Claim edits, producer, or production permit.**

## BW4k7v2a read-only pristine test-PST precreation gate (DEV)

BW4k7v2a adds an Outlook-visible, bounded read-only inventory of every folder in the exact account-free dedicated test PST before the one permitted pilot is created. Any existing item or incomplete scan blocks the pilot; the original failed old PST/working-profile Draft remains quarantined. No production Archive/Resume/Auto or MailItem.Move permission. See [BW4k7v2a guide](docs/2.6.5-bw4k7v2a-pristine-inventory.md). CI target: 3370 tests / 114 containers (Windows PowerShell 5.1).


## ARCH8c1 — восстановление серверной архивации

ARCH8c1 DEV: real RDS all-Held first batch (10/10 Move receipts, 0 Verified, SenderMismatch); next batch blocked by missing shared index. Proven all-Held history allows fresh selection with in-memory empty index only; no fabricated or empty on-disk index and no promotion of Held. All matching archive parts must have completed durable held receipt evidence; zero verified history and no orphan journals, exact deferred exclusion and source/store scope. SenderMismatch remains strict; direct recorded EntryID+folder+store avoids unrelated fallback scans, logs safe representation and witness-match codes. User archive filename matching unchanged. 5 added regression tests; expected 4984/168. CI and real server recovery pending, ProductionReady=False.

[Инструкция по обновлению и ручному запуску](docs/ARCH8c1-SERVER-RECOVERY.md).


## ARCH8c2 — 2026-12-02

ARCH8c2 DEV: reuse exact source-derived archive PST names in the same directory even when all previous transaction and DuplicateIndex history is absent. Start new accounting without scanning historical archive contents or reconstructing old SourceEntryIDs. Preserve surviving completed Held exclusions (including real RDS 10 all-Held + zero-move recovery); permit extra named existing parts not covered by Held history. No fabricated or empty on-disk index; first genuinely verified new receipt creates the index. A surviving incomplete/verified checkpoint with missing index, orphan or redirected historical journal, or mismatched source/store still blocks. Keep original per-year/latest-part routing and ordinary user PST exclusion. Fix ARCH8c1 diagnostic test line wrapping; 110 focused tests, 4989/168 expected. Duplicate risk exists if old mail is copied back or journals were removed mid-Move. SenderMismatch remains strictly Held, actual cause unresolved. CI and real RDS verification pending; ProductionReady=False.

[Инструкция по работе с существующими архивами](docs/ARCH8c2-EXISTING-ARCHIVES.md).


## ARCH8c3 — 2026-12-02

ARCH8c3 DEV: prioritize bulk progress. In long Auto, a single terminal durable Move Intent without provider receipt (including explicit Move Indeterminate) is a separate MoveOutcomeUnknown deferred item, never counted as verified and never retried within this journal epoch. Independently verify previous returned receipts, preserve Held and actual index entries, persist deferred exclusion, close pending and select the next batch from remaining source. Unknown location is not resolved by the journal, no source deletion or destination receipt invented. Validate exact claim/intent prefix, source/store, route, journal continuity and count conservation; corrupted/missing intents, unproven scope or active workers still block. Long Auto no longer stops solely for a durable attachment-export failure burst. Capture original Move HResult, isolate unforeseen semantic witness read errors. Real RDS 500 planned/103 returned/1 unknown/396 unprocessed regression; 116 focused tests, 4995/168 expected. CI and actual Outlook recovery pending, ProductionReady=False.

[Непрерывная архивация и исключения](docs/ARCH8c3-CONTINUOUS-ARCHIVE.md).

## ARCH8c4 — 2026-12-02

ARCH8c4 DEV: long Auto may select a fresh batch after an independently completed interrupted batch with zero Verified, zero Deferred and a positive Unprocessed count, only after the pending marker is gone. Maximum two additional attempts for consecutive empty recoveries; real progress resets the counter. Explicit finite attempt caps, ordinary short-pilot behavior, unknown worker/Move handling and integrity fences remain unchanged. No claimed Move replay. 119 focused tests, 4998/168 expected. CI and actual Outlook acceptance pending; ProductionReady=False.

[Повторный выбор после пустого восстановления](docs/ARCH8c4-EMPTY-RECOVERY.md).

## ARCH8c5 — 2026-12-02

ARCH8c5 DEV: unlimited group-scoped RDS Auto waits for Outlook absence/not-ready every 30 seconds between batches and after known exited-worker failures with no progress. Re-entry requires observed readiness loss or a changed PID/start-time generation; source profile and original POP3 delivery store are revalidated. Existing pending recovery, worker identity and journal fences remain authoritative. No repeat of unknown Move; no Outlook activation/termination. Startup wait remains configured, finite pilots unchanged. 124 focused tests, 5003/168 expected; CI and actual Outlook reconnect acceptance pending. ProductionReady=False.

[Возобновление после закрытия Outlook](docs/ARCH8c5-OUTLOOK-RECONNECT.md).

## ARCH8c6 — 2026-12-02

ARCH8c6 DEV: actual live Folder.Name ancestry for provider-escaped FolderPath; exact encoded path for verification; local pre-Move folder mismatch in the correct archive year/group deferred while PST/year fences remain. Historical Held read-only recheck uses original completed journal receipts and semantic witnesses; automatic optional review after unlimited RDS Auto exhaustion, or explicit Core/Diagnostics/Test-OPAHeldArchive.ps1. New sidecar report only; original Held, index and Move evidence remain unchanged. 129 focused / 5008 total in 168 containers expected; live acceptance pending. ProductionReady=False.

[Спецсимволы и повторная проверка Held](docs/ARCH8c6-FOLDER-HELD.md).

## ARCH8c6a — 2026-12-02

Real 499 original pre-Move witnesses in one RDS batch contain empty SHA256 for sender/body/HTML, zero body/HTML lengths and zero recipients; attachment witnesses were present. This supports a systemic read anomaly, not a confirmed cause or proof of data loss. Long Auto defers the all-empty pattern before Move (rare genuinely empty items are also conservatively deferred). Historical review separates exact archive presence with fresh content from a fully matching trustworthy original witness; `ArchivePresentOriginalWitnessSuspect` remains Held, not Verified. No baseline replacement, no duplicate Move, no index rewriting. 131 focused / 5010 total / 168 containers expected. ProductionReady=False.

## ARCH8c7 — 2026-12-02

Long Auto (and explicit long archive) now retries proven pre-Move FolderRouteUnavailable, SemanticReadUnavailable and UnknownItemPreMove with COMException/InvalidComObjectException only after ordinary selection is exhausted and 30 minutes have elapsed since last recorded deferral. At most three additional recorded failed attempts per source EntryID; no in-session timer after exhaustion, later logon or manual run considers due items. Historical deferred proof is retained; validated chronological retry chains are supported. A subsequent Held, indeterminate Move, threat or other permanent disposition is never released. Verified index IDs always excluded. Ambiguous attachment export failures remain excluded (Kaspersky/other AV cannot be ruled out). Historical Held recheck unchanged. 135 focused / 5014 total / 168 containers expected; real RDS acceptance pending. ProductionReady=False.

[Повтор временных пропусков](docs/ARCH8c7-TEMPORARY-DEFERRED.md).

## ARCH8c8 — 2026-12-03

Continuous Auto now distinguishes independently proven exhaustion from a temporarily incomplete scan, recovered empty transaction and critical/unknown worker outcome. Explicit read/connect transient response uses a separate schema; existing pending is recovered before fresh selection. Natural Outlook restart and closed empty interrupted batch no longer cause immediate stop. Classified transient failures back off 30/60/120/240/300 seconds (cap 300), unlimited in long Auto; finite pilot caps and critical journal/identity/worker fences remain. Partial selection in long mode may process valid identified candidates, while an incomplete empty scan cannot claim exhaustion. Initial continuous RDS launch waits in dispatcher rather than exiting after 20 minutes. Prior deferred retry policy unchanged. Unknown non-progress errors retain bounded stop; no blanket retry of unknown Move. 140 focused / 5019 total / 168 containers expected. ProductionReady=False, live RDS acceptance pending.

## ARCH8e1 — 2026-12-03

ARCH8c8 CI run 47064285910: completed/success (commit 3d50a3ee1c773060fd9ca3fe482bd631ce689c82). Live c8 acceptance not yet reported. ARCH8c7 manual RDS run continues on user data; operator reports 60 GB source and two archive PSTs totaling 9 GB, not proof of physical source shrink. New experimental builds are workstation-only until explicit acceptance. ARCH8e1 adds aggregate Stopwatch profiling in existing long Archive/Resume workers, one safe JSON line prefixed ARCH8e1 PERFORMANCE in existing worker stdout, no extra COM reads, no new per-item log files, no new transaction authority. Expected 143 focused / 5022 full tests / 168 containers. No change to eligibility, Move, hashes, journal durability, retry policy, retention or deployment. Read [ARCH8e roadmap](docs/ARCH8e-ROADMAP.md) and [project context](docs/PROJECT-CONTEXT.md) from project root before further development. ProductionReady=False; CI and local profiling acceptance pending.

## ARCH8e2 — 2026-12-03

ARCH8e1 CI [47074849349](https://github.com/paruzelk/powershell/actions/runs/47074849349) PASS 5022/168. Local operator test accepted 2495/2500 Verified, 5 Deferred, 0 Held/Indeterminate/Unprocessed, no pending, 5 complete batches. Actual aggregate baseline in docs/ARCH8e2-SOURCE-SCAN.md. ARCH8e2 explicit long DEV Resume attempts unfiltered visible Folder.GetTable('' ,0), EntryID-only GetArray blocks <=512, exact Items.Count/Table.GetRowCount before/after, unique nonempty string IDs and complete coverage; on any rejected observation reacquire Items and use original scan. All source folder scope, cross-folder presence checks, archive semantic/attachment checks, independent verification and journal/index durability preserved. Full DuplicateIndex readback retained, per-receipt linear lookup replaced by transient dictionary. Additional aggregate source path and index readback metrics, existing profiling schema kept. 8 new focused tests, 151 focused / 5030 full / 168 containers expected. No production deployment, checkpoint cadence, historic ledger deletion, attachment policy, retry or GPO changes. Real Table behavior/equivalence and speed require local acceptance. ProductionReady=False.

## ARCH8e3 — 03.12.2026

ARCH8e2 CI [47086685743](https://github.com/paruzelk/powershell/actions/runs/47086685743) PASS 5030/168; local next five batches 2489 verified, 11 deferred, no Held, source verification 0.412 s/batch, 40 Table folders/zero fallback. Cumulative 4984 verified. ARCH8e3 adds opt-in disposable per-transaction proof memos for completed Deferred/Held in long fresh Archive under existing lease, SHA256 of exact checkpoint, step, operation and disposition ledger bytes, scoped to source/store/profile/directory/transaction/kind and validation domain; full original replay on missing/changed/damaged memo or evidence. Current retry decisions and cross-history checks still run. No deletion of original proof or automatic retry of unknown Move. Memo is a local optimization under existing trusted-directory model, not authentication against a malicious local writer. All original bytes are still read/hash-checked, so linear byte I/O remains. Index preparation now iterates one shared index with HashSet and normalized source scope cache (long fresh only); full on-disk index import and commit readback remain. Eight new tests, expected 5038 total / 159 focused / 168 containers. Metrics: DeferredProofCacheHits/Misses/Writes, DeferredProofFingerprintMs, IndexImportMs, IndexSourceFilterMs. See docs/ARCH8e3-HISTORY.md and ARCH8e-ROADMAP.md. No server deployment, no change to checkpoints or retry policy.

## ARCH8e4 — 03.12.2026

ARCH8e3 CI [47096738942](https://github.com/paruzelk/powershell/actions/runs/47096738942) PASS 5038/168; ten further local batches 4995 verified, 5 deferred, 0 Held, 9979 cumulative. Warm Deferred history ~0.355 s without new proofs; index import grows 1.768 -> 4.607 s, source filter ~0.03–0.056 s. Intent average 21.161 s per batch. ARCH8e4 reduces long fresh claim checkpoint frequency to candidate positions 1,51,...,451; original sealed plan, each witness and Intent flush before Move, durable returns and final/failed checkpoints retained. Original recovery tolerates lagged counters and reconstructs exact processed prefix from complete journals. Full parsed step records can be reused from the same disk replay within one validation phase; re-read after writes. Long verified commit uses one fresh shared index import for Held and conflict checks, dictionary plus append buffer (materialize once), original per-row durable append and full independent disk readback. No persistent/incremental index loader yet; evaluate after measurements. Adds lightweight worker CPU/working set and same Outlook generation resource samples, no background monitoring. 8 new tests, 5046 total / 167 focused / 168 containers expected. See docs/ARCH8e4-CHECKPOINT.md. No pipeline/prefetch, no server changes, no journal deletion, no retry policy changes.

## ARCH8e4b — 03.12.2026

ARCH8e4a CI [47109750508](https://github.com/paruzelk/powershell/actions/runs/47109750508) PASS 5046/168; operator local ZIP (7) reopened, 60 performance rows, e4a 10 Archive + 10 Resume workers, mean combined 117.701 s, 100 full claim checkpoints + 4887 journal-only claims, mean IntentWrite 6.753 s. First to last e4a index import 3.401 -> 4.841 s, commit preparation 3.274 -> 4.853 s, append 1.303 -> 1.356 s, independent readback 3.400 -> 4.925 s. Cumulative 14965 Verified reported; one new Held did not block further batches. ARCH8e4a accepted for local performance, real interrupted recovery and parity remain separate before RDS. ARCH8e4b implements bounded optional binary projection of six required index fields, original prefix SHA256 from locked file, complete UTF-8 suffix replay, cache body checksum and scope/version; fallback original loader on legacy base, missing/partial/unusual original, cache corruption or errors. Independent final readback checks original prefix plus actual new rows, not append RAM. Original index and missing-history fences remain. No persistent trusted state beyond disposable derived cache; local directory trusted, checksum not authentication. Still O(history bytes) hash and compact projection materialization/write, measure net gain. 9 additional tests, expected 5055/168, 176 focused. See ARCH8e4b-INDEX.md. No pipeline, GPO/server changes or PST/journal deletion. Operator accepted exact existing filename/location as ARCH8c2 ownership convention; no extra marking. RDS c7 running large PST, discuss e4a update separately after complete logoff and transaction backup; no PST backup available per operator, higher risk, no automatic deployment.

## ARCH8e5 — 03.12.2026

ARCH8e4b1 [CI 47121830735](https://github.com/paruzelk/powershell/actions/runs/47121830735) PASS 5056/168, 177 focused. Local ZIP (9) independently reopened: 421 ZIP entries, CRC OK, 80 performance records, last ten Archive/Resume means 64.476/35.955 s (100.432 s combined); destination resolution 8.124 s, source witness 28.004 s, archive verification 21.138 s; index import 0.981 s, prepare 0.634 s, readback 1.046 s. Prior local report 19960 cumulative Verified; e4b1 accepted for local performance. Operator installed e4b1 via managed Update on pilot RDS (RuntimeInstalled at 747e353a); real pending recovery next logon not yet proven, no PST backup available, do not deploy e5 automatically.
ARCH8e5 caches only exact normal-route destination string identities inside one fresh explicit long worker (max 500 keys). Still selects PST part and measures capacity with original code on every item, fresh GetFolderFromID, validates live store/ID/path, falls back original resolver on stale/missing/changed identity, escaped source routes unchanged. Retains all original pre-claim fences. Releases transient destination folder per item in long worker, cache cleared on caught item failure, no persisted/parallel COM. For long source and exact direct independent destination witness, an actual live integer zero Attachment.Count avoids private workspace creation; null count/collection fails, nonempty still private export and original full content/byte SHA, no shared witness or attachment cache. New route hit/miss/invalidation/bypass and EmptyAttachmentWorkspacesSkipped metrics. No optimization of other message properties yet; measure before further changes. Nine tests, expected 5065/168, 186 focused; no real Outlook test in CI. Local cumulative 500 x 5–10, preserve all original journals. RDS remains e4b1; no pipeline, no scheduler/retention or retry policy changes. GetTable parity and real interrupted recovery remain open. 

## ARCH8e6a — 04.12.2026

ARCH8e5 commit 7dfb0106ba837ccebe45d41f48f18a262c145e64, [CI 47133080115](https://github.com/paruzelk/powershell/actions/runs/47133080115) completed/success including full Windows PowerShell 5.1 CI, packaging and prerelease. Expected 5065/168 and 186 focused gates passed; published [ZIP](https://github.com/paruzelk/powershell/releases/download/outlookpop3archive-2.6.5-arch8e5-dev-g7dfb0106/OutlookPOP3Archive-2.6.5-ARCH8e5-dev-g7dfb0106.zip) digest SHA256 68e7922fe33f2bac313fe0bc425c7513e02c1c703fa473cd51819899eac3a682. No ARCH8e5 local performance or live Outlook acceptance supplied yet. RDS remains at last reported e4b1; no server/GPO change.

First bounded implementation of ARCH8e6: remove the four-row lifetime limit in the historical pre-Move retry decision, including validation of extended histories; keep the existing narrow reason allowlist, every 30-minute inter-attempt proof, full original ledger validation, ordinary-first selection, fresh source folder/date/duplicate checks, terminal exclusions and Held/threat fences. No blind Move retry, no new timers, no pipeline. Legacy readers can still exclude all deferred IDs; do not downgrade to a pre-e6a build once an identity has over four deferred rows, because older history validators reject it. Existing c7 test updated to check cooldown after the fourth failure and still reject duplicate history; four additional tests (5069 total / 190 ARCH4 focused / 168 containers expected). CI for this checkpoint not yet observed; no live Outlook evidence. Next: check actual HEAD and CI, correct any failed gate, give exact tested ZIP and cumulative local 500-item batches preserving archives/index/journals, inspect e5 route/witness metrics and e6a retry outcomes. Remaining ARCH8e6 work: stale plan/user actions and mutable post-Move metadata, ROT diagnosis, controlled retry/live integration tests; then e7/e8/Final. GetTable parity and interrupted real recovery remain open. ProductionReady=False.

## ARCH8e5ab — 04.12.2026

ARCH8e6a parent 71600b4e8bd90858115bcc9b3983341e2dbdc066, [CI 47285369814](https://github.com/paruzelk/powershell/actions/runs/47285369814) completed/success. Operator approved combined ARCH8e5a/e5b on top of e6a. RDS remains e4b1: operator reports live recovery 267 Verified, next batches 499 and 489 Verified, 12 skipped, Table source verification 198 folders/0 fallbacks, 4.11/5.46/4.47 s, warm index import 0.97/1.00 s, warm history 5.34 s versus cold 113.94 s. Latest worker pair 377.40 s: selection 112.95, source witness 75.23, destination 30.87, archive verification 54.17, commit 17.88. First pair 515.47 s; transaction wall-clock disagreement not resolved. Limited evidence only, no claim of constant throughput. Initial GPO launch did not occur or ended; manual managed launch works. Unlimited mode has no initial 20-minute deadline; cause unknown. Do not touch live RDS or reset its data.

ARCH8e5ab: only fresh explicit long DEV MailMover uses complete visible Folder.GetTable in bounded blocks with EntryID, MessageClass and local built-in ReceivedTime or SentOn (existing sent-like detection). Count/shape/ID/folder guards, strict IPM.Note and valid primary dates; unsupported rows or provider errors fall back to original folder selection. Rank oldest by date/EntryID, hydrate globally selected rows from live exact Store/Folder/EntryID and date before the unchanged durable plan; no table text or new schema in journals. Changed/stale hydration or empty rank triggers a full original selection pass, retry selection remains original. Not an atomic snapshot; live parity required. Table selection requires ordinary IPM.Note; folders with special classes or unsupported dates may fall back. E5b reuses one SHA256 object only within each optimized witness, same UTF8 bytes and digest, no source/archive or cross-item reuse, no reduction of COM reads, full recipient/body/HTML and attachment verification retained; adds aggregate phase timings for further targeted optimization. Expected 5077 total /198 ARCH4 focused/168 containers (8 new tests). Real Outlook and upgrade acceptance pending, no measured new speed claim. Next: check CI, provide exact ZIP, test local fresh baseline and separate interrupted e4b1/e5/e6a pending upgrade without clearing evidence. Operator explicitly plans to restore local test mail; never restore source into a live archive/index generation, use isolated consistent reset or preserve old complete generation separately. RDS remains unchanged; no pipeline.

## ARCH8e5abcd — 04.12.2026

Parent 9ea84757fa6e70f0c85281910c63d08c46c2be93 ARCH8e5ab [CI 47290473745](https://github.com/paruzelk/powershell/actions/runs/47290473745) completed/success; published ZIP digest 258ab3d285a70e812a6ed063cb73eadb44b5f1e5cb961f2472fc283b9a88d315. Local operator reported 1341 Verified (500+500+341), final zero candidate batch, no Deferred/Unprocessed on this run, pending cleared and same Outlook process. Age cutoff explains the recent mail remaining; operator confirmed. Uploaded history checked: 38 exact type-5 unsupported policy rows and one antivirus block, no historical rewrite. All four new Archive worker telemetry rows used one Table fallback and zero Table successes. Root cause not logged by previous build. No production acceptance.

Combined scope e5ab1/b1/b2/c/d: table ranking now opens up to 128 exceptional rows individually by exact store/folder/entry and original Class/date, only actual non-MailItem excluded. Unreadable/changed rows, incomplete table, or budget excess still discard and fall back; logs fixed safe reason or provider exception type/HResult for table/hydration failures. Real cause and parity still require live test. Long fresh DEV source witness enables only type 5 recursive MailItem proof (existing private export, two independent MSG reads, depth/budget, original hashes, no UI/activation; nested OLE remains excluded). Explicit old bounded complex experiment unchanged. Destination verifier unchanged and uses original recorded witness independently. Historical retry permits only exact type-5 policy refusal with proven preclaim history, existing 30-minute cooldown, ordinary-first, index/Held/threat guards. AV/export failures and uncertain Move stay excluded; unknown embedded failures are not a promise of repeatability; cleanup failure stops for recovery. Old journals readable; new SourcePlanChanged and later disposition of old type-5 rows require new reader, do not downgrade. Known preclaim subject/folder/identity or date drift now defers and may later reselect from live data, never rebaseline persisted Move evidence. Actual disappeared folder/item behavior and mutable post-Move metadata/Held resolution not implemented; no relaxation of original full witness. Add per-user logon Start/Exit stage diagnostics under LocalApplicationData/OutlookPOP3Archive-Logon, best effort, no raw messages, no change to launcher policy, no new scheduler, ROT readiness result exposes reason/HResult; dispatcher readiness behavior unchanged. No permanent monitor; no forced Outlook restart. Expected 5085 tests/168 containers, 206 focused (8 added). Tests include policy selection, historical cooldown, synthetic embedded proof route; real nested Outlook verification and actual upgrade pending. Next: check CI, local same PST/journals with remaining skipped letters, then isolated stable source GetTable parity/performance; RDS stays at e4b1.

## ARCH8e6-Final — 04.12.2026

Parent a5198c290c94e03306dba5e1f4d1f6348d01ba49 ARCH8e5abcd1 [CI 47299417267](https://github.com/paruzelk/powershell/actions/runs/47299417267) completed/success, 5085 tests / 168 containers, 0 failed/skipped, 206 focused; published ZIP SHA256 a9080765f7faebfad68e079a96c977a2bd1b5507f084cf7fd3269f216aae5549. Operator supplied live 38/38 Verified/Reconciled/Indexed previously skipped type-5 messages, zero new Held, same Outlook process. Subsequent local fresh-history load test using retained archive structure reported 21348 Verified, one Held (SubjectMismatch), one AV skip, no pending, 42 full batches mean ~99 seconds and no Table fallback (one normal empty-rank legacy confirmation); treat as operational evidence, not full per-folder parity or interrupted-upgrade proof. RDS remains e4b1; submitted snapshot reported 38580 Verified, 743 Deferred including 731 type 5, 517 Held. Exact server ZIP checked again: nine Held ledgers, 517 original witnesses, 500 all-empty sender/recipient/body/HTML witnesses including 499 in one batch; snapshot pending exists. Do not infer data loss or release these holds; no live server access.

New combined closeout: explicit fresh long DEV preclaim missing folder, missing/reopened source item and changed class join existing SourcePlanChanged durable deferral, with 30-minute retry on current date/route and original index fences. Not proof of source absence. No change to post-claim safeguards. Held review remains read-only: full original ledger, exact identity/store/route, original source absence check with Table fallback; direct full witness comparison for all per-item archive verification failures (not just suspect baselines). Reverified is report-only; no changes to original Held, checkpoints, index, no Move. Distinguish ArchivePresentOriginalWitnessSuspect, ArchivePresentMetadataDrift (only UnRead/Categories), ArchivePresentContentMismatch, ReviewIncomplete. Flags are not present in original witness; do not claim they were verified or changed. Do not classify an actual content mismatch as user action. Continuous group Auto already performs review on exhaustion; optional explicit manual script also available. Known attach-only readiness races before discovery/reopen retry up to three times with renewed group/session readiness, 30s delay and diagnostic reason/HResult in quiet log including initial waiting. Existing process identity, mutex, pending and store guards retained; no general retry of worker unknown outcome or forced Outlook restart. A blocking COM call in readiness remains a limitation, scheduler/retention in e7. Nine additional focused tests, expected 5094/168, 215 focused. CI and real tests pending. No RDS/GPO changes. Next: verify CI; local test preclaim drift, explicit Held review, attach outage and upgrade recovery; then e7 scheduler/retention, e8-Final targeted recovery/parity, SAFE-STABLE. Freeze further Safe performance optimization; Fast MAPI separate after Safe acceptance, shared scheduling and compatibility gate FAST0.

## ARCH8e7 — 07.12.2026

Parent f3d47f8edf9022c10450e9296f6f432ef1589328 ARCH8e6-Final [CI 47361727795](https://github.com/paruzelk/powershell/actions/runs/47361727795) completed/success, published ZIP SHA256 11a19b3a0bf41c003a704836f46e2deebf76aa0279e4a6131e943318bc57271b. Local new log upload not yet available. Operator reported server continuation on e4b1, pending after Outlook unavailable and manual task restarted. No live deployment performed.

Opt-in `Install-OPADomain.ps1 -PeriodicMinutes 30` (0 restores original Run path; omitted preserves existing policy). Existing machine GPO Run entry becomes user bootstrap: after existing policy, token, group, lease and deployment guards, create-only exact SID/deployment-specific task with daily 30-minute repetition, InteractiveToken, LeastPrivilege, IgnoreNew, hidden, no timeout, no password/elevation/forced termination. Bootstrap starts that task rather than direct Auto; task calls protected launcher with pinned SID/deployment and rechecks policy. Registration/readback failure logs and falls back to original direct logon path; after Run attempt no fallback. Stale periodic tasks when policy disabled/rolled back exit without touching mail; task records are not automatically deleted. When no Outlook process in scheduled session, exit 40; next periodic trigger may retry. Existing dispatcher mutex and transaction leases remain authoritative; no changes to MailMover or journals. Registration under ordinary user and actual Scheduler XML normalization require local/RDS acceptance. Existing manual task should be retired only by operator after verifying periodic task; no automatic removal or override. Automatic Held review remains existing behavior on exhaustion; frequency/cost under periodic execution requires measurement, manual review always available.

Auxiliary retention: once per UTC day per diagnostic root, exclusive marker, exact filenames, nonredirected directories, terminal log record and closed stream, 30-day successful/90-day error default. Incomplete, locked, oversized, malformed or unknown logs retained. Only LocalApplicationData quiet/launcher diagnostics, never transaction directory, no evidence/index/PST deletion. No runtime logon policy changes on existing server without explicit deployment. Nine new focused tests (6 RDS, 3 quiet); expected 5103/168, 37 RDS, 13 quiet, 215 ARCH4. New CI pending. Next: check CI then local prior Held review and periodic task in isolated permitted test installation; targeted recovery/parity/upgrade e8-Final; SAFE-STABLE before FAST0.

## ARCH8e8-Final — 07.12.2026

Parent ab1cfac3745e2d35b76df61aceef6b3de40c832a ARCH8e7 [CI 47800879465](https://github.com/paruzelk/powershell/actions/runs/47800879465) completed/success; 5103 tests / 168 containers, 0 failed/skipped; 37 RDS and 13 quiet focused gates passed; published ZIP SHA256 443889a2d1b4310af7bbf4b7e5e1573aa3fbc7c8066304a31b73a5b1c7e24e63. Operator supplied local ARCH8e7 supervisor output on unchanged e5abcd1 history: NoEligibleMessages, 24 Verified/Reconciled/Indexed, zero new Deferred/Held, MoveInvocations=0 during Resume, same Outlook PID, pending cleared. Local Held review reported 1 Reverified, no index/evidence mutation. These are operator-reported live results, not independent proof of remaining scenarios. RDS remains e4b1. No domain/server writes.

New acceptance-only diagnostics: attach-only exact POP3 source, existing exclusive leases, no pending, original Items EntryIDs before and after original GetTable reader; per-folder parity counts, explicit incomplete/mismatch, no body/attachment reads or moves, no writes to transaction history, no atomic snapshot or date/rank parity claim. Separate read-only supervisor JSONL trace checks recorded worker identity, recovery accounting, zero Move invocations, matching transaction and final supervisor result. Trace consistency is not independent PST or original ledger certification. No change to writer, retry policy, scheduler, retention or defaults. Six additional focused tests; expected 5109/168, 221 ARCH4, 37 RDS, 13 quiet. Actual CI pending. Runbook below: controlled 10-item interruption, RecoverOnly, natural Outlook close, worker/supervisor loss, logoff and scheduler in permitted test environment, upgrade pending and selection date/rank parity remain to be tested. Periodic optional full Held review cost and real scheduler registration remain open. No full 21k rerun needed until SAFE-STABLE decision; use remaining local source messages with temporary 6-month cutoff. Never change dates or reset evidence. SAFE-STABLE remains gated on actual acceptance, not CI alone.
