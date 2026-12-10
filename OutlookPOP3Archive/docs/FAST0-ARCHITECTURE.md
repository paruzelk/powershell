# FAST0 — архитектурный аудит и контракт совместимости

08.12.2026. Статус: проектирование, без MAPI writer и без допуска к реальному перемещению.
База: [SAFE-STABLE f2236661](https://github.com/paruzelk/powershell/commit/f2236661ac7d08698e5cefe0c15b3a7cbddeeb46), [CI 48073194438](https://github.com/paruzelk/powershell/actions/runs/48073194438), 5121/168 PASS (0 failed/skipped), CLI/WhatIf, package и publish PASS. ZIP SHA256 e40c291da96dbbe7784c69c99d37617d81de388fd23bb01fd74ba05233359183 (из журнала CI; не независимый скачанный хеш). [Релиз](https://github.com/paruzelk/powershell/releases/tag/outlookpop3archive-2.6.5-safe-stable-gf2236661). Сравнение с RC2 734c8b8e686bb6590f84c01bf3178b5e78a8a0a1: один коммит, изменены только документация, RELEASE.json, workflow; PowerShell и Tests не изменены.

## 1. Проверено по исходникам

| Компонент Safe | Наблюдение | Требование Fast |
|---|---|---|
| Core/Archive/ARCH4Batch.ps1, Invoke-OPAARCH4Batch (строки 520–630) | Локальный существующий PST без reparse, ровно один POP3 account/store, проверка profile. Общая для каталога PST папка OutlookPOP3Archive-Transactions; ARCH4.lease открыт OpenOrCreate, ReadWrite, FileShare.None. ARCH4.pending с schema 2.6.5-ARCH4.Pending.1 содержит TxId, SourcePst, SourceStoreId, Profile и идентичность Outlook/worker; Archive при наличии pending запрещён. | Не создавать второй независимый writer lock; общая область каталога, точная привязка profile/store/path; чужой или неизвестный pending блокирует writer. |
| Core/Archive/ARCH7eAuto.ps1, Get-OPAARCH7ePendingOwner (35–48), Invoke-OPAARCH7eAuto | Auto проверяет только ARCH4.pending; выбирает единственного владельца по path/store/profile, группирует по каталогу, global mutex на пользователя. | Отдельный Fast pending НЕ виден старому Safe. Общий lease защищает только пока удерживается; после аварии не является межрежимным fence. |
| Core/Archive/DuplicateIndex.ps1, Get-OPADuplicateIndexPath/JournalPath, Import-OPADuplicateIndex | Общий legacy base DuplicateIndex.json (необязателен) + append-only DuplicateIndex.jsonl; merge last-wins по SourceEntryId, в том числе enrichment. | Импорт исходной семантики, не запись и не конверсия. Не принимать last-wins за доказательство отсутствия конфликтов: проверить сырые строки, разрешённые enrichment и неоднозначную идентичность. |
| Core/Archive/ARCH6Deferred.ps1, Get-OPAARCH6DeferredIds (235–318), Get-OPAARCH6HistoricalThreatIds, Assert-OPAARCH8c1MissingIndexProof | Проверяет ARCH6-deferred-*.jsonl, ARCH8a3-held-*.json, оригинальные операции и completed state; повтор по исходным правилам; при UseARCH8e3ProofCache может писать memo. | Не использовать кэш-пишущий режим в read-only аудите. Held и terminal deferred/threat исключить; retryable deferred оставить Safe до отдельного доказанного перехода. Не считать отсутствующий индекс пустой историей. |
| Core/Archive/MailMover.ps1, Get-OPAArchivePartPath (292–307), Get-OPAArchiveDestination (508+) | SourceBase.Archive-Year.pst, последующие части -02 и т.д.; год из ReceivedTime, capacity и original route; destination может создать PST/папки. | Не вызывать destination allocator при read-only проверке. Сохранить оригинальную семантику даты, группировки, системных исключений, Unicode и ёмкости; планировать без открытия/создания нового PST. |
| Core/Archive/ArchiveTransaction.ps1, Read-OPAStepJournal / Save-OPAArchiveTransaction | Checkpoint и журнал шагов имеют самостоятельные процедуры записи; завершение и индексация являются разными фазами. | История Safe неизменна; сверять исходные durable claims/receipts и disposition, а не только финальные счётчики. |

Ссылки на функции относятся к закреплённому коммиту, не к будущему HEAD. Это source review, не запуск на реальном PST и не проверка всех исторических форматов.

## 2. Предлагаемая схема Fast

PowerShell 5.1 STA остаётся контроллером выбора источника, cutoff, маршрута и режима; отдельный native C++ helper соответствующей разрядности classic Outlook/MAPI работает в том же интерактивном пользовательском контексте. На FAST1 только read-only discovery, никакого MAPI writer. Не пытаться присоединяться к чужому сеансу, не запускать Outlook, не обходить штатную защиту, не передавать пароли. Совпадение MAPI profile/store с обнаруженным POP3 должно быть доказано; возможность присоединения к действующему профилю и сравнения OOM/MAPI EntryID пока не доказана. EntryID — непрозрачные байты; сравнение через provider semantics, если применимо, не произвольная нормализация.

FAST2 экспериментально проверяет IMAPIFolder::CopyMessages с MESSAGE_MOVE только на выделенном тестовом PST, резервной копии и отдельном разрешении. Группы — одна точная source folder и одна destination folder (не только год). План 500 сообщений по умолчанию, 12 месяцев, YearQuarter, root mail и текущие исключения. Сериализованный перенос; без pipeline, фоновых workers или изменения даты. Разбиение группы при лимите/ёмкости — проектное решение после native теста, не обещание throughput.

IPC: версия протокола, nonce/run/group ID, ограниченные длины и счётчики, явная идентичность процесса/профиля/папок, приватный локальный транспорт с ограничением пользователя, проверка ответа и timeout. Timeout после durable claim означает UnknownOutcome, а не разрешение повторить запрос. Helper не выбирает источник самостоятельно, не имеет автоматического fallback в OOM и не завершает Outlook.

## 3. Модель совместимости и переключений

**Блокер FAST0:** существующий SAFE-STABLE не знает о Fast pending. Нельзя обеспечить безопасный rollback одним новым файлом Fast.pending, отдельным mutex или завершением процесса. Для будущей интеграции нужен общий mode interlock, понимаемый обоими движками, и долговечная запись владельца незавершённой работы под общим lease. Прежде чем разрешать реальный Fast, необходимо либо обновить все Safe entrypoints/launchers до interlock-aware версии и исключить обход старым writer, либо доказать эквивалентную административную изоляцию тестовой области. Не использовать ложный ARCH4.pending с чужой схемой, не выдавать Fast за Safe, не менять замороженную Safe ветку. До проверки этого барьера FAST2 допускается исключительно на изолированном тестовом окружении без доступного старого Safe writer; RDS Fast закрыт.

| Наблюдение | Решение (проектное) |
|---|---|
| Safe pending для любого PST в общем каталоге | Только оригинальный Safe Resume; затем повторная проверка. |
| Fast pending | Только будущий Fast recovery; Safe запуск запрещён совместимым interlock. |
| Оба pending / неизвестная schema / нарушенный lease / owner mismatch | Blocked, без Move, без очистки. |
| Completed Safe, исходные proof/index согласованы | Fast читает исключения и сохраняет оригинальные файлы. |
| Fast завершён с отдельной историей | Возврат к Safe только после появления совместимого reader/bridge исключений Fast; старый Safe не считать совместимым. |
| Held или historical threat | Исключить автоматически, не разблокировать на основании Fast. |
| Временный Safe Deferred | На первом Fast этапе исключить и оставить на Safe; переход по retry-policy отдельно проверить. |
| Индекс отсутствует при существующем архиве или неизвестном history | Blocked/NeedsReview, кроме будущего отдельно доказанного сценария исходного Safe; не создавать пустой индекс. |

Предлагаемые отдельные пространства Fast: FastHistory/ и отдельные schema namespace OPA.Fast.*; оригинальные имена transaction и Safe index не переиспользовать. Будущий журнал групп содержит source path/profile/store/folder, destination PST/store/folder, точные source identities, параметры cutoff/route, mode, group ID, durable Planned/Claimed, provider return (HRESULT), observed disposition и evidence kind. Формат окончательно фиксируется в FAST3 до реального непрерывного режима. Lock удерживается до reconciliation; persistent pending переживает crash. Запись перед вызовом должна быть подтверждена на диске; незавершённый claim не повторяется слепо. Никакой очистки оригинальных доказательств.

## 4. Уровень гарантии (требует принятия оператором до FAST2)

Fast не выполняет полного Safe witness Body/HTML/recipient/attachment byte SHA и не записывает Fast результат как Safe Verified. Предлагаемые исходы: NotAttempted, DeferredPreClaim, ClaimedUnknown, MoveObserved, ConfirmedFast, HeldFast. Успех HRESULT или уменьшение source count сам по себе не подтверждает отдельное письмо. Требуется доказательство отсутствия конкретного source identity и однозначно сопоставимого объекта в точной destination folder, независимое повторное чтение после вызова. Если post-Move ID меняется, механизм сопоставления проверяется на реальном provider в FAST2; не полагаться на Subject, Size, дату или Message-ID по отдельности, не считать их криптографической проверкой. Неоднозначность остаётся HeldFast/Unknown; нет автоматического второго Move/Copy/DELETE. Полный Safe verification не обещан. Резервная копия обязательна для Fast теста и дальнейшей Fast эксплуатации; не обещать физического уменьшения PST.

## 5. Read-only compatibility acceptance matrix

FAST0 — статический аудит; следующий исполняемый read-only probe проектируется в FAST1 до любого writer. Для офлайн истории использовать только закрытую согласованную копию каталога, не менять ACL, не создавать кэш/lease/журнал в истории; открывать файлы только для чтения, проверять SHA до/после. На живом источнике итог read-only preflight не даёт writer permit: заново проверить owner/lease/pending и состояние непосредственно перед действием. Без доступа к журналам оператора нельзя считать матрицу пройденной.

| Fixture | Ожидаемый результат |
|---|---|
| Чистая история без архивов | ReadOnlyCompatible (не WriterAllowed) |
| Completed Safe, legacy base + JSONL, допустимый enrichment | То же, исходные записи сохранены, exclusions построены |
| Shared directory с несколькими POP3 | Scope разделён по path/store/profile; чужой pending блокирует каталог |
| Точный Safe pending, повреждённый pending, чужой owner | NeedsSafeRecovery / Blocked |
| Fast pending, два pending, неизвестная schema | NeedsFastRecovery / Blocked; legacy Safe запрещён |
| Held, terminal threat, временный Deferred | Все исключены; временный оставлен Safe; не считать их Verified |
| Torn JSONL, malformed ledger, конфликт index ID, missing proof | Blocked; без ремонта или перезаписи |
| Existing archives без index, неизвестный маршрут, Unicode, reparse | NeedsReview / Blocked; не создавать архив |
| История изменилась при чтении / активный writer | Inconclusive; повторить на стабильной копии |
| Любой fixture | Исходные SHA неизменны; MoveInvocations=0, WriterPermit=False |

## 6. Что остаётся открыто

FAST0 review выполнен на уровне исходников/архитектуры; исполняемый probe, native helper, реальные PST и гарантия переключения не реализованы. Нет новых Pester/CI claims. Текущий Safe workflow запускается только на Safe branch; отдельная Fast CI без публикации Safe понадобится на FAST1. Следующий этап — read-only helper и совместимость на синтетических fixture, x86/x64 Windows matrix, проверка identity, IPC и негативные сценарии. Отдельное согласование уровня доказательства и доказанный interlock до любого Fast writer. Не повторять принятый Safe bulk archive; не изменять сервер, GPO, PST, исходные журналы.


## Требование Fast: практическая эквивалентность дат (10.12.2026)

Согласовано оператором: Fast — архиватор, а не forensic-инструмент. При сравнении Safe/Fast допустимо абсолютное расхождение ArchiveDate до **1 секунды включительно** без изменения исходных дат и без дополнительного COM-чтения ради субсекундной точности. Обязательны совпадение EntryID, исходной папки/хранилища, маршрута, года/квартала и принадлежности одному возрастному диапазону; обе даты должны пройти единый cutoff. Допустимы перестановки почти одновременных кандидатов, включая границу партии, только если обе идентичности присутствуют в обеих полных выборках, каждая прошла строгие проверки и расстояние между их датами в обеих выборках не превышает секунды. Не пропускать отсутствующие/лишние идентификаторы под видом близкой даты. Отдельная статистика необработанных расхождений, принятых допусков и превышений; более 1 секунды — диагностическое расхождение, а не признак повреждения письма. Для реального Fast не останавливать всю архивацию из-за одиночного некритичного несовпадения; безопасно пропустить/отложить и продолжить, не повторять неоднозначный Move. Допуск не применяется к доказательствам Safe, журналам, сроку повторной попытки Deferred, проверке изменения Safe snapshot или границе cutoff/квартала. Не корректировать время ОС/часовой пояс автоматически. Неверные часы могут влиять на cutoff, разница часового пояса требует диагностики, не расширения допуска.
