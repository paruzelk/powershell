# FAST6e2c — индекс квитанций FAST в памяти

Только чтение на выделенном тестовом POP3. Пакет не содержит writer. Не удаляйте прежнюю историю и не снимайте защиту ARCH4.lease. Оставьте Outlook запущенным в обычном профиле. Другие архиваторы должны завершить работу до теста.

## Запуск

Распакуйте ZIP под разрядность классического Outlook в отдельную пустую папку. В этой папке запустите Windows PowerShell 5.1 STA в том же сеансе. Укажите путь к тестовому PST. Для сопоставимости с FAST6e2b2 в примере выбраны два месяца и 500 писем. По умолчанию используются 12 месяцев и 500 писем.

```powershell
$opts = @{
    SourcePst = 'C:\Test\Mail.pst'
    ProfileName = [Runtime.InteropServices.Marshal]::GetActiveObject('Outlook.Application').Session.CurrentProfileName
    OlderThanMonths = 2
    BatchSize = 500
    ConfirmTestPst = $true
}
$r = .\Invoke-OPAFast6e2cIndex.ps1 @opts -Verbose
$r | Select-Object -Property * -ExcludeProperty Samples,Groups | Format-List
$r.Samples | Format-Table Pass,Rows,OlderOrdinary,MovedExcluded,IdentityConflicts,RetryCooldown,RetryDue,Eligible,Planned,SelectionMs,PlanMs -AutoSize
$r.Groups | Format-Table Year,Quarter,Part,Items,DateModes
```

## Как читать результат

- В каталоге с FastHistory проверяются три блокировки, защита ARCH4.lease, привязка владельца к PST, профилю и хранилищу. Одна загрузка цепочки групп за запуск даёт IndexLoads=1. Проверка владельца повторяется, метаданные файлов сверяются в конце. В чистом каталоге без архивов и истории индекс пуст и IndexLoads=0. Существующий каталог транзакций без FastHistory блокирует этот тест.
- Сохраняются идентификаторы источника, ключи поиска и уникальные идентификаторы назначения в пределах хранилища. Подробности повтора хранятся только для последнего NotMovedObserved. MovedObserved и NotMovedObserved в сводке считаются по квитанциям за всё время. RetryRecords отражает текущее состояние.
- До отбора партии исключаются подтверждённые переносы и конфликты идентификаторов. Точное совпадение после NotMovedObserved допускается к планированию через 30 минут. Время проверки фиксируется на всю серию. В выборке уже перенесённых писем может не остаться, поэтому MovedExcluded=0 допустимо при ненулевом IndexedIds.
- DiagnosticsCompleted и FiveMatchingIndexedPlans означают пять совпавших планов одной партии через один процесс. Проверяйте ShutdownVerified=True, WriterPermit=False, MoveInvocations=0 и JournalWrites=0. Inconclusive означает изменение снимка или плана. При RecoveryRequired нужна отдельная сверка средствами исходного пилота FAST6e2. Не повторяйте Move вслепую.
- SafeHistoryRead=False. Старые исключения Safe ещё не импортированы. Размещение моделируется для новых архивов, существующие назначения не проверяются. Серия не подтверждает готовность к записи. Результат нельзя использовать как разрешение на перенос.
