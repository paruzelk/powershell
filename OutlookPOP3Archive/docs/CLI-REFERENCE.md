# Справочник CLI — SAFE-STABLE

SAFE-STABLE — зафиксированная версия Safe для согласованных локальных и RDS POP3-развёртываний. Сохраняются явные ConfirmDev/ConfirmTest параметры, legacy guard и ProductionReady=False. Это не универсальный production permit и не утверждение о проверке всех возможных сред. См. [область приёмки](SAFE-STABLE.md).

Windows PowerShell 5.1 STA. Ниже точные объявления параметров из исходника: ValidateRange/ValidateSet задают границы, Mandatory — обязательность, = значение по умолчанию; switch по умолчанию False. Объявленный параметр не означает допустимость в любом режиме. Используйте [USER-GUIDE](USER-GUIDE.md) и [ADMIN-GUIDE](ADMIN-GUIDE.md). Остальные исторические Invoke-ARCH*, WorkerPilot и экспериментальные диагностики — разработческие, не штатные операции. Для полного машинного синтаксиса конкретного файла: `Get-Command .\OutlookPOP3Archive.ps1 -Syntax` или `Get-Help .\OutlookPOP3Archive.ps1 -Full`. Help legacy может быть неполным; ограничения кода приоритетны.

## Совместимость и ограничения

- LiveArchiveBatches: обязательные SourcePst/ProfileName и обе Confirm; >10 требует ConfirmDevLongArchive; InterruptAfterReturned только короткий тест 1..BatchSize-1, MaxBatches=1, без long/recovery. RecoverOnly запрещает ключи новой архивации. MaxBatches 1..100. RetryDelaySeconds — базовая задержка; WorkerTimeoutSeconds не убивает worker.
- Main Auto: ConfirmDevAutoArchive, для long также ConfirmDevLongArchive и точный LongArchiveSourcePst или RdsArchiveGroupSid в Quiet group mode, не оба. Limit=0 выбирает cap 10 или 500. AutoDevMaxBatches=0 только long; default long при отсутствии ключа 0. Возраст >=1, grouping не None; Safe, DisableStoragePolicy и DisableArchivePstSizeLimit обязательны, автоматически устанавливаются. Allowlist Auto в коде; нельзя использовать ArchiveDeletedItems/ArchiveDrafts/ArchiveJunk/IgnoreAge. Legacy Fast durability и storage watermarks не означают Fast MAPI и не являются параметрами штатного long Auto. Archive/Resume без явного DEV consent закрыты. Прямой worker не заменяет supervisor.
- Invoke-OPAAutoDev: короткий Quiet тест всех обнаруженных POP3; согласие на все; не для выбора одного PST. Invoke-OPARdsAutoDev: фиксированный ExpectedUserSid для ограниченного пилота (без явных BatchSize/OutlookWaitMinutes/ArchiveGroupSid); групповой ConfirmDevGpoArchive + ArchiveGroupSid, без ExpectedUserSid, default unlimited если AutoDevMaxBatches не задан.
- Install-OPADomain: ComputerName или AllComputersInOU, не оба; явный TargetOU для изменений; WhatIf/Audit допускает обнаружение OU без выбора. ConfirmDomainDeployment для записи. GroupOU только создание группы. PeriodicMinutes 0/30 при явном указании, отсутствие сохраняет старое.
- Invoke-OPAArchiveBatches — исторический контроллер с ConfirmOutlookRestart; НЕ использовать в штатном Safe. HistoricalThreat/WorkerPilot и другие прежние эксперименты не разрешены для пользовательской почты.
- Quiet/RDS: 0 завершение/исчерпание, 10 частичный результат, 20 блокировка согласно результату Auto, 30 ошибка/контекст, 40 Outlook отсутствует/не готов, 41 вне группы. Task LastTaskResult — код обёртки, не число писем. WhatIf выдаёт NoOutlookOrPersistentWrites, у Install план AD/GPO. Статусы в TROUBLESHOOTING.md.

## Основные точки входа

### Invoke-OPALiveArchiveBatches.ps1

~~~powershell
param(
    [Parameter(Mandatory=$true)][string]$SourcePst,
    [Parameter(Mandatory=$true)][string]$ProfileName,
    [switch]$ConfirmTestArchive,[switch]$ConfirmLiveOutlookVerification,
    [ValidateRange(1,500)][int]$BatchSize=10,
    [switch]$ConfirmDevLongArchive,
    [ValidateRange(1,100)][int]$MaxBatches=1,
    [ValidateRange(1,1200)][int]$OlderThanMonths=12,
    [ValidateSet('Year','YearQuarter','YearMonth')][string]$ArchiveGrouping='YearQuarter',
    [string[]]$IncludeFolderPath,[switch]$IncludeRootMail,
    [ValidateRange(1,10)][int]$MaxResumeAttempts=3,
    [ValidateRange(5,300)][int]$RetryDelaySeconds=5,
    [ValidateRange(30,3600)][int]$WorkerTimeoutSeconds=600,
    [ValidateRange(0,9)][int]$InterruptAfterReturned=0,
    [switch]$RecoverOnly,[switch]$WhatIf
)
~~~

### OutlookPOP3Archive.ps1

~~~powershell
param(
    [ValidateSet('Auto','Analyze','Plan','Archive','Resume')]
    [string]$Mode = 'Analyze',

    # ARCH7e DEV Auto only: every discovered POP3 PST must be approved for testing.
    [switch]$ConfirmDevAutoArchive,
    [switch]$ConfirmDevLongArchive,
    [string]$LongArchiveSourcePst,
    [string]$RdsArchiveGroupSid,
    [ValidateRange(0,100)][int]$AutoDevMaxBatches=100,
    [switch]$Quiet,
    [ValidateRange(0,300)][int]$AutoBatchDelaySeconds=2,
    [ValidateRange(5,300)][int]$AutoRecoveryDelaySeconds=5,
    [ValidateRange(1,3650)][int]$AutoLogRetentionDays=30,

    [string]$ProfileName,
    [string]$Transaction,

    # ARCH4 DEV: explicitly selected test POP3 PST; Archive + reconciliation-only Resume.
    [string]$SourcePst,
    [switch]$ConfirmTestArchive,
    [switch]$ConfirmLiveOutlookVerification,
    [switch]$RecoverLiveInterrupted,
    [ValidateRange(0,9)][int]$ARCH7dInterruptAfterReturned=0,
    [switch]$ConfirmComplexAttachments,
    [string[]]$IncludeFolderPath,
    [switch]$IncludeRootMail,
    [string]$ImportDeferredTransaction,
    [string]$HistoricalThreatEntryId,
    [string]$HistoricalDetectionId,
    [string]$HistoricalAttachmentName,
    [switch]$RecoverInterrupted,
    [ValidateRange(1,500)][int]$ExpectedInterruptedPlanned,
    [ValidateRange(1,500)][int]$ExpectedInterruptedReturned,
    [switch]$WhatIf,
    [switch]$VerboseItems,

    [ValidateRange(0,2147483647)]
    [int]$Limit = 0,

    [ValidateSet('None','Year','YearQuarter','YearMonth')]
    [string]$ArchiveGrouping = 'YearQuarter',

    [ValidateRange(0,1200)]
    [int]$OlderThanMonths = 12,

    [ValidateRange(0.1,1000)]
    [double]$SourcePstHighWatermarkGB = 40,

    [ValidateRange(0.1,1000)]
    [double]$SourcePstTargetSizeGB = 35,

    [switch]$DisableStoragePolicy,

    [ValidateRange(0.01,1000)]
    [double]$MaxArchivePstSizeGB = 10,

    [switch]$DisableArchivePstSizeLimit,

    [ValidateRange(0,100)]
    [double]$SafetyMarginGB = 0.5,

    [switch]$ArchiveDeletedItems,

    [switch]$ArchiveDrafts,

    # Junk is excluded by default. Explicit opt-in may archive junk mail.
    [switch]$ArchiveJunk,

    # Archive without a date cutoff requires an explicit acknowledgement.
    [switch]$IgnoreAge,

    [ValidateRange(1,100)][int]$AutoMaxResumeAttempts = 3,

    # Journal durability:
    #   Fast - Flush(false) per move, Flush(true) at batch boundaries (25).
    #          Fastest. A process kill is survivable; an OS/power failure may
    #          lose the last few journal writes that are still cached.
    #   Safe - Flush(true) after every journal append. Minimizes the window
    #          of journal loss on OS/power failure; does not eliminate it
    #          (loss at storage device, controller or filesystem layer is
    #          outside the application's guarantee).
    [ValidateSet('Fast','Safe')]
    [string]$DurabilityMode = 'Fast',

    # Retention for Auto-mode cleanup of stale transaction files.
    # Only Completed checkpoints older than this many days are removed.
    # Failed, unknown, corrupt and unsupported states and orphan journals
    # are retained for recovery and manual diagnosis.
    [ValidateRange(1,3650)]
    [int]$TransactionRetentionDays = 7,

    # Disable automatic transaction cleanup in Auto mode.
    [switch]$DisableTransactionCleanup,

    # Minimum batch used by Auto target-driven sizing. Kept at 50 for
    # backward-compatible behaviour; administrators can lower it when
    # physical source/target margins are tight.
    [ValidateRange(1,100000)]
    [int]$AutoTargetMinimum = 50,

    # Stop Auto after consecutive verified batches without logical removal.
    [ValidateRange(1,1000)]
    [int]$AutoMaxEmptyBatches = 2,
    # 2.6.5 read-only Archive/Resume Worker canary; exits before COM or PST changes.
    [switch]$WorkerPilot,
    [switch]$ConfirmDevWorkerPilot,
    [ValidateRange(1,1)][int]$WorkerPilotMaxOperations = 1,
    [ValidateRange(1,30)][int]$WorkerPilotTimeoutSeconds = 10,
    [switch]$WorkerPilotKeepArtifacts,
    # BW2: isolated read-only probe for ONE previously created synthetic fixture.
    [switch]$WorkerPilotProbeSynthetic,
    [string]$WorkerPilotRunId = '',
    [string]$WorkerPilotSourcePst = '',
    # BW2c: explicit size consent only for one read-only synthetic probe.
    [switch]$WorkerPilotConfirmSourceSizeDifference,
    [long]$WorkerPilotExpectedSourceSizeBytes = 0,
    # BW4a OPTION B: explicit read-only one-Intent quarantine preflight.
    [switch]$WorkerPilotReviewHistoricalFence,
    [string]$WorkerPilotExpectedHistoricalJournalSha256 = '',
    [switch]$WorkerPilotReviewPerItemFence,
    [string]$WorkerPilotPrimaryPath = '',
    [string]$WorkerPilotIndependentPath = '',
    # BW4c: explicitly attach to already-running Outlook and read one exact mail twice.
    [switch]$WorkerPilotReviewOutlookPerItem,
    [string]$WorkerPilotCandidateFolderEntryId = '',
    [string]$WorkerPilotCandidateEntryId = '',
    [ValidateRange(1,5000)][int]$WorkerPilotMaxFolderItems = 1000,
    # BW4d: independent read-only journal replay audit around existing BW4c Outlook capture.
    [switch]$WorkerPilotReviewHistoryReplay,
    # BW4e: explicitly pin an already observed disposable candidate; never a Worker/Move permit.
    [switch]$WorkerPilotReviewFreshSynthetic,
    [string]$WorkerPilotCandidateReviewId = '',
    [string]$WorkerPilotExpectedCandidateInternetMessageId = '',
    [string]$WorkerPilotExpectedCandidateSearchKeySha256 = '',
    [string]$WorkerPilotExpectedCandidateContentFingerprintSha256 = '',
    # BW4e2: explicit large-folder exact InternetMessageId DASL Restrict read-only path.
    [switch]$WorkerPilotUseTargetedMessageIdReadOnly,
    # BW4f: exact operator-disposable subject/body scope after full BW4e2 read-only audit.
    [switch]$WorkerPilotReviewFreshFixtureScope,
    [string]$WorkerPilotExpectedFreshTestId = ''
)
~~~

### Invoke-OPAAutoDev.ps1

~~~powershell
param(
    [switch]$ConfirmDevAutoArchive,
    [string]$ProfileName,
    [ValidateRange(1,10)][int]$Limit=10,
    [ValidateRange(1,100)][int]$AutoDevMaxBatches=100,
    [ValidateRange(1,1200)][int]$OlderThanMonths=12,
    [ValidateSet('Year','YearQuarter','YearMonth')][string]$ArchiveGrouping='YearQuarter',
    [ValidateRange(0,300)][int]$AutoBatchDelaySeconds=2,
    [ValidateRange(5,300)][int]$AutoRecoveryDelaySeconds=5,
    [ValidateRange(1,10)][int]$AutoMaxResumeAttempts=3,
    [ValidateRange(1,3650)][int]$AutoLogRetentionDays=30,
    [switch]$WhatIf
)
~~~

### Invoke-OPARdsAutoDev.ps1

~~~powershell
param(
    [switch]$ConfirmDevAutoArchive,
    [string]$ExpectedUserSid,
    [switch]$ConfirmDevGpoArchive,
    [string]$ArchiveGroupSid,
    [ValidateRange(0,60)][int]$OutlookWaitMinutes=20,
    [ValidateRange(1,500)][int]$BatchSize=500,
    [ValidateRange(0,100)][int]$AutoDevMaxBatches=1,
    [ValidateRange(1,1200)][int]$OlderThanMonths=12,
    [ValidateSet('Year','YearQuarter','YearMonth')][string]$ArchiveGrouping='YearQuarter',
    [switch]$WhatIf
)
~~~

### New-OPARdsTaskPlan.ps1

~~~powershell
param(
    [switch]$ConfirmDevAutoArchive,
    [string]$InstallDirectory=$PSScriptRoot,
    [ValidateRange(0,30)][int]$LogonDelayMinutes=2,
    [ValidateRange(1,100)][int]$AutoDevMaxBatches=1,
    [ValidateRange(1,1200)][int]$OlderThanMonths=12,
    [ValidateSet('Year','YearQuarter','YearMonth')][string]$ArchiveGrouping='YearQuarter',
    [string]$DailyAt=''
)
~~~

### Install-OPADomain.ps1

~~~powershell
param(
    [ValidateSet('Install','Update','Repair','Audit','Disable','Uninstall')][string]$Mode='Install',
    [string]$Domain,
    [string]$TargetOU,
    [string[]]$ComputerName,
    [switch]$AllComputersInOU,
    [ValidatePattern('^[A-Za-z0-9_.-]{1,20}$')][string]$GroupName='POP3Archive',
    [string]$GroupOU,
    [string]$GpoName='RDS - Outlook POP3 Archive (Pilot)',
    [ValidateRange(1,1200)][int]$OlderThanMonths=12,
    [ValidateSet('Year','YearQuarter','YearMonth')][string]$ArchiveGrouping='YearQuarter',
    [ValidateRange(1,500)][int]$BatchSize=500,
    [ValidateRange(0,100)][int]$AutoDevMaxBatches=0,
    [ValidateRange(0,60)][int]$OutlookWaitMinutes=20,
    [ValidateSet(0,30)][int]$PeriodicMinutes,
    [switch]$ConfirmDomainDeployment
)
~~~

### Invoke-OPAArchiveBatches.ps1

~~~powershell
param(
    [Parameter(Mandatory=$true)][string]$SourcePst,
    [Parameter(Mandatory=$true)][string]$ProfileName,
    [switch]$ConfirmTestArchive,
    [switch]$ConfirmOutlookRestart,
    [ValidateRange(1,500)][int]$BatchSize=500,
    [ValidateRange(1,2147483647)][int]$MaxMessages=10000,
    [ValidateRange(1,100000)][int]$MaxBatches=100,
    [ValidateRange(0,1200)][int]$OlderThanMonths=12,
    [ValidateSet('None','Year','YearQuarter','YearMonth')][string]$ArchiveGrouping='YearQuarter',
    [string[]]$IncludeFolderPath,
    [switch]$IncludeRootMail,
    [switch]$IgnoreAge,
    [switch]$ConfirmComplexAttachments,
    [ValidateRange(0.01,1000)][double]$MaxArchivePstSizeGB=10,
    [ValidateRange(0,100)][double]$SafetyMarginGB=0.5,
    [switch]$DisableArchivePstSizeLimit,
    [ValidateRange(5,300)][int]$RestartTimeoutSeconds=60,
    [ValidateSet('Continue','Stop')][string]$SkipPolicy='Continue',
    [string]$ImportDeferredTransaction,
    [string]$HistoricalThreatEntryId,
    [string]$HistoricalDetectionId,
    [string]$HistoricalAttachmentName,
    [string]$RecoverTransaction,
    [switch]$RecoverInterrupted,
    [ValidateRange(1,500)][int]$ExpectedInterruptedPlanned,
    [ValidateRange(1,500)][int]$ExpectedInterruptedReturned,
    [switch]$WhatIf
)
~~~

## Диагностические точки входа

Все следующие команды имеют указанные обязательные строковые параметры; примеры с вымышленными путями в руководствах. Не запускать параллельно с активной архивацией.

| Файл | Параметры | Назначение |
|---|---|---|
| Get-OPAArchiveRootInventory.ps1 | SourcePst, ProfileName | Инвентаризация корня |
| Get-OPAArchiveMessageInventory.ps1 | SourcePst, ProfileName | Инвентаризация дерева/типов |
| Export-OPADeferredReport.ps1 | SourcePst, ProfileName, OutputDirectory | Экспорт чувствительного отчёта |
| Core/Diagnostics/Test-OPAHeldArchive.ps1 | SourcePst, ProfileName | Повторная проверка Held, без нового Move |
| Core/Diagnostics/Test-OPAARCH8e8SourceParity.ps1 | SourcePst, ProfileName | Read-only EntryID parity, не дата/rank |
| Core/Diagnostics/Test-OPAARCH8e8RecoveryEvidence.ps1 | LogDirectory, TransactionId | Согласованность supervisor trace |
| Core/Diagnostics/Test-OPAOutlookContext.ps1 | SkipRotProbe (switch, False, необязательный) | Контекст; при ключе без COM. Иначе GetActiveObject только при подходящем контексте и одном наблюдаемом Outlook. Не writer permit |

Для диагностики Hold и parity нужен остановленный архиватор, существующая история, доступный Outlook и отсутствие Pending. Для trace нужен конкретный закрытый ARCH7d-run-* и точный TransactionId. Встроенные исторические команды и параметры Main ниже границы DEV не считать эксплуатационным разрешением.
