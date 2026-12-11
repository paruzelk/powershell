#requires -Version 5.1
. (Join-Path $PSScriptRoot 'Fast5bPerformance.ps1')
function ConvertFrom-Fast5cCleanup([string]$Text){
    if($Text.Length -gt 16MB){throw 'Fast5cResponseLimit'}
    $lines=@($Text.TrimEnd([char]13,[char]10) -split '\r?\n')
    if($lines.Count -lt 4 -or $lines[-1] -cnotmatch '^Cleanup ([0-9]{1,15}) ([0-9]{1,15}) ([0-9]{1,15}) ([0-9]{1,15}) ([0-9]{1,15}) ([0-9]{1,15})$'){throw 'Fast5cCleanupResponse'}
    $cleanup=[ordered]@{InventoryCleanupMs=([long]$Matches[1]/1000.0);FolderReleaseMs=([long]$Matches[2]/1000.0);StoreReleaseMs=([long]$Matches[3]/1000.0);SessionReleaseMs=([long]$Matches[4]/1000.0);MapiUninitializeMs=([long]$Matches[5]/1000.0);LibraryUnloadMs=([long]$Matches[6]/1000.0)}
    $p=ConvertFrom-Fast5bLifecycle ($lines[0..($lines.Count-2)] -join [string][char]10)
    $sum=0.0;foreach($v in $cleanup.Values){$sum+=$v}
    if($sum -gt $p.Lifecycle.OuterCleanupMs+1){throw 'Fast5cCleanupBounds'}
    # Rounding to integer microseconds; residual also includes process handle
    # release and the time from last marker through function return.
    # Explicit floating-point arithmetic; avoid Math.Max overload selection
    # with an Int32 zero in Windows PowerShell 5.1.
    $residual=[double]$p.Lifecycle.OuterCleanupMs-[double]$sum
    if($residual -lt 0.0){$residual=0.0}
    $cleanup['CleanupResidualMs']=[Math]::Round([double]$residual,3)
    if($p.Lifecycle.NativeGuardMs -ne 0 -or $p.Lifecycle.WritableCleanupMs -ne 0 -or $p.Timing.WritableMs -ne 0){throw 'Fast5cUnexpectedWriterTiming'}
    [pscustomobject]@{Output=$p.Output;Timing=$p.Timing;Lifecycle=$p.Lifecycle;Cleanup=[pscustomobject]$cleanup}
}
function Invoke-Fast5cSample([string]$Exe,[string]$Mode,[string]$Request,[int]$TimeoutSeconds,[int]$Iteration,[string]$Phase){
    if($Mode -cnotin @('--plan-tail','--plan-filtered','--observe')){throw 'Fast5cReadOnlyMode'}
    $r=Invoke-Fast5bNative $Exe $Mode $Request $TimeoutSeconds
    if($r.ExitCode -ne 0){throw 'Fast5cNativeBlocked'}
    $parsed=ConvertFrom-Fast5cCleanup $r.Output
    $metric=[ordered]@{Iteration=$Iteration;Phase=$Phase;ProcessMs=[Math]::Round($r.TransportMs,3);ContextMs=$parsed.Timing.ContextMs;TablesMs=$parsed.Timing.TablesMs;ActionMs=$parsed.Timing.ActionMs;TableScans=$parsed.Timing.TableScans;OuterCleanupMs=$parsed.Lifecycle.OuterCleanupMs}
    foreach($name in @('InventoryCleanupMs','FolderReleaseMs','StoreReleaseMs','SessionReleaseMs','MapiUninitializeMs','LibraryUnloadMs','CleanupResidualMs')){$metric[$name]=$parsed.Cleanup.$name}
    foreach($name in @('NativeParseMs','NativeRunMs','ResponseFlushMs')){$metric[$name]=$parsed.Lifecycle.$name}
    foreach($name in @('LaunchMs','WriteMs','WaitExitMs','DrainMs')){$metric[$name]=[Math]::Round($r.$name,3)}
    [pscustomobject]@{Output=$parsed.Output;Metric=[pscustomobject]$metric}
}
function Get-Fast5cPlanDigest($Plan){
    # Canonicalize only exact metadata and aggregate selection counters,
    # never mail bodies or attachments. Do not expose individual identities.
    $lines=[Collections.Generic.List[string]]::new()
    foreach($item in @($Plan.Items)){[void]$lines.Add($item.EntryId+' '+$item.SearchKey+' '+[string]$item.DateFileTime)}
    foreach($name in @('MissingSearchKey','UnsupportedClass','MissingDate','DuplicateSourceKey','DestinationCollision','HistoryExcluded','Eligible')){[void]$lines.Add([string]$Plan.Stats.$name)}
    Get-Fast2cHash ([Text.Encoding]::ASCII.GetBytes(($lines -join [string][char]10)))
}
function Get-Fast5cTailDigest($Observation){
    $lines=[Collections.Generic.List[string]]::new()
    foreach($name in @('SourceRowsAfter','DestinationRowsAfter','MovedObserved','NotMovedObserved','Unknown')){[void]$lines.Add([string]$Observation.$name)}
    foreach($row in @($Observation.Rows)){[void]$lines.Add($row.EntryId+' '+$row.SearchKey+' '+$row.Disposition+' '+$row.ArchiveEntryId)}
    Get-Fast2cHash ([Text.Encoding]::ASCII.GetBytes(($lines -join [string][char]10)))
}
function Get-Fast5cJournalMetadata([string]$Directory){
    # Read only small journal metadata; hold the normal exclusive pilot lease
    # during the entire diagnostic. No new records or full PST hashes.
    $lines=@(Get-ChildItem -LiteralPath $Directory -Force | Sort-Object Name | ForEach-Object {$_.Name+' '+$_.Length+' '+$_.LastWriteTimeUtc.Ticks})
    Get-Fast2cHash ([Text.Encoding]::UTF8.GetBytes(($lines -join [string][char]10)))
}
function Get-Fast5cSummary([object[]]$Samples){
    foreach($phase in @('Combined','PlanOnly','ObserveOnly')){
        $rows=@($Samples | Where-Object Phase -ceq $phase)
        if($rows.Count -eq 0){continue}
        $result=[ordered]@{Phase=$phase;Samples=$rows.Count}
        foreach($name in @('ProcessMs','OuterCleanupMs','InventoryCleanupMs','FolderReleaseMs','StoreReleaseMs','SessionReleaseMs','MapiUninitializeMs','LibraryUnloadMs','CleanupResidualMs')){
            $v=@($rows | ForEach-Object {[double]$_.$name} | Sort-Object)
            $mid=[int][Math]::Floor($v.Count/2)
            $median=if($v.Count%2){$v[$mid]}else{($v[$mid-1]+$v[$mid])/2}
            $result[$name+'Min']=[Math]::Round($v[0],3);$result[$name+'Median']=[Math]::Round($median,3);$result[$name+'Max']=[Math]::Round($v[-1],3)
        }
        [pscustomobject]$result
    }
}
