# ARCH8e8-Final — целевая приёмка Safe

## ARCH8e8-Final — 07.12.2026

Parent ab1cfac3745e2d35b76df61aceef6b3de40c832a ARCH8e7 [CI 47800879465](https://github.com/paruzelk/powershell/actions/runs/47800879465) completed/success; 5103 tests / 168 containers, 0 failed/skipped; 37 RDS and 13 quiet focused gates passed; published ZIP SHA256 443889a2d1b4310af7bbf4b7e5e1573aa3fbc7c8066304a31b73a5b1c7e24e63. Operator supplied local ARCH8e7 supervisor output on unchanged e5abcd1 history: NoEligibleMessages, 24 Verified/Reconciled/Indexed, zero new Deferred/Held, MoveInvocations=0 during Resume, same Outlook PID, pending cleared. Local Held review reported 1 Reverified, no index/evidence mutation. These are operator-reported live results, not independent proof of remaining scenarios. RDS remains e4b1. No domain/server writes.

New acceptance-only diagnostics: attach-only exact POP3 source, existing exclusive leases, no pending, original Items EntryIDs before and after original GetTable reader; per-folder parity counts, explicit incomplete/mismatch, no body/attachment reads or moves, no writes to transaction history, no atomic snapshot or date/rank parity claim. Separate read-only supervisor JSONL trace checks recorded worker identity, recovery accounting, zero Move invocations, matching transaction and final supervisor result. Trace consistency is not independent PST or original ledger certification. No change to writer, retry policy, scheduler, retention or defaults. Six additional focused tests; expected 5109/168, 221 ARCH4, 37 RDS, 13 quiet. Actual CI pending. Runbook below: controlled 10-item interruption, RecoverOnly, natural Outlook close, worker/supervisor loss, logoff and scheduler in permitted test environment, upgrade pending and selection date/rank parity remain to be tested. Periodic optional full Held review cost and real scheduler registration remain open. No full 21k rerun needed until SAFE-STABLE decision; use remaining local source messages with temporary 6-month cutoff. Never change dates or reset evidence. SAFE-STABLE remains gated on actual acceptance, not CI alone.

## Локальный тест (только выделенный тестовый POP3 PST)

Никаких изменений GPO или серверного PST. Остановить другие архиваторы, сохранить резервную копию PST и журналов, Outlook открыт с прежним профилем. Не возвращать ранее перемещённые письма, не менять системную дату. Использовать прежний $opts с SourcePst/ProfileName; для временной выборки 6 месяцев. Перед любым тестом прерывания убедиться, что ARCH4.pending отсутствует; если есть, сначала RecoverOnly.

### 1. Read-only ID parity

~~~powershell
.\Core\Diagnostics\Test-OPAARCH8e8SourceParity.ps1 -SourcePst $opts.SourcePst -ProfileName $opts.ProfileName | Format-List
~~~

ObservedEntryIdParity — наблюдаемые наборы ID равны; ParityNotEstablished — исследовать счётчики, не считать автоматически потерей. Сравнение не сертифицирует date/rank parity; отдельное испытание стабильной выборки требуется. Не выполнять при активном перемещении/синхронизации.

### 2. Контролируемое прерывание на 10 письмах

Параметр InterruptAfterReturned существует только для короткого режима: не передавать ConfirmDevLongArchive, MaxBatches=1, BatchSize=10. Supervisor может сам завершить восстановление, если Outlook доступен. Не обещать, что pending останется после этой команды.

~~~powershell
$short = @{
    SourcePst = $opts.SourcePst
    ProfileName = $opts.ProfileName
    ConfirmTestArchive = $true
    ConfirmLiveOutlookVerification = $true
    OlderThanMonths = 6
    ArchiveGrouping = 'YearQuarter'
    IncludeRootMail = $true
    BatchSize = 10
    MaxBatches = 1
    InterruptAfterReturned = 3
}
$r = .\Invoke-OPALiveArchiveBatches.ps1 @short
$r | Format-List
$r.LastRecovery | Format-List
if($r.LastRecovery){
    .\Core\Diagnostics\Test-OPAARCH8e8RecoveryEvidence.ps1 -LogDirectory $r.LogDirectory -TransactionId $r.LastRecovery.TransactionId | Format-List
}
~~~

### 3. Отдельное восстановление существующей pending

Не передавать параметры новой выборки в RecoverOnly. Для long pending требуется ConfirmDevLongArchive. Убедиться, что прежний worker действительно завершился, не завершать его автоматически.

~~~powershell
$recover = @{
    SourcePst = $opts.SourcePst
    ProfileName = $opts.ProfileName
    ConfirmTestArchive = $true
    ConfirmLiveOutlookVerification = $true
    ConfirmDevLongArchive = $true
    RecoverOnly = $true
}
$r = .\Invoke-OPALiveArchiveBatches.ps1 @recover
$r | Format-List
if($r.LastRecovery){
    .\Core\Diagnostics\Test-OPAARCH8e8RecoveryEvidence.ps1 -LogDirectory $r.LogDirectory -TransactionId $r.LastRecovery.TransactionId | Format-List
}
~~~

### 4. Естественные прерывания

На тестовом PST использовать копию $opts, BatchSize=500, MaxBatches=1, OlderThanMonths=6, ConfirmDevLongArchive. Каждый сценарий отдельно: закрыть Outlook обычным способом в ходе партии; открыть Outlook вручную; после завершения старого worker выполнить RecoverOnly; затем новая партия. Повторить с закрытием консоли supervisor (дочерний worker может продолжать работу, дождаться его выхода, не запускать параллельный Move); затем с выходом из тестового сеанса. Не убивать Outlook принудительно. Состояние PendingCleared, отсутствие повторных Move, Verified=Reconciled=Indexed и Planned=Verified+Deferred+Unprocessed проверять по каждому восстановлению; если pending нет, не считать это самостоятельным доказательством успешного recovery. При ошибках передать полный ZIP и не менять историю.

### 5. Планировщик и обновление

Только согласованный отдельный тестовый RDS/домен с защищённой установкой. Обычная локальная ручная архивация не регистрирует задание и не проверяет GPO. В согласованном scope использовать Install-OPADomain.ps1 с прежними параметрами и -PeriodicMinutes 30, сначала -WhatIf; не применять к действующему серверу до решения оператора. Перелогиниться обычным участником группы. Проверить exact SID task, InteractiveToken, LeastPrivilege, IgnoreNew, PT0S, повтор 30 минут, запуск при входе, закрытый Outlook (exit 40) и возобновление после его открытия. Убедиться, что старый ручной task не работает; не удалять его автоматически. Проверить логон-диагностику, фактические повторные запуски и стоимость повторного Held review; при отказе регистрации штатный fallback не означает periodic PASS. Для обновления при сохранённой pending: старый worker должен выйти, сохранить все файлы, выполнить Update, затем RecoverOnly/Auto с текущей версией. Проверить восстановление и отсутствие дубликатов. Не менять срок серверной архивации 12 месяцев.

SAFE-STABLE — после рассмотрения фактических результатов, а не автоматический переход после CI.
