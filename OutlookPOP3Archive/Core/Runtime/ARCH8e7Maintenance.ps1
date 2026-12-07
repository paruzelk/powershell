#requires -Version 5.1
# Only user task definition/registration and auxiliary diagnostics. No mail writes.
function Get-OPAARCH8e7LaunchMode {
    param([object]$Policy,[switch]$ScheduledRun,[string]$ActualSid,[string]$TaskUserSid,[string]$TaskDeploymentId)
    $minutes=0
    if($Policy.PSObject.Properties.Name -contains 'PeriodicMinutes'){$minutes=[int]$Policy.PeriodicMinutes}
    if($minutes -notin @(0,30)){throw 'ARCH8e7 invalid periodic policy.'}
    if($ScheduledRun){
        if($minutes -eq 0){return 'Disabled'}
        if($ActualSid -cne $TaskUserSid -or [string]$Policy.DeploymentId -cne $TaskDeploymentId){throw 'ARCH8e7 scheduled identity mismatch.'}
        return 'Scheduled'
    }
    if($TaskUserSid -or $TaskDeploymentId){throw 'ARCH8e7 unexpected scheduled identity.'}
    if($minutes -eq 30){return 'Bootstrap'}
    return 'Logon'
}
function New-OPAARCH8e7TaskDefinition {
    param([string]$UserSid,[string]$DeploymentId,[string]$ProgramFiles,[string]$WindowsDirectory)
    if($UserSid -cnotmatch '^S-1-5-21-\d+-\d+-\d+-\d+$' -or $DeploymentId -cnotmatch '^[a-f0-9]{64}$'){throw 'ARCH8e7 invalid task identity.'}
    foreach($path in @($ProgramFiles,$WindowsDirectory)){
        if($path -notmatch '^[A-Za-z]:\\' -or $path -match '["%\r\n]' -or $path -match '(^|\\)\.\.?($|\\)'){throw 'ARCH8e7 invalid local executable directory.'}
    }
    $boot=Join-Path $ProgramFiles 'OutlookPOP3Archive-Logon'
    $exe=Join-Path $WindowsDirectory 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $entry=Join-Path $boot 'Start-OPAArchiveAtLogon.ps1'
    $argsText='-NoLogo -NoProfile -NonInteractive -STA -WindowStyle Hidden -File "'+$entry+'" -ScheduledRun -TaskUserSid '+$UserSid+' -TaskDeploymentId '+$DeploymentId
    $name='OutlookPOP3Archive-Periodic-'+$DeploymentId+'-'+$UserSid
    $description='OPA ARCH8e7 managed '+$DeploymentId+' '+$UserSid
    $esc={param([string]$Value) [Security.SecurityElement]::Escape($Value)}
    $xml=@"
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><Description>$description</Description></RegistrationInfo>
  <Triggers>
    <CalendarTrigger>
      <Repetition><Interval>PT30M</Interval><Duration>P1D</Duration><StopAtDurationEnd>false</StopAtDurationEnd></Repetition>
      <StartBoundary>2020-01-01T00:00:00</StartBoundary><Enabled>true</Enabled>
      <ScheduleByDay><DaysInterval>1</DaysInterval></ScheduleByDay>
    </CalendarTrigger>
  </Triggers>
  <Principals><Principal id="CurrentUser"><UserId>$UserSid</UserId><LogonType>InteractiveToken</LogonType><RunLevel>LeastPrivilege</RunLevel></Principal></Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>false</AllowHardTerminate>
    <StartWhenAvailable>false</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>true</Enabled><Hidden>true</Hidden>
    <RunOnlyIfIdle>false</RunOnlyIfIdle><WakeToRun>false</WakeToRun>
    <ExecutionTimeLimit>PT0S</ExecutionTimeLimit>
  </Settings>
  <Actions Context="CurrentUser"><Exec><Command>$(& $esc $exe)</Command><Arguments>$(& $esc $argsText)</Arguments><WorkingDirectory>$(& $esc $boot)</WorkingDirectory></Exec></Actions>
</Task>
"@
    [void]([xml]$xml)
    [pscustomobject]@{TaskName=$name;UserSid=$UserSid;Description=$description;Command=$exe;Arguments=$argsText;WorkingDirectory=$boot;TaskXml=$xml;Registered=$false;ProductionReady=$false}
}
function Test-OPAARCH8e7TaskDefinition {
    param([object]$Expected,[string]$TaskXml)
    try{
        $x=([xml]$TaskXml).Task
        $actions=@($x.Actions.ChildNodes | Where-Object NodeType -eq Element)
        $triggers=@($x.Triggers.ChildNodes | Where-Object NodeType -eq Element)
        $principals=@($x.Principals.ChildNodes | Where-Object NodeType -eq Element)
        if($actions.Count -ne 1 -or $actions[0].LocalName -cne 'Exec' -or $triggers.Count -ne 1 -or $triggers[0].LocalName -cne 'CalendarTrigger' -or $principals.Count -ne 1){return $false}
        $p=$principals[0];$a=$actions[0];$t=$triggers[0];$s=$x.Settings
        $actualSid=[string]$p.UserId
        if($actualSid -cnotmatch '^S-1-5-21-\d+-\d+-\d+-\d+$'){$actualSid=([Security.Principal.NTAccount]::new($actualSid)).Translate([Security.Principal.SecurityIdentifier]).Value}
        return ([string]$x.RegistrationInfo.Description -ceq $Expected.Description -and
            $actualSid -ceq $Expected.UserSid -and [string]$p.LogonType -ceq 'InteractiveToken' -and
            [string]$p.RunLevel -cin @('','LeastPrivilege') -and [string]$a.Command -ieq $Expected.Command -and
            [string]$a.Arguments -ceq $Expected.Arguments -and [string]$a.WorkingDirectory -ieq $Expected.WorkingDirectory -and
            [string]$t.Repetition.Interval -ceq 'PT30M' -and [string]$t.Repetition.Duration -cin @('P1D','PT24H') -and
            [string]$t.Repetition.StopAtDurationEnd -cin @('','false') -and [string]$t.ScheduleByDay.DaysInterval -ceq '1' -and
            [string]$t.Enabled -cin @('','true') -and -not $t.EndBoundary -and
            [string]$s.MultipleInstancesPolicy -cin @('','IgnoreNew') -and [string]$s.ExecutionTimeLimit -ceq 'PT0S' -and
            [string]$s.AllowHardTerminate -ceq 'false' -and [string]$s.Enabled -cin @('','true') -and
            [string]$s.AllowStartOnDemand -cin @('','true') -and [string]$s.Hidden -ceq 'true' -and
            [string]$s.StopIfGoingOnBatteries -ceq 'false' -and [string]$s.DisallowStartIfOnBatteries -ceq 'false' -and
            -not $s.RestartOnFailure)
    }catch{return $false}
}
function Test-OPAARCH8e7MissingTask {
    param([Exception]$Exception)
    for($e=$Exception;$null -ne $e;$e=$e.InnerException){
        if($e.HResult -eq -2147024894){return $true}
    }
    return $false
}
function Invoke-OPAARCH8e7PeriodicTask {
    param([object]$Definition)
    # TASK_CREATE=2, TASK_LOGON_INTERACTIVE_TOKEN=3. Never overwrite a collision.
    $service=$null;$folder=$null;$task=$null;$running=$null
    try{
        try{
            $service=New-Object -ComObject 'Schedule.Service'
            $service.Connect()
            $folder=$service.GetFolder('\')
            try{$task=$folder.GetTask([string]$Definition.TaskName)}
            catch{if(-not (Test-OPAARCH8e7MissingTask -Exception $_.Exception)){throw}}
            if($null -eq $task){
                $task=$folder.RegisterTask([string]$Definition.TaskName,[string]$Definition.TaskXml,2,[string]$Definition.UserSid,$null,3,$null)
            }
            if($null -eq $task -or -not (Test-OPAARCH8e7TaskDefinition -Expected $Definition -TaskXml ([string]$task.Xml))){throw 'ARCH8e7 task collision or definition readback differs.'}
            if(-not [bool]$task.Enabled){throw 'ARCH8e7 registered task disabled.'}
        }catch{return [pscustomobject]@{Status='FallbackLogon';HResult=$_.Exception.HResult}}
        # Do not fall back after Run, whose response could be lost. Existing
        # dispatcher mutex and directory leases protect across launch methods.
        if([int]$task.State -ne 4){$running=$task.Run($null)}
        return [pscustomobject]@{Status='TaskDispatched';HResult=0}
    }finally{
        foreach($obj in @($running,$task,$folder,$service)){if($null -ne $obj){try{[void][Runtime.InteropServices.Marshal]::ReleaseComObject($obj)}catch{}}}
    }
}
function Remove-OPAARCH8e7AuxiliaryDiagnostics {
    param([string]$Directory,[ValidateSet('Quiet','Launcher')][string]$Kind,
          [ValidateRange(1,3650)][int]$SuccessDays=30,[ValidateRange(1,3650)][int]$ErrorDays=90,
          [datetime]$NowUtc=[datetime]::UtcNow)
    $expectedName=if($Kind -ceq 'Quiet'){'OutlookPOP3Archive-ARCH7f'}else{'OutlookPOP3Archive-Logon'}
    $full=[IO.Path]::GetFullPath($Directory)
    if($full.StartsWith('\\') -or [IO.Path]::GetFileName($full.TrimEnd('\')) -cne $expectedName -or -not [IO.Directory]::Exists($full)){throw 'ARCH8e7 unsafe diagnostic root.'}
    # Reject reparse points along the entire path.
    $ancestor=[IO.DirectoryInfo]::new($full)
    while($null -ne $ancestor){
        if(($ancestor.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'ARCH8e7 redirected diagnostic root.'}
        $ancestor=$ancestor.Parent
    }
    $marker=Join-Path $full 'retention.utc'
    if([IO.File]::Exists($marker) -and ([IO.File]::GetAttributes($marker) -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'ARCH8e7 redirected retention marker.'}
    $gate=$null
    try{
        $gate=[IO.FileStream]::new($marker,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
        $today=$NowUtc.ToString('yyyy-MM-dd',[Globalization.CultureInfo]::InvariantCulture)
        if($gate.Length -eq 10){
            $prior=New-Object byte[] 10
            if($gate.Read($prior,0,10) -eq 10 -and [Text.Encoding]::ASCII.GetString($prior) -ceq $today){return}
        }
        foreach($file in [IO.Directory]::EnumerateFiles($full,'*.jsonl',[IO.SearchOption]::TopDirectoryOnly)){
            $name=[IO.Path]::GetFileName($file)
            if(($Kind -ceq 'Quiet' -and $name -cnotmatch '^ARCH7f-[0-9a-f]{32}(?:\.complete)?\.jsonl$') -or
               ($Kind -ceq 'Launcher' -and $name -cnotmatch '^launch-[0-9a-f]{32}\.jsonl$')){continue}
            try{
                if(([IO.File]::GetAttributes($file) -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}
                $written=[IO.File]::GetLastWriteTimeUtc($file)
                if($written -ge $NowUtc.AddDays(-[Math]::Min($SuccessDays,$ErrorDays))){continue}
                $age=$ErrorDays
                if($Kind -ceq 'Quiet' -and $name -cmatch '\.complete\.jsonl$'){$age=$SuccessDays}
                # Exclusive read prevents deleting any actively written log.
                $read=$null;$reader=$null
                try{
                    $read=[IO.FileStream]::new($file,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::None)
                    if($read.Length -le 0 -or $read.Length -gt 16MB){continue}
                    $reader=[IO.StreamReader]::new($read,[Text.UTF8Encoding]::new($false,$true))
                    $last=$null
                    while(-not $reader.EndOfStream){$last=$reader.ReadLine()}
                    if(-not $last){continue}
                    $row=ConvertFrom-Json -InputObject $last -ErrorAction Stop
                    if($Kind -ceq 'Launcher'){
                        if($row.Phase -cne 'Exit' -or $row.PSObject.Properties.Name -notcontains 'ExitCode'){continue}
                        if([int]$row.ExitCode -in @(0,10,40,41)){$age=$SuccessDays}
                    }elseif($name -cmatch '\.complete\.jsonl$'){
                        if($row.Phase -cne 'Completed' -or [int]$row.Data.ExitCode -notin @(0,10)){continue}
                    }elseif($row.Phase -cnotin @('Failed','Completed')){continue}
                }finally{if($reader){$reader.Dispose()}elseif($read){$read.Dispose()}}
                if($written -lt $NowUtc.AddDays(-$age) -and [IO.File]::GetLastWriteTimeUtc($file) -eq $written -and
                   ([IO.File]::GetAttributes($file) -band [IO.FileAttributes]::ReparsePoint) -eq 0){[IO.File]::Delete($file)}
            }catch{continue}
        }
        $bytes=[Text.Encoding]::ASCII.GetBytes($today)
        $gate.SetLength(0);$gate.Position=0;$gate.Write($bytes,0,$bytes.Length);$gate.Flush($true)
    }finally{if($gate){$gate.Dispose()}}
}
