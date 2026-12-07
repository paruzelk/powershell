#requires -Version 5.1
# Diagnostic only; never grants permission to attach or move.
function Get-OPAContextDiagnosticStatus {
    param([bool]$Desktop51,[bool]$Sta,[bool]$Interactive,[int]$SessionId,[bool]$Elevated,[int]$SameSessionCount,[int]$OtherSessionCount)
    if(-not $Desktop51 -or -not $Sta){return 'PowerShellContextMismatch'}
    if(-not $Interactive -or $SessionId -le 0){return 'NonInteractiveSession'}
    if($Elevated){return 'ElevatedPowerShell'}
    if($SameSessionCount -lt 0){return 'ProcessEnumerationUnavailable'}
    if($SameSessionCount -eq 0){
        if($OtherSessionCount -gt 0){return 'OutlookOnlyInOtherSessions'}
        return 'OutlookNotObserved'
    }
    if($SameSessionCount -ne 1){return 'AmbiguousOutlookProcesses'}
    return 'SameSessionOutlookObserved'
}
