#requires -Version 5.1
. (Join-Path $PSScriptRoot 'Fast5hReceipt.ps1')
function Assert-Fast5iReceipt($Intent,$Returned,$Receipt,$Previous){
    $r=$Receipt.Record;$i=$Intent.Record;$p=$Previous.Record
    if($r.Kind -cne 'Normal' -or $r.ObservationSource -cne 'ReusableHost' -or $r.HostReceiptStage -cne 'FAST5h' -or $r.HostReceiptConsent -isnot [bool] -or -not $r.HostReceiptConsent){throw 'Fast5iHostProvenance'}
    if($p.Kind -cne 'Normal' -or $p.ObservationSource -cne 'IndependentProcess' -or $p.Sequence -ne ($i.Sequence-1) -or $i.PreviousHash -cne $Previous.Hash){throw 'Fast5iCalibrationProvenance'}
    Assert-Fast3bReturn $Returned.Record $i $Intent.Hash
    Assert-Fast4Receipt $r $i $Intent.Hash $Returned $p.Observation.DestinationRowsAfter
    Assert-Fast5hTransition $r.HostPreObservation $r.Observation @($i.Items) $Returned $p.Observation.DestinationRowsAfter
    Assert-Fast5hShutdown $r.HostShutdown
}
function Get-Fast5iLedgerDigest([string]$Directory){
    $files=@(Get-ChildItem -LiteralPath $Directory -Force | Sort-Object Name)
    if($files.Count -gt 4003){throw 'GroupLedgerLimit'}
    $lines=[Collections.Generic.List[string]]::new()
    foreach($f in $files){
        if($f.PSIsContainer -or ($f.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $f.Length -gt 16MB){throw 'Fast5iEvidenceScope'}
        $hash=(Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash
        $lines.Add($f.Name+' '+$f.Length+' '+$hash)
    }
    Get-Fast2cHash ([Text.Encoding]::UTF8.GetBytes(($lines -join [string][char]10)))
}
