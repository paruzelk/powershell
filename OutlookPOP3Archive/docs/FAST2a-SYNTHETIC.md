# FAST2a — synthetic grouped move and journal

FAST2a — 10.12.2026, parent 1aeb3ddf24462b401a8c6a2f7a9839f10f04a62d. Prior FAST1g accepted real recorded-proof replay 54/54, 23781 verified receipts, 47563 events, 443 retry IDs all indexed; original CI 48551897516 PASS 131/arch. All top-level entry roles classified from operator names/source. New Fast2aSynthetic.ps1 and Test-OPAFast2aSynthetic.ps1: synthetic-only grouped planning by exact source store/folder and destination store/folder, strict cutoff, exclusions, global chronological batch 500 default, max group 100 default (configurable to 500, provisional for test). No destination allocator, fake SIM-* identities only, no MAPI writer or callable live adapter. Minimal journal on unique temp fixture: sealed plan, per-group create-new SHA256 envelope Intent flushed and read back before simulated operation, create-new correlated Outcome with per-item observations, readback/recovery state. Missing outcome, both present, neither present, incomplete read, wrong route/correlation, ambiguous destination => unknown, never auto-repeat; HRESULT diagnostic; determinate partial success allows next group. Journal has no automated repair, unknown outcome blocks next groups pending review, no persistent recovery executor yet. Simulated correlation tokens do not prove real provider identity; native read-only helper unchanged. Shared lease fixture covers supervisor/worker/ARCH4 in order; no persistent legacy fence or real lock acquisition. Auto classification of ARCH7d-run directories, supervisor lease and Held recheck files by exact type/pattern, no nested content validation. CI retains 131 FAST1 checks plus separate FAST2a synthetic suite (actual count to be read from CI logs), x86/x64; OPA_FAST_BUILD=FAST2a, workflow name updated. No changes to Safe/RDS/GPO/PST. After green CI local optional standalone ` .\Test-OPAFast2aSynthetic.ps1 | Format-List ` from extracted artifact; no original history or Outlook needed. Next FAST2b: native read-only preflight for source/destination and real provider correlation feasibility, explicit isolated disposable backup scope, durable claim boundary, and administrative exclusion of legacy Safe after crash before any live CopyMessages(MESSAGE_MOVE). Full original proof already accepted; no repeat unless regression.

## Run

Windows PowerShell 5.1, from extracted artifact:

~~~powershell
.\Test-OPAFast2aSynthetic.ps1 | Format-List
~~~

No arguments, no Outlook, no PST. The test creates and removes only its uniquely named temporary synthetic directory. The native helper remains read-only. Journal helper functions are fixture internals, not a production interface.

## Acceptance boundary

Real group transport is not implemented. No live claim, no proof of source/destination correlation across provider Move, no persistent legacy writer fence. Synthetic observed dispositions are not Safe Verified. For live FAST2, operator must explicitly accept reduced verification, keep recoverable backup and isolate test scope from old Safe across process failure; actual provider readback and durable owner state must be designed/tested. Never treat a success HRESULT alone as proof.


## FAST2a1 — CI fix

FAST2a1 — targeted fix for FAST2a CI failure (10.12.2026). Parent 3b1cb9dd0224bfd962ae7cc1efab95dc58718458, CI [48562771437](https://github.com/paruzelk/powershell/actions/runs/48562771437) failed on both architectures after 131/131 FAST1 regression checks and first 17 FAST2a checks. Actual error PropertyNotFoundStrict, ArchiveEntryId, during partial outcome observation. Source explains failure: PowerShell's case-insensitive local $matches collides with automatic $Matches, overwritten by successful -cmatch validation before reading ArchiveEntryId. Renamed local collection to $destinationMatches; added direct regression assertion on archive identity preservation. No change to disposition rules, lease, durable journal or frozen Safe/native helper. Original failed artifacts not published. New OPA_FAST_BUILD=FAST2a1, CI pending; expected 131 prior checks plus FAST2a suite and one new regression. After green CI optional .\Test-OPAFast2aSynthetic.ps1 | Format-List; no live Outlook/PST. FAST2b remains next only after acceptance. WriterPermit=False; no live Move.
