#requires -Version 5.1
# One monotonic clock per mode. Only one main phase accrues time at once.
function New-OPAFast6e2aMeter {
    $times=[ordered]@{}
    foreach($key in @('LeaseAcquire','OutlookConnect','FastLedgerLoad','FolderInventory','BinaryCheck',
        'SafeFirstScan','NativeScan','NativeDecode','SafeSecondScan','SelectionComparison',
        'ArchiveInventory','HistorySnapshot','DuplicateIndexLoad','HistoryParsing','IndexValidation',
        'ProofReplay','HistoryProjection','RoutePlanning','MetadataAllocation','DestinationValidation',
        'NativePreclaim','Cleanup','RetryWait','Other')){
        $times[$key+'Ms']=0.0
    }
    return @{
        Watch=[Diagnostics.Stopwatch]::StartNew()
        Phase='OtherMs';Detail='';Last=0.0;Times=$times;Replay=[ordered]@{}
        Snapshots=[Collections.Generic.List[double]]::new()
        ReaderCalls=0;ObserverCalls=0
    }
}
function Set-OPAFast6e2aPhase($Meter,[string]$Name,[string]$Detail=''){
    if($null -eq $Meter){return}
    if(-not $Meter.Times.Contains($Name)){throw 'UnknownTimingPhase'}
    $now=$Meter.Watch.Elapsed.TotalMilliseconds
    $elapsed=$now-$Meter.Last
    $prior=$Meter.Phase
    $Meter.Times[$prior]+=$elapsed
    if($prior -ceq 'HistorySnapshotMs'){$Meter.Snapshots.Add([math]::Round($elapsed,3))}
    if($prior -ceq 'ProofReplayMs'){
        $key=if($Meter.Detail){$Meter.Detail+'Ms'}else{'SetupMs'}
        if(-not $Meter.Replay.Contains($key)){$Meter.Replay[$key]=0.0}
        $Meter.Replay[$key]+=$elapsed
    }
    $Meter.Last=$now
    $Meter.Detail=$Detail
    $Meter.Phase=$Name
}
function Complete-OPAFast6e2aMeter($Meter,$Report){
    $Meter.Watch.Stop()
    Set-OPAFast6e2aPhase $Meter OtherMs
    $top='';$max=0.0
    foreach($name in @($Meter.Times.Keys)){
        $value=$Meter.Times[$name]
        if($value -gt $max){$top=$name;$max=$value}
        $Meter.Times[$name]=[math]::Round($value,3)
    }
    foreach($name in @($Meter.Replay.Keys)){$Meter.Replay[$name]=[math]::Round($Meter.Replay[$name],3)}
    $total=$Meter.Watch.Elapsed.TotalMilliseconds
    $Report | Add-Member NoteProperty TotalMs ([math]::Round($total,3))
    $Report | Add-Member NoteProperty Timings ([pscustomobject]$Meter.Times)
    $Report | Add-Member NoteProperty ProofBreakdown ([pscustomobject]$Meter.Replay)
    $Report | Add-Member NoteProperty SnapshotPassMs ($Meter.Snapshots.ToArray())
    $Report | Add-Member NoteProperty SnapshotPasses $Meter.Snapshots.Count
    $Report | Add-Member NoteProperty NativeScans $Meter.ReaderCalls
    $Report | Add-Member NoteProperty NativeObservations $Meter.ObserverCalls
    $Report | Add-Member NoteProperty LongestPhase $top
    $Report | Add-Member NoteProperty LongestPhasePct $(if($total -gt 0){[math]::Round(100*$max/$total,2)}else{0})
}
