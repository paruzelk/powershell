# FAST6e2f — одна партия на тестовом POP3

Для Windows PowerShell 5.1 STA и уже открытого классического Outlook. Распакуйте артефакт своей разрядности в пустую папку. Выполняйте команды из неё под тем же пользователем. Только для выделенного тестового PST с уже зарегистрированным FastHistory, индексом FAST6e2d и подключёнными проверенными архивами. Сохраните исходные журналы, индекс и атрибуты файлов блокировок. Перезапуск Outlook и повторный импорт не нужны.

## 1. Проверьте план без записи

Используйте прежний набор параметров FAST6e2e или укажите свой тестовый путь и возраст. В примере выбран срок пилота, стандартное значение составляет 12 месяцев.

```powershell
$opts = @{
    SourcePst = 'C:\Test\Mail.pst'
    ProfileName = [Runtime.InteropServices.Marshal]::GetActiveObject('Outlook.Application').Session.CurrentProfileName
    OlderThanMonths = 2
    BatchSize = 500
    ConfirmTestPst = $true
}
$plan = .\Invoke-OPAFast6e2fPilot.ps1 @opts -Verbose
$plan | Format-List Status,Stage,Reason,RouteStatus,Planned,ReadyItems,FolderCreationItems,NewArchiveItems,ReviewItems,SafeIndexMode,LedgerGroups,Pending,PlanDigest,TotalMs
$plan.DestinationStates | Format-List
```

Проверьте PlanReady, Reuse, Pending=False, ReviewItems=0, NewArchiveItems=0 и распределение по кварталам. В предыдущем снимке было 368 готовых писем и 132 письма для нового пути. Числа могут измениться. Если в FAST ещё нет подтверждённых перемещений, начальная партия ограничена 10 письмами.

## 2. Выполните одну проверенную партию

Только на тестовом PST при наличии актуальной резервной копии, с исключённым одновременным запуском Safe и согласием на сокращённую проверку FAST. Скрипт принимает подтверждение оператора, содержимое резервной копии не проверяет. Сверка FAST использует идентификаторы и метаданные. Полной сверки тела и вложений Safe здесь нет.

```powershell
$result = .\Invoke-OPAFast6e2fPilot.ps1 @opts -Execute -ApprovedPlan $plan `
    -ConfirmBackup -ConfirmDirectoryFence -AcceptReducedVerification -Verbose
$result | Format-List
```

Скрипт повторно строит план с прежней границей даты. Если изменились процесс Outlook, снимок, состав партии, индекс, журнал или назначение, получите новый план и проверьте его. Скрипт не подключает и не создаёт PST. Создание недостающих почтовых папок возможно только в подтверждённом архиве. Пустые папки могут остаться при последующем отказе. После подготовки все группы проходят наблюдение до первой записи намерения. Каждая группа переносится отдельно, отката всей партии нет.

При BatchCompleted или CompletedWithSkips проверьте Pending=False и равенство MovedObserved + NotMovedObserved = Planned. Счётчики относятся к текущему вызову. LedgerGroups показывает число подтверждённых групп за всё время. JournalWrites учитывает записи JSON с успешным чтением, без файла блокировки. При BatchStopped сохраните Stage и Reason. Ранее подтверждённые группы остаются в журнале.

## 3. Проверьте восстановление отдельно

При прерывании, RecoveryRequired или Pending=True запускайте только восстановление. Его можно использовать и для контрольной проверки после успешного пилота.

```powershell
$recovery = .\Invoke-OPAFast6e2fPilot.ps1 @opts -RecoverOnly -Verbose
$recovery | Format-List
```

IndependentReceipt означает, что независимый процесс сверил группу и квитанция записана. NoPendingClaim означает отсутствие незакрытого намерения. В обоих случаях WriterLaunches и MoveInvocations равны нулю. При неопределённом результате сохраните журнал и причину отказа. Не удаляйте файлы, не повторяйте перенос вслепую. Подтверждённые неперенесённые письма снова допускаются к отбору через 30 минут.

Индекс Safe привязан к пользователю и метаданным локальной истории. При неизменных метаданных подмена содержимого исходных журналов может остаться незамеченной. Доверенный локальный каталог, без Auto, RDS и GPO. ProductionReady=False.
