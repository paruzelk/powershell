#requires -Version 5.1
. (Join-Path $PSScriptRoot 'Fast5gPlanning.ps1')
function Assert-Fast5hTransition($Before,$After,[object[]]$Items,$Returned,[int]$PreviousDestinationRows){
    Assert-Fast5ePreMove $Before $Items
    Assert-Fast3aObservation $After $Items
    if($Items.Count -gt 4 -or $null -eq $Returned -or $Returned.Record.ProviderHResult -ne 0 -or $Returned.Record.MoveInvocations -ne 1){throw 'Fast5hProviderReturn'}
    if($After.MovedObserved -ne $Items.Count -or $Before.DestinationRowsAfter -ne $PreviousDestinationRows -or $After.DestinationRowsAfter -ne ($PreviousDestinationRows+$Items.Count) -or $After.SourceRowsAfter -ne ($Before.SourceRowsAfter-$Items.Count)){throw 'Fast5hExactTransition'}
}
function Assert-Fast5hShutdown($Shutdown){
    if($null -eq $Shutdown -or $Shutdown.Requests -ne 6 -or $Shutdown.SessionOpens -ne 6 -or $Shutdown.MapiInitializations -ne 1 -or $Shutdown.MapiUninitializations -ne 1){throw 'Fast5hShutdownProof'}
}
