# Диагностика и восстановление — SAFE-STABLE

SAFE-STABLE — зафиксированная версия Safe для согласованных локальных и RDS POP3-развёртываний. Сохраняются явные ConfirmDev/ConfirmTest параметры, legacy guard и ProductionReady=False. Это не универсальный production permit и не утверждение о проверке всех возможных сред. См. [область приёмки](SAFE-STABLE.md).

## COM / MK_E_UNAVAILABLE (0x800401E3)

В той же обычной пользовательской консоли:
~~~powershell
.\Core\Diagnostics\Test-OPAOutlookContext.ps1 | Format-List
~~~
PowerShellContextMismatch: Windows PowerShell 5.1 STA; NonInteractiveSession: пользовательский сеанс; ElevatedPowerShell: обычная консоль, не повышать Outlook; OutlookOnlyInOtherSessions: сеанс владельца; OutlookNotObserved: открыть Outlook; ProcessEnumerationUnavailable: проверить вручную; AmbiguousOutlookProcesses: не выбирать произвольный процесс; SameSessionOutlookObserved: наблюдение, не доказательство владельца или доступности COM. RotStatus=ProfileAvailable: доступный профиль на момент пробы; Unavailable: HRESULT, не окончательный диагноз. -SkipRotProbe не вызывает COM. При OutlookUnavailable длинный worker пишет OPA COM context в stdout без второго COM-вызова. Переключите фокус Outlook, повторите проверку. Не принуждайте перезапуск. Object Model Guard: проверьте доверие приложения, состояние AV и корпоративную политику Office; не отключайте защиту, не автоматизируйте нажатие разрешения.

## Pending

ARCH4.pending в OutlookPOP3Archive-Transactions рядом с исходником — не удалять. После завершения старого worker и открытия Outlook:
~~~powershell
$recover = @{
    SourcePst = 'C:\Users\User\Documents\Outlook Files\user@example.com.pst'
    ProfileName = 'Outlook'
    ConfirmTestArchive = $true
    ConfirmLiveOutlookVerification = $true
    ConfirmDevLongArchive = $true
    RecoverOnly = $true
}
$r = .\Invoke-OPALiveArchiveBatches.ps1 @recover
$r | Format-List
$r.LastRecovery | Format-List
~~~
RecoverOnly запрещает BatchSize, MaxBatches, OlderThanMonths, ArchiveGrouping, IncludeRootMail, IncludeFolderPath, InterruptAfterReturned. При наличии LastRecovery:
~~~powershell
.\Core\Diagnostics\Test-OPAARCH8e8RecoveryEvidence.ps1 -LogDirectory $r.LogDirectory -TransactionId $r.LastRecovery.TransactionId
~~~
RecoveryTraceConsistent — согласованность журнала, не независимое доказательство PST. PendingCleared=True, MoveInvocations=0 при recovery. Не повторяйте неизвестный postclaim Move. При timeout не убивайте worker. После logoff откройте Outlook в новом сеансе; отдельная приёмка полного logoff отложена.

## Deferred/Held

Временные pre-Move ошибки допускают повтор после 30 минут, обычная выборка приоритетна. Не все причины повторяемы; исторические поддерживаемые type-5 вложения допускают повтор. AV и неподдерживаемые формы не обходить. Held — receipt существует, полная проверка не прошла, не потеря и не Verified, не повторять Move. При остановленном архиваторе, открытых архивных PST, без Pending:
~~~powershell
.\Core\Diagnostics\Test-OPAHeldArchive.ps1 -SourcePst $recover.SourcePst -ProfileName $recover.ProfileName
~~~
Reverified — отчёт, не запись в индекс. ArchivePresentOriginalWitnessSuspect, ArchivePresentMetadataDrift, ArchivePresentContentMismatch, StillHeld требуют интерпретации. Export-OPADeferredReport.ps1 с SourcePst/ProfileName/OutputDirectory экспортирует чувствительные поля (темы/отправители/ID), не публиковать.

## Журналы

ARCH7d-run-* содержит supervisor.jsonl, *.result.json, *.stdout.log, *.stderr.log. Intent/receipts, Deferred/Held, DuplicateIndex и кэши рядом. %LOCALAPPDATA%\OutlookPOP3Archive-ARCH7f и OutlookPOP3Archive-Logon — вспомогательные журналы. Ротация только завершённых вспомогательных журналов по правилам e7 (30 суток успех/90 ошибок); PST, исходные доказательства, незавершённые записи и индекс сохраняются. NoEligibleMessages — исчерпание текущей выборки, не пустой PST. RecoveredPendingBatch — восстановлено. TransientWorkerFailure — повтор при доступности Outlook. BatchLimitReached — лимит. StoppedNoProgress — остановка после отсутствия прогресса. Неизвестный статус не считать успехом.

Копируйте журналы после завершения записи, ZIP из копии. Согласуйте состав, используйте защищённый канал, для публичных отчётов обезличенные агрегаты. Журналы могут содержать темы, имена, пути и ID; не выкладывайте ZIP/PST на GitHub и не редактируйте оригинальные доказательства. Compact отдельно от архивации. [Пользователь](USER-GUIDE.md) · [Администратор](ADMIN-GUIDE.md) · [CLI](CLI-REFERENCE.md).

## RC2: AttachmentWorkspaceRetained

При финальной очистке расширенного рекурсивного witness возможен оставленный приватный TEMP-каталог. RC2 делает ограниченные повторные проверки, сохраняет неизвестное содержимое и предупреждает; не подменяет неудачный capture успешным witness. Ошибки ACL/lease/reparse и конкретного экспорта остаются блокирующими. Диагностика и ограничения: [SAFE-STABLE-RC2](SAFE-STABLE-RC2.md). Не удаляйте содержимое автоматически; следите за свободным местом TEMP.
