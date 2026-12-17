# FAST6e2a — время планирования POP3

Сборка только для чтения на выделенном тестовом PST. Распакуйте в отдельный пустой каталог. Выберите разрядность классического Outlook, оставьте Outlook открытым в обычном профиле, запустите Windows PowerShell 5.1 STA в том же сеансе. Не запускайте архиваторы одновременно. Подставьте полный путь к исходному PST POP3 и имя профиля. Изменять PST, FastHistory или атрибут ARCH4.lease для теста не требуется. После перехода каталога на Fast не запускайте в нём старый Safe.

```powershell
$opts = @{
    SourcePst = 'C:\Test\Mail.pst'
    ProfileName = 'Outlook'
    ConfirmTestPst = $true
    OlderThanMonths = 2
    BatchSize = 500
}
$r = @( .\Invoke-OPAFast6e2aDiagnostics.ps1 @opts -Mode All -Verbose )
$r | Format-Table Mode,Status,Reason,Planned,TotalMs,LongestPhase,LongestPhasePct -AutoSize
foreach ($x in $r) {
    $x | Format-List Mode,Stage,AttemptCount,NativeRows,NativeCandidates,NativeScans,NativeObservations,SnapshotChange,HistoryFiltered,LedgerGroups,Pending,ProofReplayStatus,ReplayedCheckpoints,ReplayFailedCheckpoints,SnapshotPassMs,MoveInvocations,JournalWrites
    $x.Timings | Format-List *
    $x.ProofBreakdown | Format-List *
    $x.DestinationStates | Format-Table Year,Quarter,Items,ReadyObserved,State
}
```

Можно передать одно имя режима. All последовательно выдаёт три самостоятельных результата с общей границей возраста.

| Режим | Операции | Границы проверки |
|---|---|---|
| FastOnly | Проверка сеанса и POP3, обход папок, один нативный запрос, отбор по дате, группировка и оценка места | Без каталога транзакций, журналов Safe и Fast, двух выборок Safe и проверки назначения. Общие функции классификации папок и маршрутов входят в пакет. Для исключительных строк возможен точечный запрос через Outlook COM. |
| HistoryOnly | Проверка источника, блокировки, проверка владельца и журнала при наличии, инвентаризация файлов PST, два снимка истории и повторная проверка сохранённых записей | Не читает таблицы писем, не планирует и не проверяет назначения. Требуется история с подтверждаемыми контрольными точками. |
| Integrated | Путь планирования FAST6e2 с двумя проходами Safe, нативным чтением, проверкой истории, фильтрацией и наблюдением доступных назначений | Только обычная фаза. До трёх попыток при SafeSnapshotChanged. Отсутствующая папка остаётся FolderMissing. |

DiagnosticsCompleted означает завершённый замер. В FastOnly возможны другие результаты отбора, в том числе ранее исключённые письма. Пустое Planned у HistoryOnly ожидаемо. Для проверки истории при Pending запуск останавливается без восстановления. По умолчанию TimeoutSeconds=120 действует на отдельный нативный вызов. Два чтения истории в All могут занимать несколько минут.

TotalMs измеряет режим от начала обработки параметров до освобождения ресурсов, включая повторы. Загрузка скриптов до запуска режима и форматирование результата снаружи не учитываются. Timings содержит непересекающиеся интервалы в миллисекундах. ProofBreakdown входит в ProofReplayMs, SnapshotPassMs входит в HistorySnapshotMs. NativePreclaimMs выделен из DestinationValidationMs. Ноль возможен для пропущенного этапа. Счётчики вызовов и время суммируются по попыткам, план относится к последней. Последовательные проходы могут использовать прогретый файловый кеш. Сопоставляйте отдельные этапы, не складывайте время режимов для оценки одной партии.

В ZIP только OPAFast6d1Reader.exe и OPAFast6e1Observer.exe из нативных программ. Нет ключей Execute и RecoverOnly. Запись, создание папок, подключение архивов, перенос писем, развёртывание на RDS и GPO не входят в эту проверку. ProductionReady=False.
