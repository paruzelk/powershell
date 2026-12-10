# FAST — роадмап после SAFE-STABLE

Цель: более быстрый перенос старых POP3 писем через Extended MAPI при явно принятом ином уровне проверки, с безопасным восстановлением и совместимостью Safe. До отдельной приёмки никакого production FAST. Safe остаётся независимой рабочей базой. Отдельная ветка после опубликованного/проверенного SAFE-STABLE; не менять рабочую ветку Safe для экспериментальных Move.

| Этап | Содержание и критерии |
|---|---|
| FAST0 | Архитектура и read-only совместимость истории Safe, форматы журнала, leases, pending ownership, Held/Deferred, роутинг, согласовать модель гарантий и переходов; без Move |
| FAST1 | Native C++ helper в разрядности установленного classic Outlook/MAPI; attach к разрешённому профилю и read-only обнаружение POP3 store/folders; IPC, lifetime, отказ при неизвестном контексте |
| FAST2 | Малые управляемые synthetic/test PST партии IMAPIFolder::CopyMessages с MESSAGE_MOVE; группировка по исходной и целевой папке, проверка идентичности и реального результата; не менять даты |
| FAST3 | Минимальный долговечный журнал групп и подтверждённых результатов, recovery до новых Move; отдельная история Fast и точная идентичность источника/маршрута |
| FAST4 | Частичные успехи, неизвестные HRESULT/outcome, исчезновение source, взаимодействие с Outlook/AV, запрет слепого повтора и ложного Verified |
| FAST5 | Сопоставимые замеры Safe/Fast на разрешённых PST, throughput, CPU/IOPS, размеры, влияние RDS; сравнить гарантии, не только скорость |
| FAST6 | Общий контроллер AD/GPO и запуск по пользователю, явный выбор Safe/Fast, совместимость и миграция; один writer на область; не менять рабочую GPO до отдельного разрешения |
| FAST-STABLE | Реальная приёмка, документация, CI и релиз с подтверждённой областью применения |

## Неприкосновенные требования

- Резервная копия источника и история; не перезапускать Outlook принудительно, не отключать защиту, не выполнять действия на чужом сеансе. По умолчанию тот же cutoff 12 месяцев, YearQuarter, системные исключения, root mail/разрешённые папки. 
- Safe pending завершается собственным движком до Fast; Fast pending — собственным, до смены режима. Старый Safe reader не должен обрабатывать Fast как Safe: отдельный журнал, явная совместимость, без выдачи минимального доказательства за полный semantic SHA. Не переписывать старый индекс и доказательства.
- Не переносить заново Held/подтверждённые исходные EntryID, уважать deferred/exclusions. Не делать COM fallback после неоднозначного MAPI Move без сверки результата. Не путать логическое освобождение с физическим Compact.
- Fast не будет автоматически давать тот же уровень подтверждения, что Safe. Конкретные правила проверки и разрешения переходов проектируются в FAST0; пользователь отдельно принимает компромисс. Производительность не обещана до измерений. Pipeline и параллельные Move не включать без доказанной необходимости и отдельного решения.

## Обязательное требование к выдаче сборок

Имена всех выдаваемых пользователю сборок и ZIP/CI-артефактов должны содержать точное обозначение текущего билда, включая буквенные и числовые суффиксы (FAST1d, FAST1d1, ARCH8e7 и т. п.). Для архитектурных сборок использовать `OutlookPOP3Archive-<BUILD>-x86` и `OutlookPOP3Archive-<BUILD>-x64` (ZIP — с расширением `.zip`); для сборок без разделения архитектур — `OutlookPOP3Archive-<BUILD>`. Не добавлять SHA коммита в пользовательское имя. Полный SourceCommit, Build и разрядность сохранять в BUILD-INFO.json, контрольные суммы — в SHA256SUMS.txt; ссылки на конкретный CI/run/artifact сохраняют однозначность повторной сборки. При каждом новом билде обновлять единый идентификатор сборки в CI до запуска, сверять имя артефакта и метаданные с текущим этапом. Уже опубликованные архивы и замороженная ветка SAFE-STABLE не переименовываются и не изменяются задним числом.

## Контрольная точка 08.12.2026

SAFE-STABLE CI 48073194438 и публикация PASS, 5121/168. Отдельная ветка Fast создана от f2236661ac7d08698e5cefe0c15b3a7cbddeeb46. [FAST0 — архитектурный аудит и контракт](FAST0-ARCHITECTURE.md) подготовлен; исполняемая совместимость и уровень доказательства ещё не приняты. Следующий этап FAST1: read-only history fixture probe, native discovery/IPC, отдельный non-publishing CI. До FAST2 требуется согласование гарантий и доказанный барьер старого Safe writer в тестовой области. Никакого MAPI writer или RDS deployment в FAST0/FAST1.


## FAST1 — 09.12.2026

[Read-only implementation and acceptance](FAST1-READONLY.md) committed; CI and live discovery pending. Structural history scan is not original proof replay. Do not advance to FAST2 until actual build/test evidence, local identity review and isolated backup/legacy writer exclusion plus explicit reduced guarantee acceptance. No production writer.


## Контрольная точка FAST1d1 — 10.12.2026

CI 48538761682 PASS (67/67 на x86 и x64), оператор сообщил реальный x64 MatchedStoreRoot, 15 строк иерархии, совпадение профиля, exit 0, MoveInvocations=0. Принят этап подключения и read-only обнаружения конкретного PST на локальной станции. Следующий предлагаемый подэтап **FAST1e** — сопоставление папок, отбора по дате, порядка и маршрутов с оригинальным Safe без перемещения и изменения истории. Проверка совместимости исторических доказательств и барьер старого Safe writer остаются открыты; отдельное согласие с гарантиями Fast, резервная копия и изолированное тестирование обязательны до реального FAST2. См. [текущий контекст](PROJECT-CONTEXT.md). Не повторять уже принятые тесты подключения.


## FAST1e — 10.12.2026

FAST1e (10.12.2026), parent eae5a007d7c3b03a7256208d05aca6272c5eb771, accepted real x64 FAST1d1 unchanged loader. Optional -CompareSelection -OlderThanMonths 12 -BatchSize 500 in existing controller. Frozen original Safe SystemFolders/ArchivePlanner/ArchiveSelector/ArchiveGrouping shipped as reference, original eligible folder policy and full ranked Table candidates before and after MAPI (without history filters); native authorized-folder list and sent/received primary date mode derived from same Safe scope. Native independently opens only requested folder identities present in verified hierarchy/root, reads normal contents tables PR_ENTRYID, PR_MESSAGE_CLASS_A, primary date, bounded 250k rows/4096 folders/32 MiB; exact candidate IDs, local dates, global rank and logical YearQuarter route checked. Non-IPM.Note or invalid primary date uses original exceptional COM row resolution, counted separately. Route uses shared original policy, including escaped folder ancestry; no independent native routing or independent folder exclusion classification claimed. Two Safe observations compare exact candidate sets, counts and folder metadata, not atomic snapshot and not all ineligible identities. On Safe rank failure stop, no legacy fallback or inferred parity. HistoryFilteredSelectionProven=False, SelectionParityProven=False, WriterPermit=False, MoveInvocations=0; RawSelectionParityProven only for matching observed raw candidates. No real test or performance claim yet. No source/archives/history writes, no Safe reset, no deployment. CI expected 74 checks per architecture (67+7), pending; package name OutlookPOP3Archive-FAST1e-x86/x64. Next after green run existing command with -CompareSelection -OlderThanMonths 6 -BatchSize 500 -TimeoutSeconds 120, ordinary session and no active Safe. If empty raw candidates use 3 months; inspect status and counts only. Existing offline history tool remains separate, full proof replay and interlock outstanding. FAST2 closed.


## Контрольная точка FAST1e2 — 10.12.2026

CI 48545405994 PASS 93/93 на каждой архитектуре; оператор сообщил RawSelectionMatched на x64, 8 разрешённых папок, 3524 строки с каждой стороны, 64 кандидата, все расхождения 0, три exceptional rows, MoveInvocations=0. Принято совпадение необработанной выборки в проверенной области. Следующий предлагаемый этап **FAST1f** — сравнение выборки с учётом существующей истории Safe на согласованной read-only копии; оригинальные proof/retry policy, scope, Held/Deferred, индекс, pending. Не повторять принятые проверки без регрессии. Полный FAST2 writer остаётся закрыт до принятия гарантий, резервной копии, изоляции старого Safe и durable claim/recovery boundary. См. [PROJECT-CONTEXT.md](PROJECT-CONTEXT.md).


## FAST1f — 10.12.2026

FAST1f — structural history projection (parent 682490d3d60b64837fbd45b13bdce11dd707390c). Accepted FAST1e2 native code unchanged. Adds optional -HistoryDirectory <offline copy> -ConfirmOfflineCopy with -CompareSelection, or standalone Test-OPAFastHistory.ps1. Existing structural scanner verifies source/checkpoint/index/ledger scope, counts, pending, malformed/conflicting records and before/after top-level file hashes. New candidate mode captures validated ledger IDs in memory only, compares source-index identity set against original Safe Get-OPAARCH8e3SourceIndexIds, invokes exact frozen Safe retry classification/decision functions on structurally parsed deferred rows, respects 30-minute cooldown, terminal Held/threat precedence and ordinary-first selection. Separately compares projected Safe array filter and Fast hash-set filter, exact remaining candidate IDs, dates, route, order and batch; reports counts only, no IDs or contents. Original Safe reference functions extracted verbatim from frozen baseline (no writer entrypoints). Archive count inferred by existing naming convention; unknown Fast history blocks projection. Missing index with existing archives remains NeedsReview, pending requires Safe recovery, no auto repair. Full original deferred/held/threat proof replay and actual Safe retry Items selector NOT performed; therefore HistoryFilteredSelectionProven=False, FullProofReplayPerformed=False, SafeRetrySelectorReplayed=False, WriterPermit=False, ProductionReady=False; HistoryProjectedParityProven describes matched nonempty raw/structural projection only. Retry projection is diagnostic, not permission to retry. Offline copy must be coherent and supplied explicitly, do not pass original directory or delete original history; not a proof that original remained unchanged since copy. No native/Safe/RDS/GPO changes. CI expected 104 counted checks per architecture (93+4 BOM/AST+7 fixtures), pending. OPA_FAST_BUILD=FAST1f. Next after green: stop Safe, copy original transaction directory to a new local offline directory, run existing discovery command with -CompareSelection -OlderThanMonths 3 -BatchSize 500 -TimeoutSeconds 120 -HistoryDirectory <copy> -ConfirmOfflineCopy. Inspect HistoryStatus/HistoryReason, counts and projection coverage; no full proof or live writer acceptance. FAST2 isolated test requires remaining proof/interlock/backup/explicit reduced guarantees.
