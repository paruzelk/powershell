#requires -Version 5.1
. (Join-Path $PSScriptRoot 'Fast5cDiagnostics.ps1')
function Get-Fast5dRemainingMs($Watch,[int]$TimeoutSeconds){
    $remaining=[double]$TimeoutSeconds*1000-$Watch.Elapsed.TotalMilliseconds
    if($remaining -le 0){throw 'Fast5dTimeout'}
    return [int][Math]::Ceiling($remaining)
}
function Wait-Fast5dTask($Task,$Watch,[int]$TimeoutSeconds){
    if(-not $Task.Wait((Get-Fast5dRemainingMs $Watch $TimeoutSeconds))){throw 'Fast5dTimeout'}
}
function Read-Fast5dHeader($Channel,$Watch){
    $task=$Channel.Process.StandardOutput.ReadLineAsync()
    Wait-Fast5dTask $task $Watch $Channel.TimeoutSeconds
    $header=$task.Result
    if($null -eq $header -or $header.Length -gt 256){throw 'Fast5dHeader'}
    return $header
}
function Send-Fast5dFrame($Channel,[string]$Nonce,[string]$Mode,[string]$Payload,$Watch){
    if($Nonce -cnotmatch '^[a-f0-9]{32}$' -or $Mode -cnotin @('Combined','PlanOnly','ObserveOnly','Stop') -or $Payload.Length -gt 16MB -or $Payload -cmatch '[^\x0A\x20-\x7E]'){throw 'Fast5dFrame'}
    if(($Mode -ceq 'Stop') -ne ($Payload.Length -eq 0)){throw 'Fast5dFrameLength'}
    $wire='OPA-FAST5D/1 '+$Nonce+' '+$Mode+' '+[string]$Payload.Length+[char]10+$Payload
    $bytes=[Text.Encoding]::ASCII.GetBytes($wire)
    $task=$Channel.Process.StandardInput.BaseStream.WriteAsync($bytes,0,$bytes.Length)
    Wait-Fast5dTask $task $Watch $Channel.TimeoutSeconds
    $task=$Channel.Process.StandardInput.BaseStream.FlushAsync()
    Wait-Fast5dTask $task $Watch $Channel.TimeoutSeconds
}
function Close-Fast5dChannel($Channel){
    if($null -eq $Channel){return}
    $p=$Channel.Process
    try{
        # EOF allows native scope unwinding. Only terminate our own helper
        # if it cannot exit within the exceptional-path grace period.
        try{$p.StandardInput.Close()}catch{}
        if(-not $p.HasExited -and -not $p.WaitForExit($Channel.TimeoutSeconds*1000)){
            try{$p.Kill();[void]$p.WaitForExit(5000)}catch{}
        }
    }finally{$p.Dispose()}
}
function Open-Fast5dChannel([string]$Exe,[int]$TimeoutSeconds,[switch]$Fixture){
    $token=[guid]::NewGuid().ToString('N')
    $si=[Diagnostics.ProcessStartInfo]::new();$si.FileName=$Exe
    $si.Arguments=$(if($Fixture){'--fixture '+$token}else{'--host '+$token})
    $si.UseShellExecute=$false;$si.CreateNoWindow=$true
    $si.RedirectStandardInput=$true;$si.RedirectStandardOutput=$true;$si.RedirectStandardError=$true
    $watch=[Diagnostics.Stopwatch]::StartNew();$p=[Diagnostics.Process]::Start($si)
    $channel=[pscustomobject]@{Process=$p;Token=$token;TimeoutSeconds=$TimeoutSeconds;Fixture=[bool]$Fixture;Count=0;Closed=$false;Poisoned=$false;InitMs=0.0;StartupMs=0.0;ErrorTask=$null;Nonces=@{}}
    try{
        [void]$p.Handle;$channel.ErrorTask=$p.StandardError.ReadToEndAsync()
        $ready=Read-Fast5dHeader $channel $watch
        if($ready -cnotmatch ('^OPA-FAST5D/1 '+$token+' Ready ([01]) ([0-9]{1,15})$')){throw 'Fast5dReady'}
        if([int]$Matches[1] -ne $(if($Fixture){0}else{1})){throw 'Fast5dReadyMode'}
        $channel.InitMs=[long]$Matches[2]/1000.0;$channel.StartupMs=[Math]::Round($watch.Elapsed.TotalMilliseconds,3)
        return $channel
    }catch{Close-Fast5dChannel $channel;throw}
}
function Invoke-Fast5dRequest($Channel,[string]$Nonce,[string]$Mode,[string]$Request){
    if($Channel.Closed -or $Channel.Poisoned -or $Channel.Count -ge 15 -or $Nonce -ceq $Channel.Token -or $Channel.Nonces.ContainsKey($Nonce) -or $Mode -cnotin @('Combined','PlanOnly','ObserveOnly')){throw 'Fast5dRequestState'}
    $watch=[Diagnostics.Stopwatch]::StartNew();$Channel.Poisoned=$true
    Send-Fast5dFrame $Channel $Nonce $Mode $Request $watch
    $header=Read-Fast5dHeader $Channel $watch
    if($header -cnotmatch ('^OPA-FAST5D/1 '+$Nonce+' Result ([0-9]{1,8})$')){throw 'Fast5dResultHeader'}
    $length=[int]$Matches[1]
    if($length -lt 1 -or $length -gt 16MB){throw 'Fast5dResultLength'}
    $buffer=New-Object char[] $length;$offset=0
    while($offset -lt $length){
        $task=$Channel.Process.StandardOutput.ReadAsync($buffer,$offset,$length-$offset)
        Wait-Fast5dTask $task $watch $Channel.TimeoutSeconds
        $n=$task.Result;if($n -le 0){throw 'Fast5dTruncatedResponse'}
        $offset+=$n
    }
    $output=[string]::new($buffer)
    if($output -cmatch '[^\x0A\x20-\x7E]' -or -not $output.EndsWith([string][char]10)){throw 'Fast5dResponseEncoding'}
    $Channel.Count++;$Channel.Nonces[$Nonce]=$true;$Channel.Poisoned=$false
    [pscustomobject]@{Output=$output;RequestMs=[Math]::Round($watch.Elapsed.TotalMilliseconds,3)}
}
function Stop-Fast5dChannel($Channel){
    if($Channel.Closed -or $Channel.Poisoned){throw 'Fast5dStopState'}
    $watch=[Diagnostics.Stopwatch]::StartNew();$Channel.Poisoned=$true
    Send-Fast5dFrame $Channel $Channel.Token 'Stop' '' $watch
    $Channel.Process.StandardInput.Close()
    $header=Read-Fast5dHeader $Channel $watch
    if($header -cnotmatch ('^OPA-FAST5D/1 '+$Channel.Token+' Shutdown ([0-9]{1,2}) ([0-9]{1,2}) ([01]) ([01]) ([0-9]{1,15}) ([0-9]{1,15})$')){throw 'Fast5dShutdown'}
    $requests=[int]$Matches[1];$sessions=[int]$Matches[2];$init=[int]$Matches[3];$uninit=[int]$Matches[4];$uninitMs=[long]$Matches[5]/1000.0;$unloadMs=[long]$Matches[6]/1000.0
    $expected=$(if($Channel.Fixture){0}else{1})
    if($requests -ne $Channel.Count -or $sessions -ne ($expected*$requests) -or $init -ne $expected -or $uninit -ne $expected){throw 'Fast5dShutdownCounts'}
    $tail=$Channel.Process.StandardOutput.ReadToEndAsync()
    Wait-Fast5dTask $tail $watch $Channel.TimeoutSeconds
    Wait-Fast5dTask $Channel.ErrorTask $watch $Channel.TimeoutSeconds
    if(-not $Channel.Process.WaitForExit((Get-Fast5dRemainingMs $watch $Channel.TimeoutSeconds)) -or $Channel.Process.ExitCode -ne 0 -or $tail.Result -or $Channel.ErrorTask.Result){throw 'Fast5dExit'}
    $Channel.Closed=$true;$Channel.Poisoned=$false
    [pscustomobject]@{Requests=$requests;SessionOpens=$sessions;MapiInitializations=$init;MapiUninitializations=$uninit;MapiUninitializeMs=$uninitMs;LibraryUnloadMs=$unloadMs;ShutdownMs=[Math]::Round($watch.Elapsed.TotalMilliseconds,3)}
}
function Invoke-Fast5dSample($Channel,[string]$Nonce,[string]$Phase,[string]$Request,[int]$Iteration){
    $r=Invoke-Fast5dRequest $Channel $Nonce $Phase $Request
    $parsed=ConvertFrom-Fast5cCleanup $r.Output
    if($parsed.Cleanup.MapiUninitializeMs -ne 0 -or $parsed.Cleanup.LibraryUnloadMs -ne 0){throw 'Fast5dUnexpectedRequestShutdown'}
    $metric=[ordered]@{Iteration=$Iteration;Phase=$Phase;ProcessMs=$r.RequestMs;ContextMs=$parsed.Timing.ContextMs;TablesMs=$parsed.Timing.TablesMs;ActionMs=$parsed.Timing.ActionMs;TableScans=$parsed.Timing.TableScans;OuterCleanupMs=$parsed.Lifecycle.OuterCleanupMs}
    foreach($name in @('InventoryCleanupMs','FolderReleaseMs','StoreReleaseMs','SessionReleaseMs','MapiUninitializeMs','LibraryUnloadMs','CleanupResidualMs')){$metric[$name]=$parsed.Cleanup.$name}
    foreach($name in @('NativeParseMs','NativeRunMs')){$metric[$name]=$parsed.Lifecycle.$name}
    [pscustomobject]@{Output=$parsed.Output;Metric=[pscustomobject]$metric}
}
