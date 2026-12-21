#requires -Version 5.1
# Serial channel. Any incomplete exchange poisons it for the rest of this run.
function Open-OPAFast6e2b2Channel([string]$Exe,[int]$TimeoutSeconds,[switch]$Fixture){
    $token=[guid]::NewGuid().ToString('N')
    $si=[Diagnostics.ProcessStartInfo]::new()
    $si.FileName=$Exe
    $si.Arguments=if($Fixture){"--plan-fixture $token"}else{"--plan-host $token"}
    $si.UseShellExecute=$false;$si.CreateNoWindow=$true
    $si.RedirectStandardInput=$true;$si.RedirectStandardOutput=$true;$si.RedirectStandardError=$true
    $si.StandardOutputEncoding=[Text.Encoding]::ASCII
    $watch=[Diagnostics.Stopwatch]::StartNew()
    $p=[Diagnostics.Process]::Start($si)
    $ch=[pscustomobject]@{
        Process=$p;Token=$token;TimeoutSeconds=$TimeoutSeconds;Fixture=[bool]$Fixture;Count=0
        Poisoned=$false;Closed=$false;Bits=0;InitMs=0.0;StartupMs=0.0;ErrorTask=$null;Nonces=@{}
        PlanHash='';SnapshotHash='';TableScanMs=0.0;SessionMs=0.0;FingerprintMs=0.0;ResponseBytes=0
    }
    try{
        [void]$p.Handle
        $ch.ErrorTask=$p.StandardError.ReadToEndAsync()
        $header=Read-Fast5dHeader $ch $watch
        if($header -cnotmatch ('^OPA-FAST6E2B2/1 '+$token+' Ready ([01]) (32|64) ([0-9]{1,12})$')){throw 'HostReady'}
        if([int]$Matches[1] -ne [int](-not $Fixture)){throw 'HostMode'}
        $ch.Bits=[int]$Matches[2];$ch.InitMs=[long]$Matches[3]/1000.0
        $ch.StartupMs=[math]::Round($watch.Elapsed.TotalMilliseconds,3)
        return $ch
    }catch{Close-Fast5dChannel $ch;throw}
}
function Send-OPAFast6e2b2Frame($Channel,[string]$Nonce,[string]$Action,[string]$Payload,$Watch){
    $bytes=[Text.Encoding]::ASCII.GetBytes("OPA-FAST6E2B2/1 $Nonce $Action "+$Payload.Length+[char]10+$Payload)
    $stream=$Channel.Process.StandardInput.BaseStream
    Wait-Fast5dTask ($stream.WriteAsync($bytes,0,$bytes.Length)) $Watch $Channel.TimeoutSeconds
    Wait-Fast5dTask ($stream.FlushAsync()) $Watch $Channel.TimeoutSeconds
}
function Invoke-OPAFast6e2b2Scan($Channel,[string]$Nonce,[string]$Request){
    if($Channel.Closed -or $Channel.Poisoned -or $Channel.Count -ge 5){throw 'HostRequestState'}
    $Channel.Poisoned=$true
    if($Nonce -cnotmatch '^[0-9a-f]{32}$' -or $Nonce -ceq $Channel.Token -or $Channel.Nonces.ContainsKey($Nonce)){throw 'HostNonce'}
    if($Request.Length -gt 34MB -or $Request -cmatch '[^\x0A\x20-\x7E]' -or -not $Request.EndsWith([string][char]10)){throw 'HostInput'}
    $watch=[Diagnostics.Stopwatch]::StartNew()
    Send-OPAFast6e2b2Frame $Channel $Nonce Scan $Request $watch
    $header=Read-Fast5dHeader $Channel $watch
    if($header -cmatch '^OPA-FAST1/3 - Blocked ([A-Za-z][A-Za-z0-9]{0,48}) [0-9]{1,10}$'){throw $Matches[1]}
    if($header -cnotmatch ('^OPA-FAST6E2B2/1 '+$Nonce+' Rows ([1-5]) ([1-9][0-9]{0,7}) ([0-9]{1,12}) ([0-9]{1,12}) ([0-9]{1,12}) ([A-F0-9]{64})$')){throw 'HostResponse'}
    $length=[int]$Matches[2]
    if([int]$Matches[1] -ne $Channel.Count+1 -or $length -gt 33555000 -or [long]$Matches[3] -gt [long]$Matches[4]){throw 'HostResponseScope'}
    $Channel.TableScanMs=[long]$Matches[3]/1000.0
    $Channel.SessionMs=[long]$Matches[4]/1000.0
    $Channel.FingerprintMs=[long]$Matches[5]/1000.0
    $digest=$Matches[6]
    $buffer=[char[]]::new($length);$offset=0
    while($offset -lt $length){
        $task=$Channel.Process.StandardOutput.ReadAsync($buffer,$offset,$length-$offset)
        Wait-Fast5dTask $task $watch $Channel.TimeoutSeconds
        if($task.Result -le 0){throw 'HostTruncated'}
        $offset+=$task.Result
    }
    $body=[string]::new($buffer)
    if($body -cmatch '[^\x0A\x20-\x7E]' -or -not $body.EndsWith([string][char]10) -or -not $body.StartsWith("OPA-FAST6D1/1 $Nonce ParityRows $($Channel.Bits) ",[StringComparison]::Ordinal)){throw 'HostEncoding'}
    $Channel.ResponseBytes=$length
    $Channel.Nonces[$Nonce]=$true
    $Channel.Count++
    $Channel.Poisoned=$false
    [pscustomobject]@{Output=$body;Digest=$digest}
}
function Stop-OPAFast6e2b2Channel($Channel){
    if($Channel.Closed -or $Channel.Poisoned){throw 'HostStopState'}
    $Channel.Poisoned=$true
    $watch=[Diagnostics.Stopwatch]::StartNew()
    Send-OPAFast6e2b2Frame $Channel $Channel.Token Stop '' $watch
    $Channel.Process.StandardInput.Close()
    $line=Read-Fast5dHeader $Channel $watch
    if($line -cnotmatch ('^OPA-FAST6E2B2/1 '+$Channel.Token+' Shutdown ([0-5]) ([0-5]) ([01]) ([01]) ([0-9]{1,12}) ([0-9]{1,12})$')){throw 'HostShutdown'}
    $live=[int](-not $Channel.Fixture)
    if([int]$Matches[1] -ne $Channel.Count -or [int]$Matches[2] -ne $live*$Channel.Count -or [int]$Matches[3] -ne $live -or [int]$Matches[4] -ne $live){throw 'HostShutdownCounts'}
    $uninit=[long]$Matches[5]/1000.0;$unload=[long]$Matches[6]/1000.0
    $tail=$Channel.Process.StandardOutput.ReadToEndAsync()
    Wait-Fast5dTask $tail $watch $Channel.TimeoutSeconds
    Wait-Fast5dTask $Channel.ErrorTask $watch $Channel.TimeoutSeconds
    if(-not $Channel.Process.WaitForExit((Get-Fast5dRemainingMs $watch $Channel.TimeoutSeconds)) -or $Channel.Process.ExitCode -ne 0 -or $tail.Result -or $Channel.ErrorTask.Result){throw 'HostExit'}
    $Channel.Closed=$true
    [pscustomobject]@{SessionOpens=($live*$Channel.Count);MapiInitializations=$live;MapiUninitializations=$live;MapiUninitializeMs=$uninit;LibraryUnloadMs=$unload;ShutdownMs=[math]::Round($watch.Elapsed.TotalMilliseconds,3)}
}

# Length-prefixed fields preserve literal characters and route boundaries.
# Ignore changing free space when it does not alter any decision.
function Get-OPAFast6e2b2PlanHash([object[]]$Candidates,$Allocation){
    $stream=[IO.MemoryStream]::new()
    $writer=[IO.BinaryWriter]::new($stream,[Text.UTF8Encoding]::new($false,$true),$true)
    $sha=[Security.Cryptography.SHA256]::Create()
    try{
        $writer.Write([int]$Candidates.Count)
        foreach($m in $Candidates){
            $writer.Write([string]$m.EntryID);$writer.Write([string]$m.FolderId)
            $writer.Write([string]$m.SearchKey);$writer.Write([long]$m.DateFileTime)
            $writer.Write([string]$m.DateMode);$writer.Write([long]$m.SizeBytes)
        }
        $writer.Write([int]$Allocation.Groups.Count)
        foreach($g in $Allocation.Groups){
            $writer.Write([string]$g.ArchivePst);$writer.Write([int]$g.Part)
            $writer.Write([int]$g.TargetSegments.Count)
            foreach($segment in $g.TargetSegments){$writer.Write([string]$segment)}
            $writer.Write([int]$g.Items.Count)
            foreach($item in $g.Items){$writer.Write([string]$item.EntryID)}
        }
        $writer.Write([int]$Allocation.Deferred.Count)
        foreach($d in $Allocation.Deferred){$writer.Write([string]$d.EntryID);$writer.Write([string]$d.Reason)}
        $writer.Flush();$stream.Position=0
        return [BitConverter]::ToString($sha.ComputeHash($stream))
    }finally{$sha.Dispose();$writer.Dispose();$stream.Dispose()}
}

function Invoke-OPAFast6e2b2Plans {
    param([string]$SourcePst,[string]$ProfileName,[bool]$TestConfirmed,[datetime]$Cutoff,
          [ValidateRange(1,500)][int]$BatchSize,[ValidateRange(5,300)][int]$TimeoutSeconds,[switch]$Fixture,$History=$null)
    $watch=[Diagnostics.Stopwatch]::StartNew()
    $r=[pscustomobject]@{
        Schema='OPA.Fast6e2b2.Plans.1';Status='Blocked';Reason='Input';Stage='Input';Fixture=[bool]$Fixture
        Cutoff=$Cutoff;BatchSize=$BatchSize;NativeBits=0;ReaderProcesses=0;NativeScans=0;PlansCompleted=0
        SessionOpens=0;MapiInitializations=0;MapiUninitializations=0;ShutdownVerified=$false
        SnapshotStable=$null;PlanStable=$null;StartupMs=$null;MapiInitializeMs=$null
        FirstPlanMs=$null;RepeatMedianMs=$null;PlansTotalMs=0.0;ShutdownMs=$null;MapiUninitializeMs=$null
        LibraryUnloadMs=$null;TotalMs=0.0;Samples=@();Groups=@()
        SafeScans=0;HistoryRead=$false;HistoryFiltered=$false;WriterPermit=$false;WriterLaunches=0
        MoveInvocations=0;JournalWrites=0;CreatedFolders=0;ProductionReady=$false
    }
    $reader=$null;$ch=$null;$snapshot='';$plan='';$sameRows=$true;$samePlan=$true
    try{
        if(-not $TestConfirmed -or -not $ProfileName.Trim() -or $ProfileName -ieq 'OPA-FAST2C'){throw 'ExplicitTestOnly'}
        $source=Get-Fast2cLocalPath $SourcePst
        if([IO.Path]::GetExtension($source) -ine '.pst'){throw 'LocalPstRequired'}
        $r.Stage='Context'
        [void](Get-Fast6e2Context $source $ProfileName)
        $r.Stage='ReaderStartup'
        $build=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'BUILD-INFO.json') -Raw | ConvertFrom-Json
        if($build.Build -cnotin @('FAST6e2b2','FAST6e2c','FAST6e2d','FAST6e2e','FAST6e2f') -or ($null -ne $History -and $build.Build -cnotin @('FAST6e2c','FAST6e2d','FAST6e2e','FAST6e2f'))){throw 'PlanHostBuild'}
        $routes=$null -ne $History -and $History.ContainsKey('Routes')
        if($routes -and $build.Build -cnotin @('FAST6e2e','FAST6e2f')){throw 'RouteBuild'}
        $passes=if($routes){2}else{5}
        $reader=Open-Fast6d3Binary 'OPAFast6d1Reader.exe'
        $ch=Open-OPAFast6e2b2Channel $reader.Path $TimeoutSeconds -Fixture:$Fixture
        $r.ReaderProcesses=1;$r.StartupMs=$ch.StartupMs;$r.MapiInitializeMs=$ch.InitMs;$r.NativeBits=$ch.Bits
        if($ch.Bits -ne $build.NativeBits -or $ch.Fixture -ne [bool]$Fixture){throw 'PlanHostMismatch'}
        $r.Stage='Planning'
        for($i=1;$i -le $passes;$i++){
            Write-Verbose "FAST planning $i/$passes"
            $ch.SnapshotHash='';$ch.PlanHash=''
            $p=Invoke-OPAFast6e2bPlan $source $ProfileName $true Benchmark $Cutoff $BatchSize $TimeoutSeconds $ch $History
            $r.NativeScans=$ch.Count
            if($p.Status -cne 'BenchmarkCompleted'){$r.Stage=$p.Stage;throw $p.Reason}
            if($ch.Count -ne $i -or $p.NativeScans -ne 1 -or -not $ch.SnapshotHash -or -not $ch.PlanHash){throw 'PlanHostAccounting'}
            if($i -eq 1){$snapshot=$ch.SnapshotHash;$plan=$ch.PlanHash;$r.FirstPlanMs=$p.TotalMs}
            if($snapshot -cne $ch.SnapshotHash){$sameRows=$false}
            if($plan -cne $ch.PlanHash){$samePlan=$false}
            $t=$p.Timings
            $r.Samples+=@([pscustomobject]@{
                Pass=$i;Folders=$p.Folders;Rows=$p.Rows;ExceptionalRows=$p.ExceptionalRows;Eligible=$p.Eligible
                Selected=$p.Selected;Planned=$p.Planned;MetadataSkipped=$p.MetadataSkipped;CapacityDeferred=$p.CapacityDeferred
                Groups=$p.Groups;SnapshotMatchesFirst=($snapshot -ceq $ch.SnapshotHash);PlanMatchesFirst=($plan -ceq $ch.PlanHash)
                ResponseBytes=$ch.ResponseBytes;SessionMs=$ch.SessionMs;TableScanMs=$ch.TableScanMs
                FingerprintMs=$ch.FingerprintMs;NativeRequestMs=$t.NativeScanMs;DecodeMs=$t.NativeDecodeMs
                SelectionMs=$t.SelectionMs;RoutingMs=$t.RoutePlanningMs;AllocationMs=$t.MetadataAllocationMs
                ComparisonMs=$t.PlanComparisonMs;PlanMs=$p.TotalMs;Timings=$t
            })
            if($null -ne $History){
                if(-not $p.HistoryFiltered){throw 'IndexNotApplied'}
                $r.HistoryRead=$p.HistoryRead
                $r.HistoryFiltered=$true
                foreach($field in @('OlderOrdinary','MovedExcluded','IdentityConflicts','RetryCooldown','RetryDue','SafeExcluded','SafeMovedExcluded','SafeHeldExcluded','SafeThreatExcluded','SafeDeferredExcluded','SafeRetryCandidates','SelectionPhase')){
                    $r.Samples[-1] | Add-Member NoteProperty $field $p.$field
                }
            }
            $r.PlansCompleted++;$r.PlansTotalMs+=$p.TotalMs
            $r.Groups=$p.Groups
            Write-Verbose ("Pass {0} planned {1} in {2} ms" -f $i,$p.Planned,$p.TotalMs)
        }
        $r.Stage='Shutdown'
        Write-Verbose 'FAST6e2b2 closing native reader'
        $end=Stop-OPAFast6e2b2Channel $ch
        foreach($field in @('SessionOpens','MapiInitializations','MapiUninitializations','MapiUninitializeMs','LibraryUnloadMs','ShutdownMs')){$r.$field=$end.$field}
        $r.ShutdownVerified=$true
        $r.Stage='Completed';$r.SnapshotStable=$sameRows;$r.PlanStable=$samePlan
        $r.PlansTotalMs=[math]::Round($r.PlansTotalMs,3)
        if($sameRows -and $samePlan){
            if($routes){
                $r.RepeatMedianMs=$r.Samples[1].PlanMs
            }else{
                $repeat=@($r.Samples[1..4] | ForEach-Object {$_.PlanMs} | Sort-Object)
                $r.RepeatMedianMs=[math]::Round(($repeat[1]+$repeat[2])/2,3)
            }
            $r.Status=if($Fixture){'FixtureCompleted'}else{'DiagnosticsCompleted'}
            $r.Reason=if($routes){'TwoMatchingPlans'}else{'FiveMatchingPlans'}
        }else{
            $r.Status='Inconclusive'
            $r.Reason=if(-not $sameRows){'SnapshotChanged'}else{'PlanChanged'}
        }
    }catch{
        $r.Reason=if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,63}$'){$_.Exception.Message}else{'PlanHostFailure'}
    }finally{
        try{if($null -ne $ch){Close-Fast5dChannel $ch}}
        finally{if($null -ne $reader){$reader.Lease.Dispose()}}
        $watch.Stop();$r.TotalMs=[math]::Round($watch.Elapsed.TotalMilliseconds,3)
    }
    return $r
}
