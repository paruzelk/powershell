#requires -Version 5.1
# Only accept a complete, correlated set. All native times are integer us.
function ConvertFrom-OPAFast6e2b1Run {
    param([string]$Text,[string]$Nonce,[ValidateSet(1,3)][int]$Count,[int]$Folders,[int]$Bits,[int]$ProcessIndex)
    if($Text.Length -gt 4096 -or $Nonce -cnotmatch '^[a-f0-9]{32}$' -or $Bits -notin @(32,64) -or $Folders -lt 1 -or $Folders -gt 4096){throw 'LifecycleScope'}
    $lines=@($Text -split '\r?\n')
    if($lines.Count -ne $Count+3 -or $lines[-1] -cne '' -or $lines[0] -cne "OPA-FAST6E2B1/1 $Nonce $Bits $Count $Folders"){throw 'LifecycleHeader'}
    $kind=if($Count -eq 1){'Separate'}else{'Shared'}
    $samples=[Collections.Generic.List[object]]::new()
    $fingerprints=[Collections.Generic.List[string]]::new()
    $fields=@('MapiLogonMs','IdentityMs','StoreOpenMs','HierarchyMs','FolderOpenMs','TableScanMs',
              'FolderReleaseMs','StoreReleaseMs','SessionReleaseMs','FingerprintMs','SessionTotalMs')
    $sessionsUs=0L
    for($i=1;$i -le $Count;$i++){
        if($lines[$i] -cnotmatch ('^S '+$i+' [0-9]{1,6} [0-9]{1,6} [A-F0-9]{64}( [0-9]{1,12}){11}$')){throw 'LifecycleSample'}
        $v=$lines[$i] -split ' '
        if([int]$v[2] -gt 100000 -or [int]$v[3] -gt 250000){throw 'LifecycleRowCount'}
        $fingerprints.Add(($v[2..4] -join '/'))
        $sample=[ordered]@{Mode=$kind;ProcessIndex=$ProcessIndex;SessionIndex=$i;HierarchyRows=[int]$v[2];Rows=[int]$v[3]}
        $sum=0L
        for($j=0;$j -lt $fields.Count;$j++){
            $us=[long]$v[5+$j]
            $sample[$fields[$j]]=$us/1000.0
            if($j -lt $fields.Count-1){$sum+=$us}
        }
        if($sum -gt $us){throw 'LifecycleSampleTime'}
        $sessionsUs+=$us
        $sample.OtherMs=($us-$sum)/1000.0
        $samples.Add([pscustomobject]$sample)
    }
    if($lines[$Count+1] -cnotmatch '^P( [0-9]{1,12}){5}$'){throw 'LifecycleTrailer'}
    $p=$lines[$Count+1] -split ' '
    $rest=[long]$p[5]-[long]$p[1]-[long]$p[2]-[long]$p[3]-[long]$p[4]-$sessionsUs
    if($rest -lt 0){throw 'LifecycleProcessTime'}
    $info=[pscustomobject]@{
        Mode=$kind;ProcessIndex=$ProcessIndex;Sessions=$Count;LibraryLoadMs=([long]$p[1]/1000.0)
        MapiInitializeMs=([long]$p[2]/1000.0);SessionsMs=($sessionsUs/1000.0)
        MapiUninitializeMs=([long]$p[3]/1000.0);LibraryUnloadMs=([long]$p[4]/1000.0)
        OtherMs=($rest/1000.0);NativeTotalMs=([long]$p[5]/1000.0)
        LaunchMs=0.0;WriteMs=0.0;WaitExitMs=0.0;DrainMs=0.0;ProcessMs=0.0
    }
    [pscustomobject]@{Info=$info;Samples=$samples.ToArray();Fingerprints=$fingerprints.ToArray()}
}

function Invoke-OPAFast6e2b1Comparison {
    param([string]$SourcePst,[string]$ProfileName,[bool]$TestConfirmed,[int]$TimeoutSeconds,[bool]$SharedFirst)
    $watch=[Diagnostics.Stopwatch]::StartNew()
    $r=[pscustomobject]@{
        Schema='OPA.Fast6e2b1.Lifecycle.1';Status='Blocked';Reason='Input';Stage='Input'
        SharedFirst=$SharedFirst;NativeBits=0;Folders=0;ProcessesStarted=0;NativeScansCompleted=0
        SnapshotStable=$null;SeparateTotalMs=$null;SharedTotalMs=$null;Speedup=$null
        Processes=@();Samples=@();TotalMs=0.0;HistoryRead=$false;SafeScans=0;WriterPermit=$false
        WriterLaunches=0;MoveInvocations=0;JournalWrites=0;CreatedFolders=0;ProductionReady=$false
    }
    $session=$null;$reader=$null;$baseline=$null;$stable=$true
    $separateMs=0.0;$sharedMs=0.0
    try{
        if(-not $TestConfirmed -or -not $ProfileName.Trim() -or $ProfileName -ieq 'OPA-FAST2C'){throw 'ExplicitTestOnly'}
        $source=Get-Fast2cLocalPath $SourcePst
        if([IO.Path]::GetExtension($source) -ine '.pst'){throw 'LocalPstRequired'}
        $r.Stage='Outlook'
        $ctx=Get-Fast6e2Context $source $ProfileName
        $session=Open-OPAFast6e2aSession $ctx $ProfileName
        Assert-Fast6e1SourceContext $session.Namespace $source $ProfileName $ctx
        if($session.Store.StoreID -ine $ctx.Store -or $session.Store.FilePath -ine $source -or $session.Root.EntryID -ine $ctx.Root){throw 'SourceRootMismatch'}
        $r.Stage='Folders'
        $folders=@(Get-OPAFast6e2bFolders $session)
        if(-not $folders.Count -or $folders[0].Id -ine $ctx.Root){throw 'RootMissing'}
        $r.Folders=$folders.Count
        $session.Snapshot=[pscustomobject]@{Folders=$folders}
        $scope=Get-Fast1ParityRequest $session
        $r.Stage='Reader'
        $reader=Open-Fast6d3Binary 'OPAFast6d1Reader.exe'
        $build=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'BUILD-INFO.json') -Raw | ConvertFrom-Json
        if($build.Build -cnotin @('FAST6e2b1','FAST6e2b2','FAST6e2c','FAST6e2d','FAST6e2e','FAST6e2f') -or $build.NativeBits -notin @(32,64)){throw 'LifecycleBuild'}
        $r.NativeBits=[int]$build.NativeBits
        $order=if($SharedFirst){@(3,1,1,1)}else{@(1,1,1,3)}
        foreach($count in $order){
            $r.Stage='Recheck'
            Assert-Fast6e1SourceContext $session.Namespace $source $ProfileName $ctx
            $nonce=[guid]::NewGuid().ToString('N')
            $wire=(@('OPA-FAST1/3',$nonce,[string]$ctx.Pid,[string]$ctx.Start,$ctx.Store,$ctx.Root,$ctx.ProfileHex) -join [char]10)+[char]10+$scope
            $action=if($count -eq 1){'--lifecycle-one'}else{'--lifecycle-three'}
            $r.Stage='NativeProcess'
            $r.ProcessesStarted++
            Write-Verbose ("FAST6e2b1 process {0}/4, sessions {1}" -f $r.ProcessesStarted,$count)
            $native=Invoke-Fast5bNative $reader.Path $action $wire ($count*$TimeoutSeconds)
            if($native.ExitCode -ne 0){
                if($native.Output -cmatch ('^OPA-FAST1/3 '+$nonce+' Blocked ([a-zA-Z][a-zA-Z0-9]{0,48}) [0-9]{1,10}\r?\n$')){throw $Matches[1]}
                throw 'LifecycleReaderFailed'
            }
            $r.Stage='NativeResponse'
            $parsed=ConvertFrom-OPAFast6e2b1Run $native.Output $nonce $count $r.Folders $r.NativeBits $r.ProcessesStarted
            foreach($field in @('LaunchMs','WriteMs','WaitExitMs','DrainMs')){
                $parsed.Info.$field=[math]::Round([double]$native.$field,3)
            }
            $parsed.Info.ProcessMs=[math]::Round([double]$native.TransportMs,3)
            if($parsed.Info.NativeTotalMs -gt $parsed.Info.ProcessMs+2){throw 'LifecycleWallTime'}
            foreach($key in $parsed.Fingerprints){
                if($null -eq $baseline){$baseline=$key}elseif($baseline -cne $key){$stable=$false}
            }
            $r.Processes+=@($parsed.Info)
            $r.Samples+=$parsed.Samples
            $r.NativeScansCompleted+=$count
            if($count -eq 1){$separateMs+=$native.TransportMs}else{$sharedMs+=$native.TransportMs}
            Write-Verbose ("{0} completed in {1} ms, MAPIUninitialize {2} ms" -f $parsed.Info.Mode,$parsed.Info.ProcessMs,$parsed.Info.MapiUninitializeMs)
        }
        $r.Stage='FinalCheck'
        Assert-Fast6e1SourceContext $session.Namespace $source $ProfileName $ctx
        $session.Snapshot=[pscustomobject]@{Folders=@(Get-OPAFast6e2bFolders $session)}
        if((Get-Fast1ParityRequest $session) -cne $scope){$stable=$false}
        $r.SeparateTotalMs=[math]::Round($separateMs,3)
        $r.SharedTotalMs=[math]::Round($sharedMs,3)
        $r.SnapshotStable=$stable
        if($stable -and $sharedMs -gt 0){
            $r.Status='DiagnosticsCompleted';$r.Reason='SixMatchingScans'
            $r.Speedup=[math]::Round($separateMs/$sharedMs,3)
        }else{$r.Status='Inconclusive';$r.Reason='SnapshotChanged'}
        $r.Stage='Completed'
    }catch{
        $r.Reason=if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,63}$'){$_.Exception.Message}else{'LifecycleFailure'}
    }finally{
        try{if($null -ne $reader){$reader.Lease.Dispose()}}
        finally{if($null -ne $session){Close-Fast1ParityContext $session}}
        $watch.Stop();$r.TotalMs=[math]::Round($watch.Elapsed.TotalMilliseconds,3)
    }
    return $r
}
