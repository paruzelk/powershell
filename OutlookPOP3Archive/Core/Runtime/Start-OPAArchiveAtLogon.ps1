#requires -Version 5.1
# Group-filtered bootstrap; the shared lease protects managed runs.
param([switch]$ScheduledRun,[string]$TaskUserSid,[string]$TaskDeploymentId)
$ErrorActionPreference='Stop'
$lease=$null;$identity=$null;$launchLog=$null;$launchStage='PolicyRead';$launchExit=30;$launchHResult=0
# Best-effort privacy-safe per-invocation diagnostic; never gates archiving.
# Only the current user's local profile is used, no registry/PST mutations.
function Write-OPAARCH8e5dLaunchDiagnostic {
    param([string]$Path,[string]$Phase,[string]$Stage,[int]$Code,[int]$HResult)
    if(-not $Path){return}
    try{
        $row=[ordered]@{Time=[datetimeoffset]::Now.ToString('o');Phase=$Phase;Stage=$Stage;ExitCode=$Code;HResult=$HResult;Pid=$PID}
        $bytes=[Text.UTF8Encoding]::new($false).GetBytes((ConvertTo-Json -InputObject $row -Compress)+[char]10)
        $mode=if($Phase -ceq 'Start'){[IO.FileMode]::CreateNew}else{[IO.FileMode]::Append}
        $stream=[IO.FileStream]::new($Path,$mode,[IO.FileAccess]::Write,[IO.FileShare]::Read)
        try{$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
    }catch{}
}
try{
    # Initial logging is limited to interactive non-elevated users.
    try{
        $logIdentity=[Security.Principal.WindowsIdentity]::GetCurrent()
        try{
            $logPrincipal=[Security.Principal.WindowsPrincipal]::new($logIdentity)
            if([Environment]::UserInteractive -and [Diagnostics.Process]::GetCurrentProcess().SessionId -gt 0 -and -not $logPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
                $logRoot=Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'OutlookPOP3Archive-Logon'
                [void][IO.Directory]::CreateDirectory($logRoot)
                if(([IO.File]::GetAttributes($logRoot) -band [IO.FileAttributes]::ReparsePoint) -eq 0){
                    $launchLog=Join-Path $logRoot ('launch-'+[guid]::NewGuid().ToString('N')+'.jsonl')
                    Write-OPAARCH8e5dLaunchDiagnostic -Path $launchLog -Phase Start -Stage Entry -Code -1 -HResult 0
                }
            }
        }finally{$logIdentity.Dispose()}
    }catch{}
    $p=Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Policies\OutlookPOP3Archive' -ErrorAction Stop
    if([int]$p.Enabled -ne 1){$launchStage='Disabled';$launchExit=0;exit 0}
    $launchStage='PolicyIdentity'
    if([string]$p.GroupSid -cnotmatch '^S-1-5-21-\d+-\d+-\d+-\d+$' -or [string]$p.DeploymentId -cnotmatch '^[a-f0-9]{64}$'){exit 30}
    $launchStage='SessionIdentity'
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    $principal=[Security.Principal.WindowsPrincipal]::new($identity)
    if(-not [Environment]::UserInteractive -or [Diagnostics.Process]::GetCurrentProcess().SessionId -le 0 -or $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){exit 30}
    $launchStage='GroupMembership'
    if(-not $principal.IsInRole([Security.Principal.SecurityIdentifier]::new([string]$p.GroupSid))){$launchExit=41;exit 41}
    $launchStage='DeploymentLease'
    $lease=[IO.FileStream]::new((Join-Path $PSScriptRoot 'deployment.lock'),[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    $launchStage='DeploymentIdentity'
    $local=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'deployment.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    if($local.Schema -cne 'OPA.Domain.Logon.1' -or $local.DeploymentId -cne $p.DeploymentId -or $local.GroupSid -cne $p.GroupSid -or $local.Enabled -ne $true){exit 30}
    $launchStage='PolicyParameters'
    if([int]$p.BatchSize -lt 1 -or [int]$p.BatchSize -gt 500 -or [int]$p.MaxBatches -lt 0 -or [int]$p.MaxBatches -gt 100 -or [int]$p.OlderThanMonths -lt 1 -or [int]$p.OlderThanMonths -gt 1200 -or [int]$p.OutlookWaitMinutes -lt 0 -or [int]$p.OutlookWaitMinutes -gt 60 -or [string]$p.ArchiveGrouping -cnotin @('Year','YearQuarter','YearMonth')){exit 30}
    $launchStage='Dispatcher'
    $root=Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'OutlookPOP3Archive'
    . (Join-Path $root 'Core\Runtime\ARCH8e7Maintenance.ps1')
    try{if($launchLog){Remove-OPAARCH8e7AuxiliaryDiagnostics -Directory ([IO.Path]::GetDirectoryName($launchLog)) -Kind Launcher}}catch{}
    $mode=Get-OPAARCH8e7LaunchMode -Policy $p -ScheduledRun:$ScheduledRun -ActualSid $identity.User.Value -TaskUserSid $TaskUserSid -TaskDeploymentId $TaskDeploymentId
    if($mode -ceq 'Disabled'){$launchStage='PeriodicDisabled';$launchExit=0;exit 0}
    if($mode -ceq 'Bootstrap'){
        $launchStage='PeriodicRegistration'
        $definition=New-OPAARCH8e7TaskDefinition -UserSid $identity.User.Value -DeploymentId ([string]$p.DeploymentId) -ProgramFiles ([Environment]::GetFolderPath('ProgramFiles')) -WindowsDirectory $env:WINDIR
        $dispatch=Invoke-OPAARCH8e7PeriodicTask -Definition $definition
        if($dispatch.Status -ceq 'TaskDispatched'){$launchStage='PeriodicDispatched';$launchExit=0;exit 0}
        if($dispatch.Status -cne 'FallbackLogon'){throw 'ARCH8e7 unexpected periodic task response.'}
        Write-OPAARCH8e5dLaunchDiagnostic -Path $launchLog -Phase Fallback -Stage PeriodicRegistration -Code 30 -HResult $dispatch.HResult
    }
    if($mode -ceq 'Scheduled'){
        # No persistent waiter for a scheduled launch when Outlook is closed.
        $sessionId=[Diagnostics.Process]::GetCurrentProcess().SessionId
        if(@(Get-Process -Name OUTLOOK -ErrorAction SilentlyContinue | Where-Object SessionId -eq $sessionId).Count -eq 0){
            $launchStage='PeriodicOutlookAbsent';$launchExit=40;exit 40
        }
    }
    $launchStage='Dispatcher'
    & (Join-Path $root 'Invoke-OPARdsAutoDev.ps1') -ConfirmDevAutoArchive -ConfirmDevGpoArchive -ArchiveGroupSid ([string]$p.GroupSid) -BatchSize ([int]$p.BatchSize) -AutoDevMaxBatches ([int]$p.MaxBatches) -OlderThanMonths ([int]$p.OlderThanMonths) -OutlookWaitMinutes ([int]$p.OutlookWaitMinutes) -ArchiveGrouping ([string]$p.ArchiveGrouping)
    $launchExit=$LASTEXITCODE
    exit $LASTEXITCODE
}catch{$launchHResult=$_.Exception.HResult;exit 30}
finally{if($lease){$lease.Dispose()};if($identity){$identity.Dispose()};Write-OPAARCH8e5dLaunchDiagnostic -Path $launchLog -Phase Exit -Stage $launchStage -Code $launchExit -HResult $launchHResult}
