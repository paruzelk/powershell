# FAST6e2d — разовый импорт истории Safe

Используйте только выделенный тестовый POP3 с уже зарегистрированным FastHistory от FAST6e2 либо чистый тестовый каталог. Outlook должен работать в обычном профиле. Распакуйте ZIP под разрядность классического Outlook в отдельную пустую папку. Работайте из этой папки в Windows PowerShell 5.1 STA и под тем же пользователем. Не запускайте второй архиватор. Не меняйте FastHistory, журналы, архивы и атрибут ARCH4.lease.

## Проверка смешанного каталога

Параметр `-ImportSafeHistory` разрешает однократно создать рядом с исходным PST файл `<имя>.pst.opa-fast-v1.bin`. Сначала проверяются исходные контрольные точки, журнал операций, квитанции, список исключений и соответствие снимку владельца FAST. Первый запуск может занять несколько минут. Кэш содержит идентификаторы источника и назначения, пути к архивам и сроки повторов. Он сжат, защищён Windows DPAPI для текущего пользователя и публикуется после обратного чтения временного файла. Существующий файл не перезаписывается.

```powershell
$opts = @{
    SourcePst = 'C:\Test\Mail.pst'
    ProfileName = [Runtime.InteropServices.Marshal]::GetActiveObject('Outlook.Application').Session.CurrentProfileName
    OlderThanMonths = 2
    BatchSize = 500
    ConfirmTestPst = $true
}
$first = .\Invoke-OPAFast6e2dImport.ps1 @opts -ImportSafeHistory -Verbose
$first | Select-Object -Property * -ExcludeProperty Samples,Groups | Format-List
if ($first.Status -eq 'DiagnosticsCompleted') {
    $next = .\Invoke-OPAFast6e2dImport.ps1 @opts -Verbose
    $first,$next | Format-Table Status,SafeIndexMode,SafeIndexMs,SafeHistoryRead,CacheWrites,SafeMoved,SafeExclusions,PlansCompleted
    $next.Samples | Format-Table Pass,OlderOrdinary,SafeExcluded,SafeMovedExcluded,SafeHeldExcluded,SafeDeferredExcluded,Eligible,Planned
    $next.Groups | Format-Table Year,Quarter,Part,Items
    $first.SafeIndexDigest -eq $next.SafeIndexDigest
}
```

Пример использует два месяца для сравнения с FAST6e2c. По умолчанию отбирается почта старше 12 месяцев. Размер партии по умолчанию 500.

- При первом импорте ожидаются Import, RecordedProofMatched, CacheWrites=1. На повторе — Reuse, SafeHistoryRead=False, ProofReplayStatus=NotRun, CacheWrites=0 и совпадающие отпечатки файла. Содержимое журналов Safe повторно не читается. Имена, длины и время изменения файлов сверяются под блокировками. Изменение содержимого с сохранением метаданных эта проверка не обнаруживает.
- Пять совпавших планов одной партии дают FiveMatchingImportedPlans. Квитанции FAST учитываются отдельно. Подтверждённые, Held и Threat имеют приоритет над Deferred. Повтор допускается к планированию только после исчерпания обычных кандидатов и наступления срока. Категории в истории могут пересекаться.
- Для чистого каталога запустите без ключа импорта. Ожидается Clean и отсутствие кэша. При существующих транзакциях Safe без зарегистрированного владельца FAST эта сборка блокирует планирование.
- При RecoveryRequired нужна сверка незавершённого FAST6e2. При Blocked сохраните вывод Stage, Reason и ProofReplayStatus. Не удаляйте доказательства и не снимайте защиту. При Inconclusive сравните снимки. Повторный запуск использует уже опубликованный индекс, даже если предыдущая серия планов не завершилась.

Сборка моделирует размещение в новых архивах. Текущая доступность архивных папок и содержимое перенесённых писем повторно не проверяются. Запись в PST и журналы не предусмотрена. ProductionReady=False.
