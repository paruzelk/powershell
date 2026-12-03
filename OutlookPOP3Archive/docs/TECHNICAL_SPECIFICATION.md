**TZ-ENC-001 / ARCH2b reviewed legacy migration (2026-11-11):** при интеграции полного semantic verifier `Core/Archive/ArchiveVerifier.ps1` был переведён из legacy UTF-8 без BOM в обязательный **UTF-8 BOM (EF BB BF)**. Поэтому защищённое исключение сократилось с исходных **82** до **81** файла. Новый утверждённый SHA-256 всего оставшегося legacy-набора: `1eb47d549a50d8386b6f2bd58d17445270461b5afe6fefe1eed0b1f2b6241678`. Исходный исторический SHA-256 82 файлов: `ace042f4ab915f2c1bd274685ea0e041e1f94f05c82418bed5a893ae153967ca`. Список старых файлов не расширять, изменённые скрипты обязаны быть UTF-8 BOM; изменение контрольной суммы допускается только при документированной миграции. **ТЗ-ENC-001** остаётся строгим gate перед тестами и публикацией.

# Техническое задание OutlookPOP3Archive — требования к исходному коду

**ARCH2b (2026-11-11):** основной `MailMover` и `ArchiveVerifier` интегрированы с original pre-Move saved-mail witness Body/HTML/recipients/state/attachment byte SHA (см. [runbook](2.6.5-arch2b-semantic-verifier.md)). Новый `-RequireSemanticWitness` запрещает считать архив проверенным по одному Size/index/EntryID. `MailItem.Size` только диагностический; Archive/Resume/Auto DEV guard всё ещё закрыт. Следующий шаг ARCH2c — live disposable PST recovery/semantic acceptance, не новая MAPI-форензика.

**ARCH2a (2026-11-11):** основное `MailMover.ps1` исправлено на stop/fail-closed при COM-неопределённости и запрет слепого `Resume`; новый основной guard закрывает `Archive`, `Resume`, `Auto` до полного semantic+attachment-byte verifier (ARCH2b). См. [runbook](2.6.5-arch2a-move-outcome-fence.md). **Нельзя отключать safety guard только чтобы запустить 90GB архив.**

**Новая обязательная маршрутизация разработки (2026-11-11):** после BW4k7v2a8 не продолжать MAPI-форензику без конкретной новой угрозы пользовательским данным. [Постоянный handoff](PROJECT-HANDOFF-ARCH1.md), [ADR COM boundary](ADR-ARCH1-OUTLOOK-COM-BOUNDARY.md), [roadmap до RC](DELIVERY-ROADMAP.md) и [аудит исходников](ARCH1-IMPLEMENTATION-AUDIT.md) обязательны перед новым билдом. Не отменяет правила UTF-8 BOM и SEM-001.


**Статус:** действующее дополнение к ТЗ проекта с 27.10.2026.
**Целевая среда:** Windows PowerShell 5.1 (Desktop), Outlook.
**Приоритет:** обязательное требование для всей дальнейшей разработки, включая DEV-ветки, hotfix, тесты и релизные пакеты.

## ТЗ-ENC-001. PowerShell-код — строго UTF-8 с BOM

1. **Все новые и любые изменённые PowerShell-файлы** (`.ps1`, `.psm1`, `.psd1`) сохранять **в UTF-8 с BOM**. Первые три байта файла обязательно должны быть `EF BB BF`. Правило распространяется на `Core/`, `Tests/`, точки входа и вспомогательные скрипты, даже если файл содержит только ASCII.
2. **Запрещено** создавать или сохранять изменяемый PowerShell-код в UTF-8 без BOM, ANSI/Windows-1251, OEM или UTF-16. Не допускать удаления BOM редактором, форматтером, Git-операцией, генератором, сборкой или при записи через API.
3. Причина: **Windows PowerShell 5.1** может интерпретировать `.ps1` без BOM по системной ANSI-кодовой странице. Кириллические литералы, пути к PST и другие Unicode-строки могут исказиться, что вызывает ложный отказ проверки идентичности или, в менее строгом коде, обращение к неверным данным. Ранее BW3b остановился на точном сравнении пути `SourcePst` по этой причине.
4. При создании/перезаписи кода через .NET использовать, например, `[System.Text.UTF8Encoding]::new($true)` и `[System.IO.File]::WriteAllText($path, $source, $encoding)`. Для Windows PowerShell 5.1 доступна также запись `Set-Content -Encoding UTF8`; после записи проверять **фактические байты** BOM, а не название кодировки.
5. Проверка приёмки **обязательна до запуска Pester и упаковки ZIP**: для всех PowerShell-файлов сверить три стартовых байта с `EF BB BF`. Технический переходный режим допускает только **82 ранее существовавших неизменённых файла без BOM** из исходного снимка BW3c. Любое изменение такого файла требует сначала сохранить его с BOM. Новые файлы без BOM недопустимы.
6. Переходный снимок — SHA-256 отсортированного списка `relative/path<TAB>sha256-of-file` (разделитель строк LF, без завершающего LF) всех ранее существовавших файлов без BOM:
   `ace042f4ab915f2c1bd274685ea0e041e1f94f05c82418bed5a893ae153967ca` (82 файла).
   Любое изменение набора или байтов этих файлов требует **отдельно рассмотренной миграции**: перевода соответствующего файла в UTF-8 BOM и обновления переходного снимка. Нельзя добавлять новые или изменённые файлы в исключения только ради прохождения CI.
7. `.editorconfig` проекта устанавливает `charset = utf-8-bom` для PowerShell-файлов. CI/Pester проверяют фактические байты независимо от настроек редактора.
8. Это требование **только к исходному PowerShell-коду**. JSON, JSONL-журналы, worker request/response, электронные письма, бинарные PST и другие протокольные/данные файлы должны сохранять свой утверждённый формат; **нельзя** автоматически добавлять BOM к журналам или JSON, поскольку это может повредить формат или контрольные суммы.

## ТЗ-SAFE-001. Независимые ограничения безопасности остаются неизменными

- Production FIX13b не меняется вследствие требований к кодировке; `ProductionReady=False`, production `RealMailMoveViaWorker=False`.
- Никакого автоматического повтора `MailItem.Move` после любой попытки/сбоя/тайм-аута или существующего долговечного dispatch/attempt claim.
- Любой аудит предыдущих синтетических операций выполняется read-only, без изменений PST, журнала, исходного `Intent` или claims.
- Изменение кодировки исходников **не является разрешением** на новую синтетическую или production-операцию Move.

## Критерий приёмки

Изменение кода принимается только если исходный текст PowerShell сохранён в UTF-8 BOM, тест кодировки и прочие локальные и Windows PowerShell 5.1 CI-gates проходят без ошибок, а DEV/production-ограничения сохраняются. Для исторических BOM-less файлов действует исключительно фиксированный неизменный переходный снимок.

## ТЗ-SEM-001. Сохранность логического письма вместо побайтового равенства PST/MAPI

**Обязательное новое требование с 02.11.2026.** Архивируем Outlook MailItem штатной операцией COM/MAPI; **не** восстанавливаем письмо вручную из отдельных полей и **не** требуем побайтового совпадения PST, всех MAPI-полей или равенства `MailItem.Size` / `PR_MESSAGE_SIZE` между источником и архивом. Размер является отдельной диагностической метрикой, а не контрольной суммой или единственным критерием сохранности. Изменение размера нельзя считать ни потерей, ни доказательством сохранности.

Перед подтверждением завершённого переноса требуется **независимая** проверка идентичности письма, исходного и целевого PST, единственности расположения (source=0/destination=1), темы, отправителя, **адресатов (включая отправленные POP3-письма)**, дат, текста, HTML, класса сообщения, значимых пользовательских состояний, заголовков и **всех вложений с SHA-256 содержимого**. Не проверенные или недоступные обязательные свойства блокируют результат. Текущий BW4j witness ещё не доказывает полноту списка адресатов и пользовательских флагов; это отдельные производственные критерии приёмки.

`PR_ENTRYID`/`PR_RECORD_KEY` могут меняться при переходе в другое PST, `PR_MESSAGE_FLAGS` сравниваем по **документированной маске значимых битов**, `PR_SEARCH_KEY` проверяем в контексте стабильности провайдера, `PR_HTML` при недоступности **не** объявляем совпавшим по байтам (сравниваем Outlook `HTMLBody` отдельно). Все изменения и невозможность чтения записывать в аудите; **никаких глобальных исключений +38 / +512 байт**, автоматического разрешения size drift, `Move`-retry или патча оригинального журнала.

Сохраняются однократный Outlook `Move` после долговечного `Intent`/claim, подтверждение содержимого перед завершением журнала, остановка и read-only reconciliation при сбое, `-WhatIf`, квоты/запас ёмкости и годовые архивы с rollover. Уменьшение физического PST после Move не гарантировано: учитывать отдельно удаление объектов и сжатие (Compact).

**Нормативная подробная спецификация и критерии приёмки:** [SEMANTIC-INTEGRITY-POLICY.md](SEMANTIC-INTEGRITY-POLICY.md). Предварительный read-only BW4k7b **не является** допуском production Worker или новой операции Move.

## ТЗ-SEM-002. Адресаты и значимые свойства

В архивировании Inbox, Sent Items и пользовательских папок обязательно сохранять адресатов To/Cc/Bcc, состояние прочтения, категории, важность, чувствительность, напоминания и флаги задач. Сверять значимые биты MAPI READ и HASATTACH, но не требовать побайтового совпадения служебных MAPI-полей. Если обязательное свойство недоступно — STOP. BW4k7d проверяет исходное письмо только read-only; не разрешает перенос. [SEM-001](SEMANTIC-INTEGRITY-POLICY.md).

## SEM-001 BW4k7g controlled disposable one-shot execution

Separate operator permission required for exactly one synthetic Attachment1K MailItem.Move. In Windows PowerShell 5.1, current Outlook source letter MAPI Size 8634 is permitted only by pinned one-item original +512 BW4k7c decision, while actual content, attachment SHA and recipient/state SHA must match BW4j/BW4k7e. Use durable SHA256-verifiable Claim written by CreateNew/Flush(true) in existing cross-version BW4k1 claims location **before** Move; no second Move on any crash or ambiguous return. Independent read-only source-zero/destination-one audit of headers, full To/Cc/Bcc, body/HTML, flags and attachment binaries after the operation. Never dispatch production Archive/Resume/Auto based on a disposable experiment. [BW4k7g](2.6.5-bw4k7g-one-shot-attachment-move.md).

## SEM-001 BW4k7h post-Move raw PR_MESSAGE_FLAGS attribution is not acceptance

If a disposable one-shot Move yields preserved full message, binary attachment and recipients, but postmove aggregate user-state digest changes, the failure must remain recorded. That digest includes ten captured Outlook COM user properties and raw full PR_MESSAGE_FLAGS, so a change in provider-managed bits might explain it. A postmove read-only, exact original Claim SHA-256-fenced diagnostic may substitute the immutable pre-Move full flag value into the destination canonical encoding to isolate raw-flag-only drift while keeping every other field fixed. Report XOR values; do not infer semantic insignificance, rewrite original evidence, repeat MailItem.Move or reclassify previous mismatch automatically. Production Archive/Resume/Auto remains blocked pending explicit SEM-001 policy and separate testing of Sent Items, custom folders, capacity and crash recovery. [BW4k7h](2.6.5-bw4k7h-postmove-state-attribution.md).

## SEM-001 BW4k7i exact archived message semantic reread after true Outlook restart

For the one original disposable Attachment1K with source-zero/destination-one and immutable Claim SHA `325787fee94bf5c80e75e761cfc2a1724d94683204b73c2e03eaf384a530ba4c`, record the observed raw PR_MESSAGE_FLAGS XOR=0x00010002 without automatic acceptance. 0x2 is documented MSGFLAG_UNMODIFIED; 0x10000 remains unresolved. Provide one-time CreateNew/Flush(true) external evidence snapshot after verified read-only original postmove/semantic comparisons, then require a later real OUTLOOK.EXE start time and independent second read-only source-zero/target-one checks after application restart. No PST/Claim/journal writes, no second Move, and no assertion of physical PST durability, production flag-equivalence or readiness until separately proven. [BW4k7i guide](2.6.5-bw4k7i-reopen-integrity-readonly.md).

## SEM-001 BW4k7j per-property MAPI bit policy, original post-restart proof remains immutable

For the original one-shot Attachment1K, require BW4k7i immutable SHA `f75594047529cca19bbeb8d2a52db5412187325a39db4d659dc85b4b41d44399` and original BW4k7g Claim `325787fee94bf5c80e75e761cfc2a1724d94683204b73c2e03eaf384a530ba4c`. Flag `0x00000002` is documented `mfUnmodified` only on `PidTagMessageFlags` (MS-OXCMSG 2.2.1.6); raw bit `0x00010000` is not in its reviewed table. Values shared with `STORE_HTML_OK` or `PidTagMessageStatus` MUST NOT be applied to `PidTagMessageFlags`. Classify changes at bit and property identity level. Preserve full raw-user-state mismatch, unknown/other significant changes as independent manual review blockers without global semantic waiver. Require existing post-restart body, binary attachment, recipient and 10 COM user-fields SHA match, never rewrite any earlier evidence or call Move. No production Archive/Resume/Auto until separately proven. [BW4k7j](2.6.5-bw4k7j-mapi-flag-investigation.md).


## ARCH8a3 — приоритет непрерывной архивации и изоляция отдельных писем (27.11.2026)

Обязательное требование заказчика: отдельные проблемные письма (одно, два, три и более) не должны останавливать весь цикл Auto лишь потому, что конкретная причина сбоя неизвестна. Цель — уменьшить логический объём основной POP3 PST по возрасту писем, а не получить побайтовый клон. Физическое уменьшение файла выполняется средствами Outlook.

- Изолированная ошибка чтения/проверки конкретного письма до Move: оставить его в источнике, записать ID, папку, причину или тип исключения/HResult в долговечный журнал, исключить из автоматического повторного отбора. Продолжить.
- Уже получен однозначный Move receipt, но проверка отдельного письма не прошла: сохранить исходные свидетельства, путь PST и EntryID, отдельный статус VerificationHeld. Не объявлять Verified, не индексировать как успешное перемещение; не повторять Move и не удалять письмо. Подтверждённые письма завершить, продолжить следующие партии.
- Неподдерживаемое вложение и антивирусные ошибки обрабатывать как ранее; не отключать антивирус. Никаких ручных подтверждений для отдельных исключений.
- Системные ошибки (невозможность установить источник/назначение, повреждение журналов, неопределённый Move без receipt, отказ долговечной записи, массовые сбои чтения) не маскировать под отдельный пропуск. Не выполнять слепой повтор Move. Существующий порог серии ошибок чтения/экспорта 10 и не менее половины партии сохраняется для системной диагностики.
- Verified, Reconciled, Indexed отражают только подтверждённые письма. Deferred включает пред-Move пропуски и отдельные VerificationHeld; NotMoved отражает только не перемещённые. Журнал исключений сохраняется и проверяется при последующих запусках.

Реализация ARCH8a3 DEV: политика включена в explicit long test scope; неизвестные локальные ошибки ограничены фазой получения и проверки свойств исходного письма до выбора назначения. Ошибки инфраструктуры, формирования свидетельства вне доказанной локальной стадии и новые ошибки после запечатывания частичной фиксации пока сохраняют защитную остановку. Не считать это полной приёмкой ТЗ до реальных испытаний, ARCH8b и RC.


## ARCH8b — централизованное развёртывание (27.11.2026)

Одна GPO для RDS и одна доменная группа безопасности POP3Archive. Администратор развёртывает подписанную/доверенную сборку в локальный защищённый от записи пользователями каталог на каждом RDS; задаёт SID группы в параметрах пользовательского задания GPP. При входе члена группы запускается скрытая пользовательская обёртка без пароля и повышения прав; членство повторно проверяется по текущему токену, не по имени группы. Outlook обнаруживается в текущем сеансе; ожидание его готовности ограничено, без запуска или перезапуска Outlook. Автоматически обрабатываются однозначно обнаруженные локальные POP3 delivery PST текущего активного профиля, 500 писем/партия, без общего лимита, 12 месяцев, YearQuarter, Safe, политика исключений ARCH8a3a. Не член группы — без COM/Move. Изменение членства действует после обновления токена (выход/вход). Существующий per-user mutex и directory lease сохраняются; межсерверная параллельность требует раздельных локальных PST и отдельной проверки RDS. Никаких изменений AD/GPO самим скриптом. Инструкция: docs/ARCH8b-RDS-GPO.md. До ARCH8c и RC только ограниченный пилот на тестовых PST, не массовое включение.


## ARCH8b1 — объединённый установщик и обслуживание

Требование: единый переносимый Install-OPADomain.ps1, режимы Install/Update/Repair/Audit/Disable/Uninstall, WhatIf. AD domain autodiscovery (или -Domain), explicit OU + computer scope, create/reuse security group POP3Archive, SID-based ACL, authenticated WinRM deployment. Для автоматической настройки применяется штатная компьютерная GPO Run these programs at user logon через Set-GPRegistryValue; отдельный минимальный launcher с проверкой группы до загрузки архиватора. GPO Apply только выбранным RDS computer accounts. Не создавать GPP XML вручную, не изменять loopback, не включать WinRM или RDS role автоматически. Ранее подготовленный GPP вариант сохраняется как альтернативный ручной способ, не одновременно. Программа не удаляет PST, журналы или членство в AD. Disable выключает собственные GPO values и локальный launcher, Uninstall удаляет только активный маркированный runtime, оставляет отключённый launcher и резервные версии для ручного обслуживания, группу и выделенную GPO. Не прерывать активную архивацию; lease охватывает управляемые запуски, ручные запуски вне этой обёртки перед обслуживанием должны быть завершены. Доменная приёмка ARCH8c обязательна. Инструкция: docs/ARCH8b1-DOMAIN-INSTALL.md.

## ARCH8c1

ARCH8c1 DEV: real RDS all-Held first batch (10/10 Move receipts, 0 Verified, SenderMismatch); next batch blocked by missing shared index. Proven all-Held history allows fresh selection with in-memory empty index only; no fabricated or empty on-disk index and no promotion of Held. All matching archive parts must have completed durable held receipt evidence; zero verified history and no orphan journals, exact deferred exclusion and source/store scope. SenderMismatch remains strict; direct recorded EntryID+folder+store avoids unrelated fallback scans, logs safe representation and witness-match codes. User archive filename matching unchanged. 5 added regression tests; expected 4984/168. CI and real server recovery pending, ProductionReady=False.


## ARCH8c2 — 2026-12-02

ARCH8c2 DEV: reuse exact source-derived archive PST names in the same directory even when all previous transaction and DuplicateIndex history is absent. Start new accounting without scanning historical archive contents or reconstructing old SourceEntryIDs. Preserve surviving completed Held exclusions (including real RDS 10 all-Held + zero-move recovery); permit extra named existing parts not covered by Held history. No fabricated or empty on-disk index; first genuinely verified new receipt creates the index. A surviving incomplete/verified checkpoint with missing index, orphan or redirected historical journal, or mismatched source/store still blocks. Keep original per-year/latest-part routing and ordinary user PST exclusion. Fix ARCH8c1 diagnostic test line wrapping; 110 focused tests, 4989/168 expected. Duplicate risk exists if old mail is copied back or journals were removed mid-Move. SenderMismatch remains strictly Held, actual cause unresolved. CI and real RDS verification pending; ProductionReady=False.


## ARCH8c3 — 2026-12-02

ARCH8c3 DEV: prioritize bulk progress. In long Auto, a single terminal durable Move Intent without provider receipt (including explicit Move Indeterminate) is a separate MoveOutcomeUnknown deferred item, never counted as verified and never retried within this journal epoch. Independently verify previous returned receipts, preserve Held and actual index entries, persist deferred exclusion, close pending and select the next batch from remaining source. Unknown location is not resolved by the journal, no source deletion or destination receipt invented. Validate exact claim/intent prefix, source/store, route, journal continuity and count conservation; corrupted/missing intents, unproven scope or active workers still block. Long Auto no longer stops solely for a durable attachment-export failure burst. Capture original Move HResult, isolate unforeseen semantic witness read errors. Real RDS 500 planned/103 returned/1 unknown/396 unprocessed regression; 116 focused tests, 4995/168 expected. CI and actual Outlook recovery pending, ProductionReady=False.

## ARCH8c4 — 2026-12-02

ARCH8c4 DEV: long Auto may select a fresh batch after an independently completed interrupted batch with zero Verified, zero Deferred and a positive Unprocessed count, only after the pending marker is gone. Maximum two additional attempts for consecutive empty recoveries; real progress resets the counter. Explicit finite attempt caps, ordinary short-pilot behavior, unknown worker/Move handling and integrity fences remain unchanged. No claimed Move replay. 119 focused tests, 4998/168 expected. CI and actual Outlook acceptance pending; ProductionReady=False.

## ARCH8c5 — 2026-12-02

ARCH8c5 DEV: unlimited group-scoped RDS Auto waits for Outlook absence/not-ready every 30 seconds between batches and after known exited-worker failures with no progress. Re-entry requires observed readiness loss or a changed PID/start-time generation; source profile and original POP3 delivery store are revalidated. Existing pending recovery, worker identity and journal fences remain authoritative. No repeat of unknown Move; no Outlook activation/termination. Startup wait remains configured, finite pilots unchanged. 124 focused tests, 5003/168 expected; CI and actual Outlook reconnect acceptance pending. ProductionReady=False.

## ARCH8c6 — 2026-12-02

ARCH8c6 DEV: actual live Folder.Name ancestry for provider-escaped FolderPath; exact encoded path for verification; local pre-Move folder mismatch in the correct archive year/group deferred while PST/year fences remain. Historical Held read-only recheck uses original completed journal receipts and semantic witnesses; automatic optional review after unlimited RDS Auto exhaustion, or explicit Core/Diagnostics/Test-OPAHeldArchive.ps1. New sidecar report only; original Held, index and Move evidence remain unchanged. 129 focused / 5008 total in 168 containers expected; live acceptance pending. ProductionReady=False.

## ARCH8c6a — 2026-12-02

Real 499 original pre-Move witnesses in one RDS batch contain empty SHA256 for sender/body/HTML, zero body/HTML lengths and zero recipients; attachment witnesses were present. This supports a systemic read anomaly, not a confirmed cause or proof of data loss. Long Auto defers the all-empty pattern before Move (rare genuinely empty items are also conservatively deferred). Historical review separates exact archive presence with fresh content from a fully matching trustworthy original witness; `ArchivePresentOriginalWitnessSuspect` remains Held, not Verified. No baseline replacement, no duplicate Move, no index rewriting. 131 focused / 5010 total / 168 containers expected. ProductionReady=False.

## ARCH8c7 — 2026-12-02

Long Auto (and explicit long archive) now retries proven pre-Move FolderRouteUnavailable, SemanticReadUnavailable and UnknownItemPreMove with COMException/InvalidComObjectException only after ordinary selection is exhausted and 30 minutes have elapsed since last recorded deferral. At most three additional recorded failed attempts per source EntryID; no in-session timer after exhaustion, later logon or manual run considers due items. Historical deferred proof is retained; validated chronological retry chains are supported. A subsequent Held, indeterminate Move, threat or other permanent disposition is never released. Verified index IDs always excluded. Ambiguous attachment export failures remain excluded (Kaspersky/other AV cannot be ruled out). Historical Held recheck unchanged. 135 focused / 5014 total / 168 containers expected; real RDS acceptance pending. ProductionReady=False.

## ARCH8c8 — 2026-12-03

Continuous Auto now distinguishes independently proven exhaustion from a temporarily incomplete scan, recovered empty transaction and critical/unknown worker outcome. Explicit read/connect transient response uses a separate schema; existing pending is recovered before fresh selection. Natural Outlook restart and closed empty interrupted batch no longer cause immediate stop. Classified transient failures back off 30/60/120/240/300 seconds (cap 300), unlimited in long Auto; finite pilot caps and critical journal/identity/worker fences remain. Partial selection in long mode may process valid identified candidates, while an incomplete empty scan cannot claim exhaustion. Initial continuous RDS launch waits in dispatcher rather than exiting after 20 minutes. Prior deferred retry policy unchanged. Unknown non-progress errors retain bounded stop; no blanket retry of unknown Move. 140 focused / 5019 total / 168 containers expected. ProductionReady=False, live RDS acceptance pending.

## ARCH8e1 — 2026-12-03

ARCH8c8 CI run 47064285910: completed/success (commit 3d50a3ee1c773060fd9ca3fe482bd631ce689c82). Live c8 acceptance not yet reported. ARCH8c7 manual RDS run continues on user data; operator reports 60 GB source and two archive PSTs totaling 9 GB, not proof of physical source shrink. New experimental builds are workstation-only until explicit acceptance. ARCH8e1 adds aggregate Stopwatch profiling in existing long Archive/Resume workers, one safe JSON line prefixed ARCH8e1 PERFORMANCE in existing worker stdout, no extra COM reads, no new per-item log files, no new transaction authority. Expected 143 focused / 5022 full tests / 168 containers. No change to eligibility, Move, hashes, journal durability, retry policy, retention or deployment. Read [ARCH8e roadmap](ARCH8e-ROADMAP.md) and [project context](PROJECT-CONTEXT.md) from project root before further development. ProductionReady=False; CI and local profiling acceptance pending.

## ARCH8e2 — 2026-12-03

ARCH8e1 CI [47074849349](https://github.com/paruzelk/powershell/actions/runs/47074849349) PASS 5022/168. Local operator test accepted 2495/2500 Verified, 5 Deferred, 0 Held/Indeterminate/Unprocessed, no pending, 5 complete batches. Actual aggregate baseline in ARCH8e2-SOURCE-SCAN.md. ARCH8e2 explicit long DEV Resume attempts unfiltered visible Folder.GetTable('' ,0), EntryID-only GetArray blocks <=512, exact Items.Count/Table.GetRowCount before/after, unique nonempty string IDs and complete coverage; on any rejected observation reacquire Items and use original scan. All source folder scope, cross-folder presence checks, archive semantic/attachment checks, independent verification and journal/index durability preserved. Full DuplicateIndex readback retained, per-receipt linear lookup replaced by transient dictionary. Additional aggregate source path and index readback metrics, existing profiling schema kept. 8 new focused tests, 151 focused / 5030 full / 168 containers expected. No production deployment, checkpoint cadence, historic ledger deletion, attachment policy, retry or GPO changes. Real Table behavior/equivalence and speed require local acceptance. ProductionReady=False.

## ARCH8e3 — 03.12.2026

ARCH8e2 CI [47086685743](https://github.com/paruzelk/powershell/actions/runs/47086685743) PASS 5030/168; local next five batches 2489 verified, 11 deferred, no Held, source verification 0.412 s/batch, 40 Table folders/zero fallback. Cumulative 4984 verified. ARCH8e3 adds opt-in disposable per-transaction proof memos for completed Deferred/Held in long fresh Archive under existing lease, SHA256 of exact checkpoint, step, operation and disposition ledger bytes, scoped to source/store/profile/directory/transaction/kind and validation domain; full original replay on missing/changed/damaged memo or evidence. Current retry decisions and cross-history checks still run. No deletion of original proof or automatic retry of unknown Move. Memo is a local optimization under existing trusted-directory model, not authentication against a malicious local writer. All original bytes are still read/hash-checked, so linear byte I/O remains. Index preparation now iterates one shared index with HashSet and normalized source scope cache (long fresh only); full on-disk index import and commit readback remain. Eight new tests, expected 5038 total / 159 focused / 168 containers. Metrics: DeferredProofCacheHits/Misses/Writes, DeferredProofFingerprintMs, IndexImportMs, IndexSourceFilterMs. See ARCH8e3-HISTORY.md and ARCH8e-ROADMAP.md. No server deployment, no change to checkpoints or retry policy.
