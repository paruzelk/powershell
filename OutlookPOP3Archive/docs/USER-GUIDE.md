# Руководство пользователя — SAFE-STABLE

SAFE-STABLE — зафиксированная версия Safe для согласованных локальных и RDS POP3-развёртываний. Сохраняются явные ConfirmDev/ConfirmTest параметры, legacy guard и ProductionReady=False. Это не универсальный production permit и не утверждение о проверке всех возможных сред. См. [область приёмки](SAFE-STABLE.md).

Классический Outlook 2016–2019, Windows PowerShell 5.1 STA. Только явно разрешённый пилот POP3, не IMAP/Exchange, не новый Outlook. Архиватор переносит письма в локальные PST по возрасту и периодам, сохраняет разрешённые папки и проверяет содержимое. 

## Подготовка

1. Скачайте полный ZIP успешного CI, проверьте `Get-FileHash -LiteralPath .\archive.zip -Algorithm SHA256` по .sha256 и распакуйте целиком.
2. Сделайте резервную копию исходных и архивных PST и истории при закрытом Outlook и остановленном архиваторе. Проверьте свободное место для архивов, журналов и резервов. Не используйте сетевые PST.
3. Файл → Настройка учётных записей → Файлы данных: определите POP3 delivery PST и активный профиль. Не выбирайте архив как источник.
4. Откройте Outlook; Win+R → `powershell.exe -NoProfile -STA`, без повышения прав. Перейдите в каталог сборки. Замените вымышленный путь и профиль:

~~~powershell
$pst = 'C:\Users\User\Documents\Outlook Files\user@example.com.pst'
$profile = 'Outlook'
.\Core\Diagnostics\Test-OPAOutlookContext.ps1 | Format-List
.\Get-OPAArchiveRootInventory.ps1 -SourcePst $pst -ProfileName $profile
~~~

Для инвентаризации всего дерева Get-OPAArchiveMessageInventory.ps1 с теми же ключами (может занять время). Диагностика не даёт разрешение на Move.

## Ручной режим

~~~powershell
$opts = @{
    SourcePst = $pst
    ProfileName = $profile
    ConfirmTestArchive = $true
    ConfirmLiveOutlookVerification = $true
    ConfirmDevLongArchive = $true
    IncludeRootMail = $true
    OlderThanMonths = 12
    ArchiveGrouping = 'YearQuarter'
    BatchSize = 500
    MaxBatches = 1
}
.\Invoke-OPALiveArchiveBatches.ps1 @opts -WhatIf
$r = .\Invoke-OPALiveArchiveBatches.ps1 @opts
$r | Format-List
$r.LastRecovery | Format-List
~~~

WhatIf проверяет параметры без Outlook и постоянных записей; не прогнозирует точный список писем. Начальный пилот BatchSize=10; после проверки MaxBatches до 100 (0 здесь недопустим). Для 6/3 месяцев поменяйте OlderThanMonths. Year/YearQuarter/YearMonth — год/квартал/месяц. Смена группировки не перераспределяет старые архивы. Контроллер отключает программный лимит архивного PST, но не лимиты Outlook. Outbox, Deleted Items, Drafts, Junk исключены; Sent Items и разрешённые пользовательские папки включены. IncludeRootMail включает корень, IncludeFolderPath ограничивает выборку. Не-MailItem не перемещаются произвольно.

## Auto одного PST

~~~powershell
$auto = @{
    Mode = 'Auto'
    ConfirmDevAutoArchive = $true
    ConfirmDevLongArchive = $true
    LongArchiveSourcePst = $pst
    ProfileName = $profile
    OlderThanMonths = 12
    ArchiveGrouping = 'YearQuarter'
    Limit = 500
    AutoDevMaxBatches = 0
}
.\OutlookPOP3Archive.ps1 @auto -WhatIf
.\OutlookPOP3Archive.ps1 @auto
~~~

0 — без общего лимита партий. Safe durability, age-only, без физической цели размера. Не запускайте параллельно с GPO, ручным контроллером или другим заданием. При закрытии Outlook или logoff не принуждайте перезапуск: после входа и открытия Outlook восстановите историю.

## Архивы и Compact

Архивы рядом с источником, подходящие существующие файлы могут повторно использоваться. При подозрении на коллизию имени не переименовывайте файлы и не сбрасывайте историю. Открытые архивы доступны в дереве Outlook; Файл → Открыть и экспортировать → Открыть файл данных Outlook. Перенос освобождает внутренние блоки, но физический размер исходника не обязан уменьшаться. Для Compact: остановите архиватор, проверьте резервную копию и отсутствие Pending; Файл → Настройка учётных записей → Файлы данных → исходный PST → Параметры → Сжать. Вне рабочего времени; размер/длительность не гарантированы. Не применяйте compact.exe или SCANPST как замену. Не очищайте Удалённые без отдельного решения.

[Администратор](ADMIN-GUIDE.md) · [Диагностика](TROUBLESHOOTING.md) · [CLI](CLI-REFERENCE.md)
