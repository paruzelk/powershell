#requires -Version 5.1
. (Join-Path $PSScriptRoot 'Fast6d3Journal.ps1')
. (Join-Path $PSScriptRoot 'Fast6d1Metadata.ps1')
# Reuse original Safe folder classification and routing, not Safe writer.
$reference=Join-Path $PSScriptRoot 'SafeReference'
. (Join-Path $reference 'SystemFolders.ps1')
. (Join-Path $reference 'ArchivePlanner.ps1')
. (Join-Path $reference 'ArchiveGrouping.ps1')
function Release-OPAComObject {param([object]$Object) Release-Fast6c1Com $Object}
function Open-Fast6d3Binary([string]$Name){
    $path=Get-Fast2cLocalPath (Join-Path $PSScriptRoot $Name)
    $lines=@(Get-Content -LiteralPath (Join-Path $PSScriptRoot 'SHA256SUMS.txt') | Where-Object {$_ -match ('^[a-fA-F0-9]{64}  '+[regex]::Escape($Name)+'$')})
    if($lines.Count -ne 1){throw 'Fast6d3BinaryManifest'}
    $lease=[IO.FileStream]::new($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try{
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$hash=([BitConverter]::ToString($sha.ComputeHash($lease))).Replace('-','')}finally{$sha.Dispose()}
        if($hash -ine ($lines[0] -split ' ')[0]){throw 'Fast6d3BinaryHash'}
        [pscustomobject]@{Path=$path;Lease=$lease}
    }catch{$lease.Dispose();throw}
}
function Get-Fast6d3Store($Namespace,[string]$Path,[switch]$AllowMissing){
    $stores=$Namespace.Stores;$selected=$null;$count=0
    try{
        for($i=1;$i -le $stores.Count;$i++){
            $st=$stores.Item($i)
            if([string]$st.FilePath -ieq $Path){$count++;if($count -eq 1){$selected=$st}else{Release-Fast6c1Com $st}}else{Release-Fast6c1Com $st}
        }
        if($count -eq 0 -and $AllowMissing){return $null}
        if($count -ne 1){throw 'Fast6d3AttachedStore'}
        $sid=[string]$selected.StoreID;Assert-Fast2cHex $sid
        $accounts=$Namespace.Accounts
        try{
            for($i=1;$i -le $accounts.Count;$i++){
                $account=$null;$delivery=$null
                try{$account=$accounts.Item($i);$delivery=$account.DeliveryStore;if($null -ne $delivery -and [string]$delivery.StoreID -ieq $sid){throw 'Fast6d3DeliveryStoreForbidden'}}
                finally{Release-Fast6c1Com $delivery;Release-Fast6c1Com $account}
            }
        }finally{Release-Fast6c1Com $accounts}
        $default=$Namespace.DefaultStore
        try{if($null -ne $default -and [string]$default.StoreID -ieq $sid){throw 'Fast6d3DefaultStoreForbidden'}}finally{Release-Fast6c1Com $default}
        $result=$selected;$selected=$null;return $result
    }finally{Release-Fast6c1Com $selected;Release-Fast6c1Com $stores}
}
function Open-Fast6d3Session([string]$Source,[string]$Backup){
    if([Threading.Thread]::CurrentThread.GetApartmentState().ToString() -ne 'STA' -or -not [Environment]::UserInteractive){throw 'Fast6d3InteractiveSTA'}
    $sid=[Diagnostics.Process]::GetCurrentProcess().SessionId
    $procs=@(Get-Process OUTLOOK -ErrorAction SilentlyContinue | Where-Object SessionId -eq $sid)
    if($sid -eq 0 -or $procs.Count -ne 1){throw 'Fast6d3ExistingOutlook'}
    $p=$procs[0];$app=$null;$ns=$null;$store=$null;$root=$null
    try{
        $app=[Runtime.InteropServices.Marshal]::GetActiveObject('Outlook.Application');$ns=$app.Session
        if([string]$ns.CurrentProfileName -cne 'OPA-FAST2C'){throw 'Fast6d3IsolatedProfileRequired'}
        $backupStore=Get-Fast6d3Store $ns $Backup -AllowMissing
        if($null -ne $backupStore){Release-Fast6c1Com $backupStore;throw 'Fast6d3BackupAttached'}
        $store=Get-Fast6d3Store $ns $Source;$root=$store.GetRootFolder()
        $ctx=[pscustomobject]@{Pid=$p.Id;Start=$p.StartTime.ToUniversalTime().ToFileTimeUtc();Store=[string]$store.StoreID;Root=[string]$root.EntryID;ProfileHex=[BitConverter]::ToString([Text.Encoding]::Unicode.GetBytes('OPA-FAST2C')).Replace('-','')}
        Assert-Fast2cHex $ctx.Store;Assert-Fast2cHex $ctx.Root
        if([string]$root.StoreID -ine $ctx.Store){throw 'Fast6d3RootIdentity'}
        [pscustomobject]@{App=$app;Namespace=$ns;Store=$store;Root=$root;Context=$ctx;Source=$Source}
    }catch{foreach($o in @($root,$store,$ns,$app)){Release-Fast6c1Com $o};throw}
}
function Close-Fast6d3Session($Session){
    if($null -ne $Session){foreach($o in @($Session.Root,$Session.Store,$Session.Namespace,$Session.App)){Release-Fast6c1Com $o}}
}
function Assert-Fast6d3Session($Session){
    $p=Get-Process -Id $Session.Context.Pid -ErrorAction Stop
    if($p.ProcessName -ine 'OUTLOOK' -or $p.StartTime.ToUniversalTime().ToFileTimeUtc() -ne $Session.Context.Start -or [string]$Session.Namespace.CurrentProfileName -cne 'OPA-FAST2C' -or [string]$Session.Store.FilePath -ine $Session.Source -or [string]$Session.Store.StoreID -cne $Session.Context.Store -or [string]$Session.Root.EntryID -cne $Session.Context.Root){throw 'Fast6d3SessionChanged'}
}
function Get-Fast6d3Folders($Session){
    Clear-OPAWellKnownFolderCache
    $map=Get-OPAWellKnownFolderEntryIds -Store $Session.Store
    $folders=@(Get-OPAEligiblePop3MailFolders -RootFolder $Session.Root -WellKnownEntryIdMap $map -IncludeRootMail -IncludeEmptyFolders)
    if($folders.Count -gt 4096){throw 'Fast6d3FolderLimit'}
    $seen=@{}
    foreach($f in $folders){
        $id=[string]$f.EntryID;Assert-Fast2cHex $id
        if($seen.ContainsKey($id) -or [string]$f.StoreID -ine $Session.Context.Store){throw 'Fast6d3FolderIdentity'}
        $seen[$id]=$true
        $path=[string]$f.FolderPath;$name=[string]$f.Name
        [pscustomobject]@{Id=$id;Folder=$f;Path=$path;Name=$name;Sent=[bool](Test-OPASentLikeFolder -Name $name -EntryID $id -WellKnownEntryIdMap $map -FolderPath $path -Store $Session.Store)}
    }
}
function Read-Fast6d3Metadata($Session,[object[]]$Folders,[string]$Reader,[datetime]$Cutoff,[int]$TimeoutSeconds){
    Assert-Fast6d3Session $Session
    $nonce=[guid]::NewGuid().ToString('N');$c=$Session.Context
    $lines=[Collections.Generic.List[string]]::new()
    foreach($v in @('OPA-FAST1/3',$nonce,[string]$c.Pid,[string]$c.Start,$c.Store,$c.Root,$c.ProfileHex,[string]$Folders.Count)){$lines.Add([string]$v)}
    foreach($f in $Folders){$lines.Add($f.Id);$lines.Add($(if($f.Sent){'S'}else{'R'}))}
    $request=($lines -join [string][char]10)+[char]10
    $r=Invoke-Fast2cNative $Reader '--parity' $request $TimeoutSeconds
    if($r.ExitCode -ne 0 -or $r.Output.Length -gt 33555000){throw 'Fast6d3ReaderBlocked'}
    $rows=@($r.Output.TrimEnd([char]13,[char]10) -split '\r?\n')
    if($rows[0] -cnotmatch ('^OPA-FAST6D1/1 '+$nonce+' ParityRows (32|64) [0-9]{1,6}$')){throw 'Fast6d3ReaderResponse'}
    $metadata=@{};$keys=@{};$candidates=[Collections.Generic.List[object]]::new();$cursor=1;$total=0;$exceptional=0
    for($f=0;$f -lt $Folders.Count;$f++){
        if($cursor -ge $rows.Count-1 -or $rows[$cursor] -cnotmatch '^F ([0-9]{1,4}) ([0-9]{1,6})$'){throw 'Fast6d3ReaderFolder'}
        $idx=[int]$Matches[1];$count=[int]$Matches[2];$cursor++
        if($idx -ne $f -or $total+$count -gt 250000){throw 'Fast6d3ReaderCount'}
        $meta=$Folders[$f]
        for($i=0;$i -lt $count;$i++){
            if($cursor -ge $rows.Count-1){throw 'Fast6d3ReaderCount'}
            $m=ConvertFrom-Fast6d1MetadataRow $rows[$cursor];$cursor++
            if($metadata.ContainsKey($m.EntryID)){throw 'Fast6d3DuplicateRow'}
            $m | Add-Member NoteProperty FolderId $meta.Id
            $m | Add-Member NoteProperty DateMode $(if($meta.Sent){'S'}else{'R'})
            $metadata[$m.EntryID]=$m
            if($m.SearchKey){if(-not $keys.ContainsKey($m.SearchKey)){$keys[$m.SearchKey]=0};$keys[$m.SearchKey]++}
            if(-not $m.Ordinary){$exceptional++;continue}
            $date=[datetime]::FromFileTimeUtc($m.DateFileTime).ToLocalTime()
            if($date -lt $Cutoff){$candidates.Add([pscustomobject]@{EntryID=$m.EntryID;FolderId=$meta.Id;ArchiveDate=$date})}
        }
        $total+=$count
    }
    if($cursor -ne $rows.Count-1 -or $rows[$cursor] -cnotmatch '^Z ([0-9]{1,6})$' -or [int]$Matches[1] -ne $total){throw 'Fast6d3ReaderCount'}
    Assert-Fast6d3Session $Session
    [pscustomobject]@{Metadata=$metadata;KeyCounts=$keys;Candidates=$candidates.ToArray();Rows=$total;Exceptional=$exceptional}
}
function Get-Fast6d3Inventory([string]$Source,$Ledger){
    $parts=@(Get-Fast6cArchiveInventory $Source)
    foreach($part in $parts){
        if($null -eq $Ledger -or -not $Ledger.Parts.ContainsKey([IO.Path]::GetFileName($part.Path))){throw 'Fast6d3UnownedArchive'}
        [void](Get-Fast2cLocalPath $part.Path)
    }
    if($null -ne $Ledger){foreach($name in $Ledger.Bindings.Keys){[void](Get-Fast2cLocalPath (Join-Path ([IO.Path]::GetDirectoryName($Source)) $name))}}
    return $parts
}
function Resolve-Fast6d3Destination($Session,[string]$Path,[string[]]$Segments,[switch]$Create,[switch]$AttachExisting){
    Assert-Fast6d3Session $Session
    $exists=Test-Path -LiteralPath $Path
    if($exists){[void](Get-Fast2cLocalPath $Path)}
    $dest=Get-Fast6d3Store $Session.Namespace $Path -AllowMissing
    $root=$null;$held=[Collections.Generic.List[object]]::new();$created=0
    try{
        if($null -eq $dest){
            if(-not $Create -and (-not $AttachExisting -or -not $exists)){throw 'Fast6d3DestinationNotAttached'}
            # Caller has already recorded ownership of this exact archive name.
            $Session.Namespace.AddStoreEx($Path,2)
            $dest=Get-Fast6d3Store $Session.Namespace $Path
        }
        [void](Get-Fast2cLocalPath $Path)
        $sid=[string]$dest.StoreID
        if($sid -ieq $Session.Context.Store){throw 'Fast6d3SameStore'}
        $root=$dest.GetRootFolder();$current=$root
        if([string]$root.StoreID -ine $sid){throw 'Fast6d3DestinationRoot'}
        foreach($segment in $Segments){
            if(-not $segment){throw 'Fast6d3EmptySegment'}
            $children=$current.Folders;$held.Add($children)
            $next=$null;$count=0
            for($i=1;$i -le $children.Count;$i++){
                $child=$children.Item($i)
                if([string]$child.Name -ieq $segment){$held.Add($child);$next=$child;$count++}else{Release-Fast6c1Com $child}
            }
            if($count -gt 1){throw 'Fast6d3FolderAmbiguous'}
            if($count -eq 0){
                if(-not $Create){throw 'Fast6d3FolderMissing'}
                $added=$children.Add($segment,6);$held.Add($added);$addedId=[string]$added.EntryID
                # Reopen once; never retry an ambiguous create.
                for($i=1;$i -le $children.Count;$i++){
                    $child=$children.Item($i)
                    if([string]$child.Name -ieq $segment){$held.Add($child);$next=$child;$count++}else{Release-Fast6c1Com $child}
                }
                if($count -ne 1 -or [string]$next.EntryID -ine $addedId){throw 'Fast6d3CreateUnconfirmed'}
                $created++
            }
            if([string]$next.StoreID -ine $sid -or -not [string]$next.EntryID -or [int]$next.DefaultItemType -ne 0){throw 'Fast6d3FolderIdentity'}
            $parent=$next.Parent
            if([string]$parent.EntryID -ine [string]$current.EntryID -or [string]$parent.StoreID -ine $sid){throw 'Fast6d3FolderParent'}
            $current=$next
        }
        [pscustomobject]@{State='FolderBound';StoreId=$sid;RootId=[string]$root.EntryID;FolderId=[string]$current.EntryID;CreatedFolders=$created;WriterPermit=$false}
    }finally{
        # Outlook returns shared RCWs for parent/child; never final-release.
        for($i=$held.Count-1;$i -ge 0;$i--){Release-Fast6c1Com $held[$i]}
        Release-Fast6c1Com $root;Release-Fast6c1Com $dest
    }
}
function New-Fast6d3Context($Session,$Folder,$Binding){
    Assert-Fast6d3Session $Session
    $c=$Session.Context
    if([string]$Folder.Folder.EntryID -ine $Folder.Id -or [string]$Folder.Folder.StoreID -ine $c.Store -or [string]$Folder.Folder.FolderPath -cne $Folder.Path){throw 'Fast6d3SourceFolderChanged'}
    $ctx=[pscustomobject]@{Pid=$c.Pid;Start=$c.Start;Store=$c.Store;Root=$c.Root;ProfileHex=$c.ProfileHex;SourceFolder=$Folder.Id;DestinationStore=$Binding.StoreId;DestinationRoot=$Binding.RootId;DestinationFolder=$Binding.FolderId}
    Assert-Fast3aContext $ctx
    return $ctx
}
function Read-Fast6d3Observation($Claim,$Context,[string]$Observer,[int]$TimeoutSeconds){
    $r=Convert-Fast6d3ClaimRequest $Claim $Context
    $native=Invoke-Fast5bNative $Observer '--observe' $r.Request $TimeoutSeconds
    if($native.ExitCode -ne 0){throw 'Fast6d3ObservationBlocked'}
    $body=ConvertFrom-Fast5bLifecycle $native.Output
    $obs=ConvertFrom-Fast5Observation $body.Output $Claim.Nonce @($Claim.Items)
    Assert-Fast3aObservation $obs @($Claim.Items)
    return $obs
}
function Confirm-Fast6d3Group($Session,$Folder,$Claim,$Paths,$Return,[string]$ArchivePath,[string]$Observer,[int]$TimeoutSeconds,[hashtable]$PriorArchiveIds){
    $guard=Open-Fast6d3RecoveryGuard $Paths.Guard
    try{
        $binding=Resolve-Fast6d3Destination $Session $ArchivePath @($Claim.Record.TargetSegments) -AttachExisting
        $ctx=New-Fast6d3Context $Session $Folder $binding
        Assert-Fast3aContextEqual $Claim.Record.Context $ctx -AllowNewProcess
        $expected=@(Get-Fast6cRouteSegments $Folder ([datetime]::FromFileTimeUtc([long]$Claim.Record.Items[0].DateFileTime).ToLocalTime()))
        if(($expected -join [char]0) -cne (@($Claim.Record.TargetSegments) -join [char]0) -or $(if($Folder.Sent){'S'}else{'R'}) -cne $Claim.Record.DateMode){throw 'Fast6d3RecoveryRouteChanged'}
        $obs=Read-Fast6d3Observation $Claim.Record $ctx $Observer $TimeoutSeconds
        Assert-Fast6d3Session $Session
        if($obs.Unknown -gt 0){return [pscustomobject]@{Settled=$false;Observation=$obs;Receipt=$null}}
        foreach($row in $obs.Rows){if($row.Disposition -ceq 'MovedObserved' -and $PriorArchiveIds.ContainsKey($ctx.DestinationStore+'|'+$row.ArchiveEntryId)){throw 'Fast6d3DuplicateArchiveIdentity'}}
        $receipt=Write-Fast6d3Receipt $Paths $Claim $Return $obs
        [pscustomobject]@{Settled=$true;Observation=$obs;Receipt=$receipt}
    }finally{$guard.Dispose()}
}
