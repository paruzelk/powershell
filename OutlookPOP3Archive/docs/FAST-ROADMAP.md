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

## Контрольная точка 08.12.2026

SAFE-STABLE CI 48073194438 и публикация PASS, 5121/168. Отдельная ветка Fast создана от f2236661ac7d08698e5cefe0c15b3a7cbddeeb46. [FAST0 — архитектурный аудит и контракт](FAST0-ARCHITECTURE.md) подготовлен; исполняемая совместимость и уровень доказательства ещё не приняты. Следующий этап FAST1: read-only history fixture probe, native discovery/IPC, отдельный non-publishing CI. До FAST2 требуется согласование гарантий и доказанный барьер старого Safe writer в тестовой области. Никакого MAPI writer или RDS deployment в FAST0/FAST1.


## FAST1 — 09.12.2026

[Read-only implementation and acceptance](FAST1-READONLY.md) committed; CI and live discovery pending. Structural history scan is not original proof replay. Do not advance to FAST2 until actual build/test evidence, local identity review and isolated backup/legacy writer exclusion plus explicit reduced guarantee acceptance. No production writer.
