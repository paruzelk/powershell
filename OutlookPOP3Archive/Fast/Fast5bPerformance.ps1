#requires -Version 5.1
. (Join-Path $PSScriptRoot 'Fast5Policy.ps1')
function New-Fast5bTailRequest($Intent,$Context,[int]$Limit,[string]$Nonce,$Ledger,[string]$RunId,[object[]]$TailItems){
    if($TailItems.Count -lt 1 -or $TailItems.Count -gt 500){throw 'Fast5bTailBounds'}
    $builder=[Text.StringBuilder]::new()
    [void]$builder.Append((New-Fast5FilteredRequest $Intent $Context $Limit $Nonce $Ledger $RunId))
    [void]$builder.Append([string]$TailItems.Count).Append([char]10)
    foreach($item in $TailItems){
        foreach($value in @($item.EntryId,$item.SearchKey,[string]$item.DateFileTime)){[void]$builder.Append([string]$value).Append([char]10)}
    }
    if($builder.Length -gt 140MB){throw 'Fast5bRequestLimit'}
    return $builder.ToString()
}
function ConvertFrom-Fast5bLifecycle([string]$Text){
    if($Text.Length -gt 16MB){throw 'Fast5bResponseLimit'}
    $lines=@($Text.TrimEnd([char]13,[char]10) -split '\r?\n')
    if($lines.Count -lt 3 -or $lines[-1] -cnotmatch '^Lifecycle ([0-9]{1,15}) ([0-9]{1,15}) ([0-9]{1,15}) ([0-9]{1,15}) ([0-9]{1,15}) ([0-9]{1,15})$'){throw 'Fast5bLifecycleResponse'}
    $life=[pscustomobject]@{NativeParseMs=([long]$Matches[1]/1000.0);NativeGuardMs=([long]$Matches[2]/1000.0);NativeRunMs=([long]$Matches[3]/1000.0);WritableCleanupMs=([long]$Matches[4]/1000.0);OuterCleanupMs=([long]$Matches[5]/1000.0);ResponseFlushMs=([long]$Matches[6]/1000.0)}
    if($life.WritableCleanupMs+$life.OuterCleanupMs -gt $life.NativeRunMs+1){throw 'Fast5bLifecycleBounds'}
    # Same phase framing as FAST5; allow larger combined body.
    $timingLine=$lines[-2]
    if($timingLine -cnotmatch '^Timing ([0-9]{1,15}) ([0-9]{1,15}) ([0-9]{1,15}) ([0-9]{1,15}) 2$'){throw 'Fast5TimingResponse'}
    $timing=[pscustomobject]@{ContextMs=([long]$Matches[1]/1000.0);TablesMs=([long]$Matches[2]/1000.0);WritableMs=([long]$Matches[3]/1000.0);ActionMs=([long]$Matches[4]/1000.0);TableScans=2}
    [pscustomobject]@{Output=($lines[0..($lines.Count-3)] -join [string][char]10);Timing=$timing;Lifecycle=$life}
}
function ConvertFrom-Fast5bTailPlan([string]$Text,[string]$Nonce,[int]$Limit,[long]$Lower,[long]$Upper,[object[]]$TailItems){
    if($Text.Length -gt 15MB -or $TailItems.Count -lt 1 -or $TailItems.Count -gt 500){throw 'Fast5bTailResponseLimit'}
    $lines=@($Text.TrimEnd([char]13,[char]10) -split '\r?\n')
    $split=$lines.Count-$TailItems.Count-1
    if($split -lt 2 -or $lines[$split] -cnotmatch '^Tail (\d{1,3}) (\d{1,3}) (\d{1,3}) (\d{1,6}) (\d{1,6})$'){throw 'Fast5bTailResponse'}
    $head='OPA-FAST2C/1 '+$Nonce+' Observed '+($lines[$split].Substring(5))
    $obs=ConvertFrom-Fast5Observation ((@($head)+@($lines[($split+1)..($lines.Count-1)])) -join [string][char]10) $Nonce $TailItems
    $selection=ConvertFrom-Fast5FilteredPlan ($lines[0..($split-1)] -join [string][char]10) $Nonce $Limit $Lower $Upper
    [pscustomobject]@{Items=$selection.Items;Stats=$selection.Stats;Tail=$obs}
}
function Assert-Fast5bTail($Observed,$Expected,[object[]]$Items){
    Assert-Fast3aObservation $Observed $Items
    Assert-Fast3aObservation $Expected $Items
    if($Observed.DestinationRowsAfter -ne $Expected.DestinationRowsAfter){throw 'GroupTailDestinationChanged'}
    for($i=0;$i -lt $Expected.Rows.Count;$i++){
        if($Expected.Rows[$i].Disposition -ceq 'MovedObserved' -and ($Observed.Rows[$i].Disposition -cne 'MovedObserved' -or $Observed.Rows[$i].ArchiveEntryId -cne $Expected.Rows[$i].ArchiveEntryId)){throw 'GroupTailChanged'}
    }
}
function Invoke-Fast5bNative([string]$Exe,[string]$Mode,[string]$Request,[int]$TimeoutSeconds){
    $si=[Diagnostics.ProcessStartInfo]::new();$si.FileName=$Exe;$si.Arguments=$Mode;$si.UseShellExecute=$false;$si.CreateNoWindow=$true
    $si.RedirectStandardInput=$true;$si.RedirectStandardOutput=$true;$si.RedirectStandardError=$true
    $watch=[Diagnostics.Stopwatch]::StartNew()
    $p=[Diagnostics.Process]::Start($si)
    $launchMs=$watch.Elapsed.TotalMilliseconds
    try{
        [void]$p.Handle;$out=$p.StandardOutput.ReadToEndAsync();$err=$p.StandardError.ReadToEndAsync()
        $writeStart=$watch.Elapsed.TotalMilliseconds
        $bytes=[Text.Encoding]::ASCII.GetBytes($Request)
        $write=$p.StandardInput.BaseStream.WriteAsync($bytes,0,$bytes.Length)
        if(-not $write.Wait($TimeoutSeconds*1000)){throw 'PilotRequestTimeout'}
        $p.StandardInput.Close()
        $writeMs=$watch.Elapsed.TotalMilliseconds-$writeStart;$waitStart=$watch.Elapsed.TotalMilliseconds
        if(-not $p.WaitForExit($TimeoutSeconds*1000)){throw 'PilotHelperTimeout'}
        $waitMs=$watch.Elapsed.TotalMilliseconds-$waitStart;$drainStart=$watch.Elapsed.TotalMilliseconds
        if(-not $out.Wait(2000) -or -not $err.Wait(2000) -or $err.Result){throw 'PilotResponseFailure'}
        [pscustomobject]@{ExitCode=[int]$p.ExitCode;Output=$out.Result;LaunchMs=$launchMs;WriteMs=$writeMs;WaitExitMs=$waitMs;DrainMs=($watch.Elapsed.TotalMilliseconds-$drainStart);TransportMs=$watch.Elapsed.TotalMilliseconds}
    }finally{
        # Only the explicitly created pilot helper; never Outlook or Safe.
        if(-not $p.HasExited){try{$p.Kill();[void]$p.WaitForExit(5000)}catch{}}
        $p.Dispose()
    }
}
function Invoke-Fast5bMeasuredNative([string]$Exe,[string]$Mode,[string]$Request,[int]$TimeoutSeconds,[string]$Phase,$Metrics){
    $watch=[Diagnostics.Stopwatch]::StartNew()
    $r=Invoke-Fast5bNative $Exe $Mode $Request $TimeoutSeconds
    $watch.Stop()
    if($r.ExitCode -ne 0){return $r}
    $parsed=ConvertFrom-Fast5bLifecycle $r.Output
    $metric=[ordered]@{Phase=$Phase;ProcessMs=[Math]::Round($watch.Elapsed.TotalMilliseconds,2);ContextMs=$parsed.Timing.ContextMs;TablesMs=$parsed.Timing.TablesMs;WritableMs=$parsed.Timing.WritableMs;ActionMs=$parsed.Timing.ActionMs;TableScans=$parsed.Timing.TableScans}
    foreach($name in @('NativeParseMs','NativeGuardMs','NativeRunMs','WritableCleanupMs','OuterCleanupMs','ResponseFlushMs')){$metric[$name]=$parsed.Lifecycle.$name}
    foreach($name in @('LaunchMs','WriteMs','WaitExitMs','DrainMs','TransportMs')){$metric[$name]=[Math]::Round($r.$name,3)}
    [void]$Metrics.Add([pscustomobject]$metric)
    [pscustomobject]@{ExitCode=$r.ExitCode;Output=$parsed.Output}
}
