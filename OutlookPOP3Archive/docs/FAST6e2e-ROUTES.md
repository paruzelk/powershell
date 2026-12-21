# FAST6e2e — проверка назначения без переноса

Распаковать сборку нужной разрядности в пустую папку. Запускать из неё в Windows PowerShell 5.1 STA под тем же пользователем, с открытым классическим Outlook и тестовым POP3. Указать свой путь к тестовому PST. Сохранить журналы FAST и Safe, ARCH4.lease, ранее созданный индекс FAST6e2d и подключённые архивы. Если остался прежний $opts, достаточно последних трёх строк.

```powershell
$opts = @{
    SourcePst = 'C:\Test\Mail.pst'
    ProfileName = [Runtime.InteropServices.Marshal]::GetActiveObject('Outlook.Application').Session.CurrentProfileName
    OlderThanMonths = 2
    BatchSize = 500
    ConfirmTestPst = $true
}
$r = .\Invoke-OPAFast6e2eRoutes.ps1 @opts -Verbose
$r | Select-Object -Property * -ExcludeProperty Samples,Groups,DestinationStates | Format-List
$r.DestinationStates | Format-List
```

В смешанном каталоге ожидается SafeIndexMode=Reuse, SafeHistoryRead=False и CacheWrites=0. При отсутствии индекса диагностика не запускает импорт. Проверка метаданных старых журналов не выявляет подмену содержимого при полном сохранении этих метаданных. В чистой конфигурации без истории Safe импорт не нужен.

Один процесс чтения дважды строит план с учётом частей PST на диске. Для существующего архива нужны подтверждение из индекса Safe, однозначное подключение в Outlook вне хранилищ доставки и контрольное письмо. Отдельный нативный наблюдатель однократно сверяет сообщения для каждой подтверждённой группы с существующей папкой. Второй проход сверяет план, источник, привязку папки либо ближайшего родителя. Повторного наблюдения каждого письма нет. ObserverMs входит в DestinationCheckMs. Завершение MAPI может занимать значительное время.

При DiagnosticsCompleted с RoutesCheckedReadOnly проверить RouteStatus и DestinationStates. Счётчики ниже показывают количество писем.

| Счётчик | Интерпретация |
|---|---|
| ReadyItems | Все сообщения группы прошли проверку PreclaimMatched. |
| FolderCreationItems | Архив подтверждён, но части пути из MissingSegments пока нет. |
| NewArchiveItems | Плану требуется новая часть PST. |
| ReviewItems | Не удалось подтвердить всю группу. Причина находится в State. |

Сумма четырёх счётчиков должна равняться Planned. При ReviewRequired проверить причины, включая отсутствие индексированного PST, неподключённый архив, непроверенную часть или конфликт. При PreparationRequired отдельно оценить недостающие папки и архивы. При Inconclusive повторить диагностику после стабилизации почты. При Blocked сохранить Stage и Reason. Ничего не удалять и не пересоздавать вручную.

Даже ReadyReadOnly действует только для наблюдавшегося снимка. Сборка не содержит исполняемого файла переноса. Команда не создаёт PST и папки, не подключает архивы, не изменяет историю и не открывает допуск на запись. ProductionReady=False.
