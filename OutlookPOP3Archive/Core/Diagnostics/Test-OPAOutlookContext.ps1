#requires -Version 5.1
[CmdletBinding()]
param([switch]$SkipRotProbe)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'OPAOutlookContext.ps1')
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
$process=[Diagnostics.Process]::GetCurrentProcess()
try{
    $principal=[Security.Principal.WindowsPrincipal]::new($identity)
    $sessionId=[int]$process.SessionId
    $elevated=$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    $desktop51=($PSVersionTable.PSEdition -eq 'Desktop' -and $PSVersionTable.PSVersion.Major -eq 5 -and $PSVersionTable.PSVersion.Minor -eq 1)
    $sta=([Threading.Thread]::CurrentThread.GetApartmentState().ToString() -eq 'STA')
    $interactive=[Environment]::UserInteractive
    $same=-1;$other=-1
    try{
        $rows=@(Get-CimInstance -ClassName Win32_Process -Filter "Name='OUTLOOK.EXE'" -OperationTimeoutSec 5 -ErrorAction Stop)
        $same=@($rows | Where-Object SessionId -eq $sessionId).Count
        $other=@($rows | Where-Object SessionId -ne $sessionId).Count
    }catch{}
    $status=Get-OPAContextDiagnosticStatus -Desktop51 $desktop51 -Sta $sta -Interactive $interactive -SessionId $sessionId -Elevated $elevated -SameSessionCount $same -OtherSessionCount $other
    $rot='NotProbed';$hr=0;$app=$null;$ns=$null
    if(-not $SkipRotProbe -and $status -ceq 'SameSessionOutlookObserved'){
        try{
            $app=[Runtime.InteropServices.Marshal]::GetActiveObject('Outlook.Application')
            $ns=$app.GetNamespace('MAPI')
            $rot=if([string]::IsNullOrWhiteSpace([string]$ns.CurrentProfileName)){'ProfileNotReady'}else{'ProfileAvailable'}
        }catch{
            $ex=$_.Exception
            while($ex.InnerException){$ex=$ex.InnerException}
            $hr=[int]$ex.HResult
            $rot='Unavailable'
        }finally{
            if($null -ne $ns){try{[void][Runtime.InteropServices.Marshal]::ReleaseComObject($ns)}catch{}}
            if($null -ne $app){try{[void][Runtime.InteropServices.Marshal]::ReleaseComObject($app)}catch{}}
        }
    }
    [pscustomobject]@{Schema='OPA.Safe.ContextDiagnostic.1';Status=$status;PowerShellPid=$PID;SessionId=$sessionId;Desktop51=$desktop51;STA=$sta;Interactive=$interactive;Elevated=$elevated;SameSessionOutlookCount=$same;OtherVisibleSessionOutlookCount=$other;RotStatus=$rot;HResult=$hr;DiagnosticOnly=$true;ProductionReady=$false}
}finally{$process.Dispose();$identity.Dispose()}
