#requires -Version 5.1
[CmdletBinding()]param([Parameter(Mandatory=$true)][string]$PilotHelper)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../Fast2cCommon.ps1')
$passed=0
function Check([bool]$ok,[string]$name){if(-not $ok){throw "FAIL $name"};Write-Host "PASS $name";$script:passed++}
function Reject([scriptblock]$Action,[string]$Name){$failed=$false;try{[void](& $Action)}catch{$failed=$true};Check $failed $Name}
$root=Join-Path $env:TEMP ('OPA-Fast2c-Test-'+[guid]::NewGuid().ToString('N'));[void][IO.Directory]::CreateDirectory($root)
try{
    foreach($name in @('Fast2cCommon.ps1','Prepare-OPAFast2cPilot.ps1','Invoke-OPAFast2cPilot.ps1','Tests/Test-Fast2c.ps1')){
        $path=Join-Path (Split-Path $PSScriptRoot -Parent) $name;$b=[IO.File]::ReadAllBytes($path);$tok=$null;$err=$null
        [void][Management.Automation.Language.Parser]::ParseFile($path,[ref]$tok,[ref]$err)
        Check ($b.Length -ge 3 -and $b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191) ('BOM '+$name)
        Check (@($err).Count -eq 0) ('AST '+$name)
    }
    $native=Invoke-Fast2cNative $PilotHelper '--selftest' '' 15
    Check ($native.ExitCode -eq 0 -and $native.Output.Trim() -ceq 'OPA-FAST2C/1 SelfTest 6') 'native pilot selection and observation fixture'
    $nonce='a'*32;$profile=[BitConverter]::ToString([Text.Encoding]::Unicode.GetBytes('OPA-FAST2C')).Replace('-','')
    $request=(@('OPA-FAST2C/1',$nonce,'123','456','01','02',$profile,'03','04','05','06','100','200','10') -join [string][char]10)+[char]10
    $r=Invoke-Fast2cNative $PilotHelper '--validate-plan' $request 15
    Check ($r.ExitCode -eq 0 -and $r.Output.Trim() -ceq "OPA-FAST2C/1 $nonce Valid 0") 'native pilot plan framing'
    $planned=$request+(@('2','AA','11','110','BB','22','120') -join [string][char]10)+[char]10
    $r=Invoke-Fast2cNative $PilotHelper '--validate-move' $planned 15
    Check ($r.ExitCode -eq 0 -and $r.Output.Trim() -ceq "OPA-FAST2C/1 $nonce Valid 2") 'native pilot exact plan framing'
    $r=Invoke-Fast2cNative $PilotHelper '--validate-move' ($planned -replace '22','11') 15
    Check ($r.ExitCode -ne 0) 'duplicate planned search key rejected'
    $r=Invoke-Fast2cNative $PilotHelper '--validate-plan' ($request.Replace($profile,'4100')) 15
    Check ($r.ExitCode -ne 0) 'non-pilot profile rejected before logon'
    $text=(@("OPA-FAST2C/1 $nonce Plan 2",'AA 11 110','BB 22 120') -join [string][char]10)
    $items=@(ConvertFrom-Fast2cPlan $text $nonce 10 100 200)
    Check ($items.Count -eq 2 -and $items[1].SearchKey -ceq '22') 'plan parser exact identities'
    Reject {ConvertFrom-Fast2cPlan ($text -replace 'BB 22','BB 11') $nonce 10 100 200} 'plan parser duplicate key'
    Reject {ConvertFrom-Fast2cPlan $text $nonce 10 115 200} 'plan parser cutoff'
    $observed=(@("OPA-FAST2C/1 $nonce Observed 1 1 0 1 1",'M CC','N') -join [string][char]10)
    $r=ConvertFrom-Fast2cObservation $observed $nonce $items
    Check ($r.MovedObserved -eq 1 -and $r.NotMovedObserved -eq 1 -and $r.Rows[0].ArchiveEntryId -ceq 'CC') 'independent observation parser'
    Reject {ConvertFrom-Fast2cObservation ($observed -replace '1 1 0 1 1','2 0 0 1 1') $nonce $items} 'impossible count rejected'
    Assert-Fast2cFresh $root
    $p=Join-Path $root 'Fast2c.owner.json';Write-Fast2cEvidence $p ([ordered]@{Fixture=$true})
    Check ([IO.File]::Exists($p)) 'durable owner write readback'
    Reject {Write-Fast2cEvidence $p @{Fixture=$false}} 'owner cannot overwrite'
    Reject {Assert-Fast2cFresh $root} 'persistent pilot owner blocks second run'
    Write-Host "FAST2c PASS: $passed synthetic checks; no live Outlook/MAPI logon or Move"
}finally{Remove-Item -LiteralPath $root -Recurse -Force}
