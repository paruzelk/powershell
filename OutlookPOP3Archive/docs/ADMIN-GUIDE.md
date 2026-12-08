# Руководство администратора — SAFE-STABLE

SAFE-STABLE — зафиксированная версия Safe для согласованных локальных и RDS POP3-развёртываний. Сохраняются явные ConfirmDev/ConfirmTest параметры, legacy guard и ProductionReady=False. Это не универсальный production permit и не утверждение о проверке всех возможных сред. См. [область приёмки](SAFE-STABLE.md).

Административное развёртывание отдельно от пользовательского запуска. Архиватор не от SYSTEM и не elevated; Outlook и архиватор в одном интерактивном пользовательском сеансе. Для автономного сервера/ПК используйте Auto из USER-GUIDE.md; планировщик — InteractiveToken, LeastPrivilege, IgnoreNew, без пароля и принудительного завершения. Не совмещайте независимые автозапуски.

## RDS/AD

Требуются AD/GroupPolicy modules, права на OU/группу/GPO и Kerberos WinRM, RDS Session Host, настроенный классический Outlook. Установщик не включает WinRM/RDS и не меняет loopback. Отдельная группа и явная OU/хосты. Пилот — один разрешённый пользователь с резервной копией. Вымышленный домен:

~~~powershell
$deploy = @{
    Domain = 'example.com'
    TargetOU = 'OU=RDS,OU=Servers,DC=example,DC=com'
    ComputerName = 'RDS01'
    GroupName = 'POP3Archive'
    GpoName = 'RDS - Outlook POP3 Archive (Pilot)'
    OlderThanMonths = 12
    ArchiveGrouping = 'YearQuarter'
    BatchSize = 500
    AutoDevMaxBatches = 1
    OutlookWaitMinutes = 20
    ConfirmDomainDeployment = $true
}
.\Install-OPADomain.ps1 @deploy -Mode Install -WhatIf
$d = .\Install-OPADomain.ps1 @deploy -Mode Install -Confirm:$false
$d | Format-List
$d.HostResults | Format-List
~~~

DeploymentConfigured / RuntimeInstalled на всех хостах. WhatIf — план, не доказательство доступа WinRM. Добавьте согласованного пилота: `Add-ADGroupMember -Identity POP3Archive -Members pilotuser -Server example.com`. Токен обновляется при новом входе. На RDS:

~~~powershell
gpupdate /target:computer /force
Get-ItemProperty 'HKLM:\SOFTWARE\Policies\OutlookPOP3Archive' | Format-List
Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer\Run'
~~~

Runtime в Program Files\OutlookPOP3Archive, launcher в Program Files\OutlookPOP3Archive-Logon. GPO Apply на выбранных компьютерах, проверка группы по SID токена до COM. Новый вход запускает скрытую обёртку. Не член группы — 41. Для полного режима AutoDevMaxBatches=0 и Update. Unlimited group Auto может ждать Outlook без начального дедлайна; OutlookWaitMinutes применяется к ограниченному запуску.

## Обслуживание

~~~powershell
.\Install-OPADomain.ps1 @deploy -Mode Audit | Format-List
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
    Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -like '*OutlookPOP3Archive*' } |
    Select-Object ProcessId,SessionId,CommandLine
~~~

Дождитесь завершения всех процессов, не убивайте Move worker. При наличии ARCH4.pending сначала восстановите транзакцию установленной версией; обновление при Pending не принято. Сохраните резервную копию PST/истории. Сохраните идентичность области (домен, OU, набор хостов, группа/GPO) и параметры возраста/партии/лимита.
~~~powershell
.\Install-OPADomain.ps1 @deploy -Mode Update -WhatIf
$d = .\Install-OPADomain.ps1 @deploy -Mode Update -Confirm:$false
$d.HostResults | Format-List
~~~

Repair — управляемое развёртывание той же области, не ремонт PST. Audit — чтение, не требует подтверждения записи. Disable выключает управляемый запуск; Uninstall удаляет активный маркированный runtime, сохраняет PST, историю, группу, GPO и отключённый launcher. Все изменения сначала WhatIf, затем gpupdate. PartialDeployment/Failed — не продолжать запуск до выяснения. PreviousRuntime — резерв программы, не автоматическое разрешение отката reader на несовместимую историю. Не удалять журналы и не откатывать PST без отдельного согласования.

## Периодический режим (не принят на RDS)

Опционально -PeriodicMinutes 30 при Update, сначала WhatIf. При новом входе launcher регистрирует интерактивное задание SID/DeploymentId. При Outlook absent код 40, повтор на следующем триггере. 0 возвращает logon; отсутствие ключа сохраняет политику. Не совмещать с ручной GPP-задачей. Реальная регистрация стандартным пользователем ещё требует проверки.

## Планировщик

~~~powershell
Get-ScheduledTask | Where-Object TaskName -like 'OutlookPOP3Archive*' |
    Select-Object TaskName,State,Principal,Actions
$task = 'OutlookPOP3Archive-Manual-pilotuser' # уже созданная задача
Get-ScheduledTaskInfo -TaskName $task
Start-ScheduledTask -TaskName $task
~~~

Запуск при существующем интерактивном сеансе пользователя. Проверяйте путь/Principal. Disable-ScheduledTask предотвращает будущие запуски, не завершает Move безопасно. Stop-ScheduledTask может прервать worker — только при необходимости, с последующим recovery. New-OPARdsTaskPlan.ps1 создаёт отключённое определение, не регистрирует. [CLI](CLI-REFERENCE.md) · [Диагностика](TROUBLESHOOTING.md).
