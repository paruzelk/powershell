#requires -Version 5.1
# ARCH7g DEV: task definition and fail-closed interactive session preflight.
# No COM, task registration, elevation, process termination or password handling.
function Test-OPAARCH7gUserSid {
    [CmdletBinding()]
    param([string]$Sid)
    return ($Sid -cmatch '^S-1-5-21-\d+-\d+-\d+-\d+$')
}
function Get-OPAARCH7gContextDecision {
    [CmdletBinding()]
    param([string]$ActualSid,[string]$ExpectedSid,[int]$SessionId,[bool]$Interactive,[bool]$Elevated)
    if(-not (Test-OPAARCH7gUserSid -Sid $ActualSid) -or $ActualSid -cne $ExpectedSid -or
       $SessionId -le 0 -or -not $Interactive -or $Elevated){
        return [pscustomobject]@{Status='UnsafeSession';ExitCode=30;MayInvokeAuto=$false}
    }
    return [pscustomobject]@{Status='SessionAccepted';ExitCode=0;MayInvokeAuto=$true}
}
function Get-OPAARCH7gOutlookDecision {
    [CmdletBinding()]
    param([string]$ExpectedSid,[int]$SessionId,[AllowEmptyCollection()][object[]]$OutlookRows)
    if($OutlookRows.Count -eq 0){return [pscustomobject]@{Status='OutlookNotRunning';ExitCode=40;MayInvokeAuto=$false}}
    if($OutlookRows.Count -ne 1 -or [int]$OutlookRows[0].SessionId -ne $SessionId -or
       [string]$OutlookRows[0].OwnerSid -cne $ExpectedSid -or [int]$OutlookRows[0].ProcessId -le 0){
        return [pscustomobject]@{Status='OutlookIdentityUncertain';ExitCode=30;MayInvokeAuto=$false}
    }
    $startTicks=if($OutlookRows[0].PSObject.Properties.Name -contains 'ProcessStartUtcTicks'){[long]$OutlookRows[0].ProcessStartUtcTicks}else{0}
    return [pscustomobject]@{Status='OutlookPresent';ExitCode=0;MayInvokeAuto=$true;ProcessId=[int]$OutlookRows[0].ProcessId;ProcessStartUtcTicks=$startTicks}
}
function Get-OPAARCH7gRuntimeDecision {
    [CmdletBinding()]
    param([string]$ExpectedSid)
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    $process=[Diagnostics.Process]::GetCurrentProcess()
    try{
        $principal=[Security.Principal.WindowsPrincipal]::new($identity)
        $sessionId=[int]$process.SessionId
        $context=Get-OPAARCH7gContextDecision -ActualSid $identity.User.Value -ExpectedSid $ExpectedSid -SessionId $sessionId -Interactive ([Environment]::UserInteractive) -Elevated ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator))
        if(-not $context.MayInvokeAuto){return $context}
        $rows=New-Object 'System.Collections.Generic.List[object]'
        foreach($outlook in @(Get-CimInstance -ClassName Win32_Process -Filter "Name='OUTLOOK.EXE' AND SessionId=$sessionId" -ErrorAction Stop)){
            $owner=Invoke-CimMethod -InputObject $outlook -MethodName GetOwnerSid -ErrorAction Stop
            if($owner.ReturnValue -ne 0 -or -not $owner.Sid){throw 'ARCH7g Outlook owner not proven.'}
            $rows.Add([pscustomobject]@{OwnerSid=[string]$owner.Sid;SessionId=[int]$outlook.SessionId;ProcessId=[int]$outlook.ProcessId;ProcessStartUtcTicks=([datetime]$outlook.CreationDate).ToUniversalTime().Ticks})
        }
        return Get-OPAARCH7gOutlookDecision -ExpectedSid $ExpectedSid -SessionId $sessionId -OutlookRows @($rows.ToArray())
    }finally{$process.Dispose();$identity.Dispose()}
}
function New-OPAARCH7gTaskDefinition {
    [CmdletBinding()]
    param([string]$UserSid,[string]$InstallDirectory,[string]$WindowsDirectory,
          [ValidateRange(0,30)][int]$LogonDelayMinutes=2,
          [ValidateRange(1,100)][int]$MaxBatches=1,
          [ValidateRange(1,1200)][int]$OlderThanMonths=12,
          [ValidateSet('Year','YearQuarter','YearMonth')][string]$ArchiveGrouping='YearQuarter',
          [string]$DailyAt='')
    if(-not (Test-OPAARCH7gUserSid -Sid $UserSid)){throw 'ARCH7g ordinary local/domain user SID required.'}
    foreach($path in @($InstallDirectory,$WindowsDirectory)){
        if($path -notmatch '^[A-Za-z]:\\' -or $path -match '["\r\n]' -or $path -match '(^|\\)\.\.?($|\\)'){throw 'ARCH7g absolute local path required.'}
    }
    $directory=[IO.Path]::GetFullPath($InstallDirectory)
    $exe=Join-Path ([IO.Path]::GetFullPath($WindowsDirectory)) 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $entry=Join-Path $directory 'Invoke-OPARdsAutoDev.ps1'
    $arguments='-NoLogo -NoProfile -NonInteractive -STA -WindowStyle Hidden -File "'+$entry+'" -ConfirmDevAutoArchive -ExpectedUserSid '+$UserSid+' -AutoDevMaxBatches '+$MaxBatches+' -OlderThanMonths '+$OlderThanMonths+' -ArchiveGrouping '+$ArchiveGrouping
    $daily=''
    if($DailyAt){
        if($DailyAt -cnotmatch '^(?:[01]\d|2[0-3]):[0-5]\d$'){throw 'ARCH7g daily time must be HH:mm.'}
        $boundary=[DateTime]::Today.ToString('yyyy-MM-dd')+'T'+$DailyAt+':00'
        $daily='<CalendarTrigger><StartBoundary>'+$boundary+'</StartBoundary><Enabled>true</Enabled><ScheduleByDay><DaysInterval>1</DaysInterval></ScheduleByDay></CalendarTrigger>'
    }
    $esc={param([string]$Value) [Security.SecurityElement]::Escape($Value)}
    $xml=@"
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><Description>OutlookPOP3Archive ARCH7g DEV disabled definition; no production permission.</Description></RegistrationInfo>
  <Triggers>
    <LogonTrigger><Enabled>true</Enabled><UserId>$UserSid</UserId><Delay>PT${LogonDelayMinutes}M</Delay></LogonTrigger>
    $daily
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
    <Enabled>false</Enabled>
    <RunOnlyIfIdle>false</RunOnlyIfIdle>
    <WakeToRun>false</WakeToRun>
    <ExecutionTimeLimit>PT0S</ExecutionTimeLimit>
  </Settings>
  <Actions Context="CurrentUser"><Exec><Command>$(& $esc $exe)</Command><Arguments>$(& $esc $arguments)</Arguments><WorkingDirectory>$(& $esc $directory)</WorkingDirectory></Exec></Actions>
</Task>
"@
    # Parse now; do not claim Task Scheduler registration/schema validation.
    [void]([xml]$xml)
    [pscustomobject]@{Schema='2.6.5-ARCH7g.TaskPlan.1';Status='DisabledDefinitionOnly';TaskName=('OutlookPOP3Archive-DEV-'+$UserSid);UserSid=$UserSid;Enabled=$false;Registered=$false;ProductionReady=$false;TaskXml=$xml;Command=$exe;Arguments=$arguments;WorkingDirectory=$directory}
}


# ARCH8b: membership in the current interactive token, never LDAP credentials.
function Get-OPAARCH8bGroupDecision {
    [CmdletBinding()]
    param([string]$GroupSid,[string]$ActualSid,[int]$SessionId,[bool]$Interactive,[bool]$Elevated,[bool]$Member)
    if(-not (Test-OPAARCH7gUserSid -Sid $GroupSid) -or $GroupSid -ceq $ActualSid){
        return [pscustomobject]@{Status='InvalidGroupScope';ExitCode=30;MayInvokeAuto=$false}
    }
    $context=Get-OPAARCH7gContextDecision -ActualSid $ActualSid -ExpectedSid $ActualSid -SessionId $SessionId -Interactive $Interactive -Elevated $Elevated
    if(-not $context.MayInvokeAuto){return $context}
    if(-not $Member){return [pscustomobject]@{Status='NotInArchiveGroup';ExitCode=41;MayInvokeAuto=$false}}
    return [pscustomobject]@{Status='GroupAccepted';ExitCode=0;MayInvokeAuto=$true}
}
function Get-OPAARCH8bRuntimeDecision {
    [CmdletBinding()]
    param([string]$GroupSid)
    if(-not (Test-OPAARCH7gUserSid -Sid $GroupSid)){throw 'ARCH8b explicit domain security group SID required.'}
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    $process=[Diagnostics.Process]::GetCurrentProcess()
    try{
        $principal=[Security.Principal.WindowsPrincipal]::new($identity)
        $group=[Security.Principal.SecurityIdentifier]::new($GroupSid)
        $sid=$identity.User.Value
        $decision=Get-OPAARCH8bGroupDecision -GroupSid $GroupSid -ActualSid $sid -SessionId $process.SessionId -Interactive ([Environment]::UserInteractive) -Elevated ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) -Member ($principal.IsInRole($group))
        if(-not $decision.MayInvokeAuto){return $decision}
        return Get-OPAARCH7gRuntimeDecision -ExpectedSid $sid
    }finally{$process.Dispose();$identity.Dispose()}
}
function Get-OPAARCH8bReadyDecision {
    [CmdletBinding()]
    param([string]$GroupSid)
    $decision=Get-OPAARCH8bRuntimeDecision -GroupSid $GroupSid
    if(-not $decision.MayInvokeAuto){return $decision}
    # Outlook can exist before the active object/profile is ready. This probe
    # uses ROT only, never creates Outlook or switches a profile.
    $app=$null;$ns=$null;$rotFailure='OutlookProfileNotReady';$rotHResult=0
    try{
        $app=[Runtime.InteropServices.Marshal]::GetActiveObject('Outlook.Application')
        $ns=$app.GetNamespace('MAPI')
        if(-not [string]::IsNullOrWhiteSpace([string]$ns.CurrentProfileName)){return $decision}
    }catch [Runtime.InteropServices.COMException] {
        # Only before the dispatcher is entered; no Move or pending state touched.
        $rotFailure='OutlookRotUnavailable';$rotHResult=$_.Exception.HResult
    }finally{
        if($null -ne $ns){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($ns)}
        if($null -ne $app){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($app)}
    }
    return [pscustomobject]@{Status='OutlookNotReady';ExitCode=40;MayInvokeAuto=$false;ReadinessReason=$rotFailure;HResult=$rotHResult}
}
function Wait-OPAARCH8bOutlook {
    [CmdletBinding()]
    param([scriptblock]$Probe,[scriptblock]$Delay,[ValidateRange(0,240)][int]$MaxWaitIntervals=80)
    for($attempt=0;$attempt -le $MaxWaitIntervals;$attempt++){
        $decision=& $Probe
        if($null -eq $decision -or @($decision).Count -ne 1 -or $decision.ExitCode -notin @(0,30,40,41) -or ([bool]$decision.MayInvokeAuto -ne ($decision.ExitCode -eq 0))){throw 'ARCH8b invalid readiness decision.'}
        if($decision.ExitCode -ne 40 -or $attempt -eq $MaxWaitIntervals){return $decision}
        & $Delay
    }
}
