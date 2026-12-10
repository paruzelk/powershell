#requires -Version 5.1
# One-shot isolated pilot utilities. Only fixed filenames below a new local root.
function Get-Fast2cLocalPath([string]$Path,[bool]$Directory=$false){
    if($Path -notmatch '^[A-Za-z]:\\'){throw 'PilotLocalPathRequired'}
    $full=[IO.Path]::GetFullPath($Path)
    $item=Get-Item -LiteralPath $full -Force -ErrorAction Stop
    if([bool]$item.PSIsContainer -ne $Directory -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'PilotRedirectedPath'}
    $d=if($Directory){[IO.DirectoryInfo]::new($full)}else{[IO.FileInfo]::new($full).Directory}
    while($null -ne $d){if($d.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'PilotRedirectedAncestor'};$d=$d.Parent}
    return $full
}
function Write-Fast2cEvidence([string]$Path,$Record){
    $utf8=[Text.UTF8Encoding]::new($false,$true)
    $bytes=$utf8.GetBytes((ConvertTo-Json -InputObject $Record -Depth 12 -Compress)+[char]10)
    if($bytes.Length -gt 4MB){throw 'PilotEvidenceLimit'}
    $stream=[IO.FileStream]::new($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try{$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
    if((Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -ine (Get-Fast2cHash $bytes)){throw 'PilotEvidenceReadback'}
}
function Get-Fast2cHash([byte[]]$Bytes){
    $sha=[Security.Cryptography.SHA256]::Create()
    try{return ([BitConverter]::ToString($sha.ComputeHash($Bytes))).Replace('-','')}finally{$sha.Dispose()}
}
function Assert-Fast2cHex([string]$Value){if($Value -notmatch '^(?:[0-9A-Fa-f]{2}){1,4096}$'){throw 'PilotIdentityEncoding'}}
function ConvertFrom-Fast2cPlan([string]$Text,[string]$Nonce,[int]$Limit,[long]$Lower,[long]$Upper){
    if($Text.Length -gt 200000){throw 'PilotPlanLimit'}
    $lines=@($Text.TrimEnd([char]13,[char]10) -split '\r?\n')
    if($lines[0] -cnotmatch ('^OPA-FAST2C/1 '+$Nonce+' Plan ([0-9]{1,2})$')){throw 'PilotPlanResponse'}
    $count=[int]$Matches[1]
    if($count -gt $Limit -or $lines.Count -ne $count+1){throw 'PilotPlanCount'}
    $ids=@{};$keys=@{}
    for($i=1;$i -lt $lines.Count;$i++){
        $parts=$lines[$i] -split ' '
        if($parts.Count -ne 3){throw 'PilotPlanRow'}
        Assert-Fast2cHex $parts[0];Assert-Fast2cHex $parts[1]
        if($parts[2] -cnotmatch '^[0-9]{1,19}$'){throw 'PilotPlanDate'}
        $date=[long]$parts[2]
        if($date -lt $Lower -or $date -ge $Upper -or $ids.ContainsKey($parts[0]) -or $keys.ContainsKey($parts[1])){throw 'PilotPlanIdentity'}
        $ids[$parts[0]]=$true;$keys[$parts[1]]=$true
        [pscustomobject]@{EntryId=$parts[0];SearchKey=$parts[1];DateFileTime=$date}
    }
}
function ConvertFrom-Fast2cObservation([string]$Text,[string]$Nonce,[object[]]$Items){
    if($Text.Length -gt 100000){throw 'PilotObservationLimit'}
    $lines=@($Text.TrimEnd([char]13,[char]10) -split '\r?\n')
    if($lines[0] -cnotmatch ('^OPA-FAST2C/1 '+$Nonce+' Observed (\d{1,2}) (\d{1,2}) (\d{1,2}) (\d{1,6}) (\d{1,6})$')){throw 'PilotObservationResponse'}
    $m=[int]$Matches[1];$n=[int]$Matches[2];$u=[int]$Matches[3];$s=[int]$Matches[4];$d=[int]$Matches[5]
    if($m+$n+$u -ne $Items.Count -or $lines.Count -ne $Items.Count+1 -or $s -gt 250000 -or $d -gt 250000 -or $m -gt $d){throw 'PilotObservationCount'}
    $rows=[Collections.Generic.List[object]]::new();$dest=@{};$mc=0;$nc=0;$uc=0
    for($i=0;$i -lt $Items.Count;$i++){
        $line=$lines[$i+1];$archive='';$disposition='Unknown'
        if($line -cmatch '^M ((?:[0-9A-Fa-f]{2}){1,4096})$'){
            $archive=$Matches[1];if($dest.ContainsKey($archive)){throw 'PilotDuplicateDestination'};$dest[$archive]=$true;$mc++;$disposition='MovedObserved'
        }elseif($line -ceq 'N'){$nc++;$disposition='NotMovedObserved'}elseif($line -ceq 'U'){$uc++}else{throw 'PilotObservationRow'}
        [void]$rows.Add([pscustomobject]@{EntryId=$Items[$i].EntryId;SearchKey=$Items[$i].SearchKey;Disposition=$disposition;ArchiveEntryId=$archive})
    }
    if($m -ne $mc -or $n -ne $nc -or $u -ne $uc){throw 'PilotObservationCount'}
    [pscustomobject]@{MovedObserved=$m;NotMovedObserved=$n;Unknown=$u;SourceRowsAfter=$s;DestinationRowsAfter=$d;Rows=$rows.ToArray()}
}
function Invoke-Fast2cNative([string]$Exe,[string]$Mode,[string]$Request,[int]$TimeoutSeconds){
    $si=[Diagnostics.ProcessStartInfo]::new();$si.FileName=$Exe;$si.Arguments=$Mode;$si.UseShellExecute=$false;$si.CreateNoWindow=$true
    $si.RedirectStandardInput=$true;$si.RedirectStandardOutput=$true;$si.RedirectStandardError=$true
    $p=[Diagnostics.Process]::Start($si)
    try{
        [void]$p.Handle;$out=$p.StandardOutput.ReadToEndAsync();$err=$p.StandardError.ReadToEndAsync()
        $bytes=[Text.Encoding]::ASCII.GetBytes($Request)
        $write=$p.StandardInput.BaseStream.WriteAsync($bytes,0,$bytes.Length)
        if(-not $write.Wait($TimeoutSeconds*1000)){throw 'PilotRequestTimeout'}
        $p.StandardInput.Close()
        if(-not $p.WaitForExit($TimeoutSeconds*1000)){throw 'PilotHelperTimeout'}
        if(-not $out.Wait(2000) -or -not $err.Wait(2000) -or $err.Result){throw 'PilotResponseFailure'}
        [pscustomobject]@{ExitCode=[int]$p.ExitCode;Output=$out.Result}
    }finally{
        # Only the explicitly created pilot helper; never Outlook or Safe.
        if(-not $p.HasExited){try{$p.Kill();[void]$p.WaitForExit(5000)}catch{}}
        $p.Dispose()
    }
}
function Assert-Fast2cFresh([string]$Root){
    foreach($name in @('Fast2c.owner.json','Fast2c.intent.json','Fast2c.outcome.json','Fast2c.return.json','OutlookPOP3Archive-Transactions')){
        if(Test-Path -LiteralPath (Join-Path $Root $name)){throw 'PilotAlreadyClaimedOrSafeHistory'}
    }
}
