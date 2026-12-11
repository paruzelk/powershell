#requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Fast6d3Journal.ps1')
$passed=0
function Check([bool]$Ok,[string]$Name){if(-not $Ok){throw "FAIL $Name"};Write-Host "PASS $Name";$script:passed++}
function Reject([scriptblock]$Action,[string]$Name){$bad=$false;try{[void](& $Action)}catch{$bad=$true};Check $bad $Name}
foreach($name in @('Fast6d3Journal.ps1','Fast6d3Live.ps1','Invoke-OPAFast6d3Pilot.ps1','Prepare-OPAFast6d3Pilot.ps1','Test-OPAFast6d3Synthetic.ps1')){
    $path=Join-Path $PSScriptRoot $name;$b=[IO.File]::ReadAllBytes($path);$tok=$null;$err=$null
    [void][Management.Automation.Language.Parser]::ParseFile($path,[ref]$tok,[ref]$err)
    Check ($b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191) ('BOM '+$name)
    Check (@($err).Count -eq 0) ('AST '+$name)
}
$dir=Join-Path ([IO.Path]::GetTempPath()) ('OPA-FAST6D3-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($dir)
$guard=$null
try{
    $profile=[BitConverter]::ToString([Text.Encoding]::Unicode.GetBytes('OPA-FAST2C')).Replace('-','')
    $ctx=[pscustomobject]@{Pid=123;Start=[long]123456;Store='0101';Root='0102';ProfileHex=$profile;SourceFolder='0103';DestinationStore='0201';DestinationRoot='0202';DestinationFolder='0203'}
    $binding=[pscustomobject]@{State='FolderBound';StoreId='0201';RootId='0202';FolderId='0203';WriterPermit=$false}
    $owner=Write-Fast5Record (Join-Path $dir 'owner.json') ([ordered]@{Schema='OPA.Fast6d3.Owner.1';Store=$ctx.Store;Root=$ctx.Root;ProfileHex=$ctx.ProfileHex})
    $p=Write-Fast5Record (Join-Path $dir 'P-2026-0001.json') ([ordered]@{Schema='OPA.Fast6d3.Part.1';OwnerHash=$owner.Hash;Year=2026;Part=1;ArchiveName='Fast2c-source.Archive-2026.pst'})
    $s=Read-Fast6d3Ledger $dir $owner
    Check ($s.Sequence -eq 0 -and $s.Parts.Count -eq 1 -and $null -eq $s.Pending) 'fresh ledger and owned part'
    $date=[datetime]'2026-05-01';$cutoff=[datetime]'2026-10-01'
    $items=@(for($i=1;$i -le 3;$i++){[pscustomobject]@{EntryID=('AA{0:X2}' -f $i);SearchKey=('BB{0:X2}' -f $i);DateFileTime=$date.ToFileTimeUtc();ArchiveDate=$date;FolderId='0103';DateMode='R'}})
    $g=[pscustomobject]@{Year=2026;Quarter='Q2';Part=1;SourceFolderId='0103';TargetSegments=@('2026','Q2','Inbox');Items=$items}
    Register-Fast6d3PartBinding $dir $owner $s $g $binding
    $s=Read-Fast6d3Ledger $dir $owner
    Check ($s.Bindings.Count -eq 1 -and $s.Bindings['Fast2c-source.Archive-2026.pst'].Record.StoreId -ceq '0201') 'durable part binding'
    Register-Fast6d3PartBinding $dir $owner $s $g $binding
    Check ($s.Bindings.Count -eq 1) 'reuse exact part binding'
    $binding.RootId='0204'
    Reject {Register-Fast6d3PartBinding $dir $owner $s $g $binding} 'changed archive root rejected'
    $binding.RootId='0202'
    $record=New-Fast6d3Claim $g $ctx $binding $cutoff $owner.Hash $s.PreviousHash 1
    $paths=Get-Fast6d3GroupPaths $dir 1
    $claim=Write-Fast5Record $paths.Intent $record
    $s=Read-Fast6d3Ledger $dir $owner
    Check ($s.Sequence -eq 1 -and $s.Pending.Claim.Hash -ceq $claim.Hash -and $s.Ids.Count -eq 3) 'pending exact claim replay'
    $request=Convert-Fast6d3ClaimRequest $claim.Record $ctx
    Check ($request.RequestSha256 -ceq $claim.Record.RequestSha256) 'durable request reconstructed'
    $guard=Open-Fast6d3RecoveryGuard $paths.Guard
    Reject {Open-Fast6d3RecoveryGuard $paths.Guard} 'active recovery guard exclusive'
    $guard.Dispose();$guard=$null
    Check ([IO.File]::Exists($paths.Guard)) 'recovery fences delayed writer'
    $obs=[pscustomobject]@{MovedObserved=2;NotMovedObserved=1;Unknown=0;SourceRowsAfter=1;DestinationRowsAfter=2;Rows=@(
        [pscustomobject]@{EntryId='AA01';SearchKey='BB01';Disposition='MovedObserved';ArchiveEntryId='CC01'},
        [pscustomobject]@{EntryId='AA02';SearchKey='BB02';Disposition='MovedObserved';ArchiveEntryId='CC02'},
        [pscustomobject]@{EntryId='AA03';SearchKey='BB03';Disposition='NotMovedObserved';ArchiveEntryId=''}
    )}
    $obs.Unknown=1;$obs.NotMovedObserved=0;$obs.Rows[2].Disposition='Unknown'
    Reject {Write-Fast6d3Receipt $paths $claim $null $obs} 'unknown remains pending'
    $obs.Unknown=0;$obs.NotMovedObserved=1;$obs.Rows[2].Disposition='NotMovedObserved'
    $receipt=Write-Fast6d3Receipt $paths $claim $null $obs
    $s=Read-Fast6d3Ledger $dir $owner
    Check ($null -eq $s.Pending -and $s.Moved -eq 2 -and $s.NotMoved -eq 1 -and $s.PreviousHash -ceq $receipt.Hash) 'independent recovery settlement'
    Reject {Write-Fast6d3Receipt $paths $claim $null $obs} 'receipt immutable'
    $g.Items=@($items[0])
    $r=New-Fast6d3Claim $g $ctx $binding $cutoff $owner.Hash $s.PreviousHash 2
    $p2=Get-Fast6d3GroupPaths $dir 2
    $null=Write-Fast5Record $p2.Intent $r
    Reject {Read-Fast6d3Ledger $dir $owner} 'duplicate claim rejected after settlement'
    Check ((Get-Fast6d3PartName 2026 2) -ceq 'Fast2c-source.Archive-2026-02.pst') 'part naming'
    Reject {Get-Fast6d3PartName 2026 0} 'invalid part denied'
}finally{if($null -ne $guard){$guard.Dispose()};Remove-Item -LiteralPath $dir -Recurse -Force}
Write-Host "FAST6d3 PASS: $passed synthetic checks; no live Outlook/MAPI logon or Move"
