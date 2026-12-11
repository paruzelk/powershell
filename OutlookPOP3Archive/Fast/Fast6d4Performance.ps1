#requires -Version 5.1
. (Join-Path $PSScriptRoot 'Fast6d3Live.ps1')
. (Join-Path $PSScriptRoot 'Fast5dHost.ps1')
function New-Fast6d4Metrics {
    [pscustomobject]@{BackupHashMs=0.0;ReplayMs=0.0;SelectionMs=0.0;AllocationMs=0.0;DestinationMs=0.0;PreclaimMs=0.0;JournalMs=0.0;WriterMs=0.0;WriterActionMs=0.0;WriterTablesMs=0.0;WriterCleanupMs=0.0;ReceiptMs=0.0;RecoveryMs=0.0;HostStartupMs=0.0;HostShutdownMs=0.0;HostUninitializeMs=0.0;HostProcesses=0;HostRequests=0;HostSessions=0;HostNormalShutdowns=0;HostFallbacks=0;IndependentPreclaims=0;IndependentReceipts=0}
}
function New-Fast6d4HostState([string]$Path,[int]$TimeoutSeconds,$Metrics){
    [pscustomobject]@{Path=$Path;TimeoutSeconds=$TimeoutSeconds;Metrics=$Metrics;Channel=$null;Disabled=$false}
}
function Stop-Fast6d4PreclaimHost($State){
    if($null -eq $State -or $null -eq $State.Channel){return}
    $ch=$State.Channel;$State.Channel=$null
    $watch=[Diagnostics.Stopwatch]::StartNew()
    try{
        if($ch.Poisoned){throw 'Fast6d4HostPoisoned'}
        $shutdown=Stop-Fast5dChannel $ch
        $State.Metrics.HostNormalShutdowns++
        $State.Metrics.HostSessions+=$shutdown.SessionOpens
        $State.Metrics.HostUninitializeMs+=$shutdown.MapiUninitializeMs
    }catch{
        # No receipt depends on this read-only host. Do not retry a poisoned channel.
        $State.Disabled=$true
    }finally{
        Close-Fast5dChannel $ch
        $State.Metrics.HostShutdownMs+=$watch.Elapsed.TotalMilliseconds
    }
}
function Read-Fast6d4Preclaim($State,$Claim,$Context,[string]$Observer,[int]$TimeoutSeconds){
    $watch=[Diagnostics.Stopwatch]::StartNew()
    try{
        if($null -ne $State -and -not $State.Disabled){
            try{
                if($null -ne $State.Channel -and $State.Channel.Count -ge 15){Stop-Fast6d4PreclaimHost $State}
                if(-not $State.Disabled){
                    if($null -eq $State.Channel){
                        $State.Channel=Open-Fast5dChannel $State.Path $State.TimeoutSeconds
                        $State.Metrics.HostProcesses++
                        $State.Metrics.HostStartupMs+=$State.Channel.StartupMs
                    }
                    $r=Convert-Fast6d3ClaimRequest $Claim $Context
                    $reply=Invoke-Fast5dSample $State.Channel $Claim.Nonce 'ObserveOnly' $r.Request ($State.Channel.Count+1)
                    $obs=ConvertFrom-Fast5Observation $reply.Output $Claim.Nonce @($Claim.Items)
                    Assert-Fast3aObservation $obs @($Claim.Items)
                    $State.Metrics.HostRequests++
                    return $obs
                }
            }catch{
                $State.Disabled=$true
                Stop-Fast6d4PreclaimHost $State
                $State.Metrics.HostFallbacks++
            }
        }
        $State.Metrics.IndependentPreclaims++
        return (Read-Fast6d3Observation $Claim $Context $Observer $TimeoutSeconds)
    }finally{$State.Metrics.PreclaimMs+=$watch.Elapsed.TotalMilliseconds}
}
function Get-Fast6d4TimingSummary($Metrics){
    $result=[ordered]@{}
    foreach($property in $Metrics.PSObject.Properties){
        $result[$property.Name]=if($property.Name.EndsWith('Ms')){[Math]::Round([double]$property.Value,2)}else{[int]$property.Value}
    }
    [pscustomobject]$result
}
