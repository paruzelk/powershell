#requires -Version 5.1
. (Join-Path $PSScriptRoot 'Fast5Policy.ps1')
# Prepare exact group only. No executable launch or journal mutation.
function New-Fast6e1GroupRequest {
    [CmdletBinding()]param($Group,$Context,$Binding,[datetime]$Cutoff,[string]$Nonce)
    Assert-Fast6e1Context $Context
    if($Nonce -cnotmatch '^[a-f0-9]{32}$'){throw 'Fast6d2Nonce'}
    if($Binding.State -cne 'FolderBound' -or $Binding.WriterPermit -ne $false -or $Binding.StoreId -ine $Context.DestinationStore -or $Binding.RootId -ine $Context.DestinationRoot -or $Binding.FolderId -ine $Context.DestinationFolder -or $Group.SourceFolderId -ine $Context.SourceFolder){throw 'Fast6d2RouteIdentity'}
    $items=@($Group.Items)
    if($items.Count -lt 1 -or $items.Count -gt 500){throw 'Fast6d2GroupSize'}
    $year=[int]$Group.Year
    if($year -lt 1602 -or $year -gt 4499 -or [string]$Group.Quarter -cnotmatch '^Q[1-4]$'){throw 'Fast6d2RouteDate'}
    $quarter=[int]([string]$Group.Quarter).Substring(1)
    $begin=[datetime]::new($year,1+3*($quarter-1),1,0,0,0,[DateTimeKind]::Local)
    $lower=$begin.ToFileTimeUtc();$upper=[Math]::Min($begin.AddMonths(3).ToFileTimeUtc(),$Cutoff.ToFileTimeUtc())
    if($upper -le $lower){throw 'Fast6d2RouteDate'}
    $dateMode=[string]$items[0].DateMode
    if($dateMode -cnotin @('R','S')){throw 'Fast6d2DateMode'}
    $ids=@{};$keys=@{};$records=[Collections.Generic.List[object]]::new()
    foreach($item in $items){
        $id=[string]$item.EntryID;$key=[string]$item.SearchKey
        Assert-Fast2cHex $id;Assert-Fast2cHex $key
        if($ids.ContainsKey($id) -or $keys.ContainsKey($key) -or $item.FolderId -ine $Context.SourceFolder -or $item.DateMode -cne $dateMode){throw 'Fast6d2ItemScope'}
        $date=[long]$item.DateFileTime
        if($date -lt $lower -or $date -ge $upper -or ([datetime]$item.ArchiveDate).ToFileTimeUtc() -ne $date){throw 'Fast6d2RouteDate'}
        $ids[$id]=$true;$keys[$key]=$true
        $records.Add([pscustomobject]@{EntryId=$id;SearchKey=$key;DateFileTime=$date})
    }
    $intent=[pscustomobject]@{LowerFileTime=$lower;UpperFileTime=$upper;Items=$records.ToArray()}
    $lines=(New-Fast5Request -Intent $intent -Context $Context -Limit $items.Count -Nonce $Nonce).Split([char]10)
    $lines[0]='OPA-FAST6E1/1'
    $request=(@($lines[0..10])+@($dateMode)+@($lines[11..($lines.Length-1)])) -join [string][char]10
    [pscustomobject]@{DateMode=$dateMode;Request=$request;RequestSha256=(Get-Fast2cHash ([Text.Encoding]::ASCII.GetBytes($request)));Intent=$intent;Count=$items.Count;WriterPermit=$false}
}

function Assert-Fast6e1Context($Context){
    if($null -eq $Context){throw 'Fast6e1ContextMissing'}
    [void](ConvertTo-Fast3aInteger $Context.Pid 1 4294967295)
    [void](ConvertTo-Fast3aInteger $Context.Start 1 2650467743999999999)
    foreach($key in @('Store','Root','ProfileHex','SourceFolder','DestinationStore','DestinationRoot','DestinationFolder')){
        if($Context.$key -isnot [string]){throw 'Fast6e1ContextType'}
        Assert-Fast2cHex $Context.$key
    }
    if($Context.ProfileHex.Length -gt 256 -or $Context.ProfileHex.Length%4 -ne 0 -or $Context.Store -ieq $Context.DestinationStore){throw 'Fast6e1ContextScope'}
    $bytes=New-Object byte[] ($Context.ProfileHex.Length/2)
    for($i=0;$i -lt $bytes.Length;$i++){$bytes[$i]=[Convert]::ToByte($Context.ProfileHex.Substring(2*$i,2),16)}
    $profile=[Text.UnicodeEncoding]::new($false,$false,$true).GetString($bytes)
    if(-not $profile -or $profile -ieq 'OPA-FAST2C' -or $profile -match '[\x00-\x1F\x7F]'){throw 'Fast6e1Profile'}
}
