# FAST1 — read-only native discovery (09.12.2026)

Development only. Parent FAST0 97aed226f74faff7cbe94493b824a4f2d22cd840. Safe baseline f2236661ac7d08698e5cefe0c15b3a7cbddeeb46, CI 48073194438 PASS 5121/168. No changes to original Safe PowerShell, tests, deployment, or publishing workflow. No FAST writer, no message bodies/attachments read, no PST or history modifications by application code; provider may perform its own internal bookkeeping. No production permit. Do not run on RDS or a production PST.

## Components

- Fast/Native/Fast1Probe.cpp: one-shot MSVC x86/x64 C++ helper, Microsoft MAPIStubLibrary pinned to 6be25b93855b947b4799b22323e8d50162d07560. Bounded ASCII stdin pipe protocol OPA-FAST1/1 (one optional leading UTF-8 BOM from Windows PowerShell, no BOM in fields), nonce and exact existing Outlook process PID + creation FILETIME, opaque StoreID and RootEntryID in hex. Native checks same nonzero session, SID, process image, architecture and creation time before MAPI, and again after hierarchy. MAPILogonEx with no credentials, UI, default-profile or NEW_SESSION request; MAPI_NO_MAIL and TIMEOUT_SHORT. No explicit shared Logoff. Reads store table PR_ENTRYID, uses CompareEntryIDs to require exactly one OOM-authorized store, opens with MDB_NO_DIALOG/MDB_NO_MAIL and no MDB_WRITE, matches PR_IPM_SUBTREE_ENTRYID against OOM root via store CompareEntryIDs, opens only matched root with no modify flag and enumerates hierarchy IDs; counts only, no names/IDs emitted. Limits 4096 stores, 100000 hierarchy rows, max 4096 bytes per request identity.
- Fast/Invoke-OPAFastDiscovery.ps1: explicit local test PST, exact classic Outlook profile and one POP3 delivery store, attach-only ROT, existing interactive STA session, before/after identity. Requires SHA256 of trusted helper binary; inherited redirected pipes without identifiers on command line. Validates nonce/version/exit code, bounded process wait; only the read-only helper may be terminated on timeout, never Outlook. No automatic fallback or retry.
- Fast/Test-OPAFastHistory.ps1: explicit offline copy of transaction directory (not original path); validates flat files and SHA256 snapshots before/after, strict UTF-8 JSONL tails, index shape and legacy enrichment, checkpoint/index count, disposition-ledger schema/source/store, pending and missing index. Counts only, no IDs exposed; excludes all Deferred including retryable at structural level. No Safe helper calls that create directories or proof memo caches.
- Fast/Tests/Test-Fast1.ps1: executable synthetic tests with private temporary fixtures, native protocol and refusal before MAPI; no real Outlook in CI. Test fixtures with dummy operation records intentionally demonstrate that shape is NOT proof.

## Limitations and gate

History status ReadOnlyCompatible is reserved for an empty known offline history with no archive parts; completed nonempty history is NeedsProofReview even if structural checks pass. Full Safe semantic/operation chain and Held/Deferred proof replay NOT implemented; no usable migration/exclusion manifest emitted; old or unknown schema/unknown Fast.pending rejected or review-required. Snapshot hashes cover flat files, not unknown subdirectories, which force review; do not copy live, locked or actively changing histories. The supplied ExistingArchiveParts is operator inventory, not discovered by this offline tool. File limit 256 MiB each; unsupported larger/legacy evidence is a blocker, not permission to skip. No active-writer certification, no mode interlock, no migration. Existing Safe ignores Fast pending; FAST2 blocked outside isolated test scope.

MAPILogonEx shared-session semantics do not certify that Outlook and native helper use the identical MAPI session or that every provider honors no-UI/no-mail behavior. Exact OOM profile/store/root observations and CompareEntryIDs are necessary but not sufficient; some PST providers may report a different IPM subtree/root or refuse CONVENIENT_DEPTH; no fallback. Native hierarchy count includes system folders and is not selection/cutoff/rank parity. No message iteration, no selected list, no delivery-date/route parity. Provider behavior and real x86/x64 Outlook compatibility remain untested; SharedSessionIdentityProven=False and SelectionParityProven=False always. No performance claims. Microsoft references: https://learn.microsoft.com/en-us/office/client-developer/outlook/mapi/mapilogonex ; https://learn.microsoft.com/en-us/office/client-developer/outlook/mapi/imapisession-openmsgstore ; https://github.com/microsoft/MAPIStubLibrary .

## Local run after actual green FAST1 CI

Use the x86 binary for 32-bit Outlook even on 64-bit Windows, x64 for 64-bit Outlook. Verify the artifact's SHA256 sidecar and source commit. Extract only to a trusted local directory. Run non-elevated Windows PowerShell 5.1 STA in the already running classic Outlook test user's session; stop if a prompt appears, do not change protection. Example (fictional paths; do not use production):

~~~powershell
.\Invoke-OPAFastDiscovery.ps1 `
    -SourcePst 'C:\Test\mail.pst' -ProfileName 'Outlook' `
    -HelperPath 'C:\Fast1\OPAFast1Probe.exe' `
    -HelperSha256 '<64 hex characters from CI sidecar>' -ConfirmTestDiscovery
~~~

Expected if provider supports these reads: MatchedStoreRoot, NativeBits, HierarchyRows, MoveInvocations=0, WriterPermit=False. Otherwise Blocked with safe reason/stage. Do not interpret Blocked as need to enable security bypass or restart Outlook.

Offline only, using copied closed history and exact original identities (do not publish identifiers or mail contents):

~~~powershell
.\Test-OPAFastHistory.ps1 `
    -HistoryDirectory 'C:\Test\HistoryCopy' `
    -OriginalSourcePst 'C:\Test\mail.pst' `
    -SourceStoreId '<exact OOM StoreID>' -ProfileName 'Outlook' `
    -ExistingArchiveParts 2 -ConfirmOfflineCopy
~~~

Expected nonempty: NeedsProofReview, SnapshotUnchanged=True, MoveInvocations=0, FullProofValidated=False, WriterPermit=False. Stop for Blocked/Inconclusive/NeedsSafeRecovery; do not edit the original. Fixture acceptance is not real proof validation.

## CI and next action

Separate .github/workflows/outlookpop3archive-fast.yml, Windows matrix Win32/x64, pin external dependency, BOM/AST, executable synthetic checks and ZIP-free artifact of helper/script/notes plus SHA256, no release and no Safe workflow changes. Actual CI pending at this checkpoint; inspect run and jobs before claiming PASS. Next: fix actual build/test failures; after green verify native discovery on designated local test PST only; compare folder identities/selection and complete read-only history proof replay before any shared-mode integration. FAST2 requires operator acceptance of Fast reduced guarantees and isolated test area with backup and no legacy Safe writer; design durable claim/recovery boundary before any real Move. No changes to RDS, GPO or working PST.


## FAST1a — native failure diagnostics (09.12.2026)

Operator's first live FAST1 b63d529 result: Status=Blocked, Reason=NativeProbeBlocked, NativeBits=0, HierarchyRows=0, MoveInvocations=0, WriterPermit=False. This establishes refusal, not the failing native stage or provider behavior. The previous controller discarded stdout on nonzero helper exit. FAST1a changes only the PowerShell diagnostic boundary, not the C++ helper, request format, identity checks, timeout, MAPI flags, or history scanner. The same local command returns NativeExitCode, NativeStage, NativeHResult (hex unsigned 32-bit), NativeResponseCorrelated. Only fixed allowlisted protocol fields are accepted, with the expected nonce for post-parse failures; '-' is valid only for known early protocol errors, or the fixed unexpected-error response. Malformed/unknown responses, wrong nonce, stderr, and oversized output are rejected without echo; no fabricated HRESULT for native crash or unexpected failure. No raw paths, IDs, nonce, stderr, or mail content in the result. An HRESULT is a code, not proof of its root cause. ExitCode 2 indicates the helper reported a failure; other exit codes without a valid protocol record can indicate a loader/crash or other process failure. NativeBits=0 on failure is not a bitness diagnosis.

11 new synthetic parser regression checks (42 per architecture expected; observed CI pending). No live MAPI retry or settings change during development. After green CI, repeat the exact same local discovery command from the tested artifact on the designated test PST and return the result fields only. Do not run FAST2 or change security/Outlook configuration to work around a Blocked result. No need to repeat Safe or modify any PST/history. 


## FAST1b — explicit existing profile (10.12.2026)

FAST1a1 51efba5159ff3bddcc649c269fab5527fcd61a9e CI 48503901665 completed/success: 45 checks per architecture and both artifacts. Operator's second local test: correlated native exit 2, SharedLogon / 0x80004005, MoveInvocations=0, WriterPermit=False. Native process identity and MAPIInitialize passed; no store table/root access in that attempt. This generic E_FAIL does not prove the root cause.

Microsoft MAPILogonEx / Logging on to MAPI documentation explains NULL profile without default/UI can fail when no shared session is available. FAST1b passes the actual already validated OOM CurrentProfileName (not caller-supplied arbitrary alternate) as Unicode via MAPI_EXTENDED | MAPI_UNICODE | MAPI_EXPLICIT_PROFILE | MAPI_NO_MAIL | MAPI_TIMEOUT_SHORT. No MAPI_NEW_SESSION, USE_DEFAULT, LOGON_UI, password, profile creation, fallback or automatic retry. MAPI may nevertheless establish a nonmessaging session for the named existing profile if there is no shared session. Named logon is not proof of the exact shared session, and MAPI providers may perform internal bookkeeping. A named logon may ignore the supplied name if an existing shared session is available, so the native helper requires a unique MAPI_SUBSYSTEM row with matching PR_DISPLAY_NAME_W from GetStatusTable(MAPI_UNICODE) after store-table identity matching, before OpenMsgStore. Status table may block during provider startup; existing parent timeout is retained; no new fallback. See https://learn.microsoft.com/en-us/office/client-developer/outlook/mapi/mapilogonex , https://learn.microsoft.com/en-us/office/client-developer/outlook/mapi/logging-on-to-mapi , https://learn.microsoft.com/en-us/office/client-developer/outlook/mapi/finding-a-profile-name , https://learn.microsoft.com/en-us/office/client-developer/outlook/mapi/imapisession-getstatustable .

Protocol OPA-FAST1/2 adds seventh line, exact profile UTF-16LE hex, 1..64 code units, no control characters or unpaired surrogates; old profile-less /1 is rejected. Profile value never emitted or placed on command line. Use matched helper/controller from same verified ZIP. NamedLogon replaces SharedLogon stage; ProfileEncoding/ProfileTable/ProfileColumns/ProfileRows/ProfileRow/ProfileMismatch distinguish refusal. NativeProfileMatched only true on complete successful correlated result with stable OOM context. Store/root/bitness/PID/SID checks, read-only hierarchy, WriterPermit=False and MoveInvocations=0 unchanged. SharedSessionIdentityProven=False, SelectionParityProven=False unchanged. 10 added synthetic checks (55 per architecture expected, actual CI pending); no provider session in CI. After green, use same local command; collect only result. No RDS/GPO/security changes; FAST2 remains blocked.


## FAST1c — independent nonmessaging MAPI session (10.12.2026)

FAST1b c9adfac31902ae86664310ce642533713b5f3751 CI 48506590851 completed/success, 55/55 checks on each architecture, both artifacts. Operator reported correlated native exit 2, NamedLogon / 0x80004005, zero Move, writer denied. Supplying the exact existing profile did not resolve logon. Root cause remains unproven. Pinned MAPIStubLibrary source also returns MAPI_E_CALL_FAILED when its target export cannot be resolved. FAST1c checks the actual stub-loaded module and exact architecture-dependent export (MAPILogonEx@20 on x86, MAPILogonEx on x64), reports LogonExport / 0x8007007F if missing. No DLL path or profile name is emitted.

Use the named-profile flags in Microsoft's MrMAPI reference implementation: MAPI_EXTENDED | MAPI_NO_MAIL | MAPI_UNICODE | MAPI_NEW_SESSION. This deliberately changes FAST1b's shared-session preference: a separate nonmessaging session of the already observed existing Outlook profile is requested, not a new profile. No default, UI, password, shared-session publication, mail download, fallback or retry. MAPI_TIMEOUT_SHORT omitted as in reference; existing parent timeout still applies. IndependentLogon replaces NamedLogon; NativeLogonMode describes configured flags even on pre-logon failure, not successful session evidence. Same private protocol /2 and explicit profile/store/root/process gates retained. The MAPI subsystem and providers may do their own internal bookkeeping; no application writer, no message moves or profile modifications. No forced Outlook restart or explicit shared logoff. No RDS or production test. SharedSessionIdentityProven remains false even on success.

References: https://github.com/microsoft/mfcmapi/blob/main/MrMapi/MrMAPI.cpp (MrMAPILogonEx), https://learn.microsoft.com/en-us/office/client-developer/outlook/mapi/mapilogonex , pinned MAPIStubLibrary library/mapiStubLibrary.cpp and library/stubutils.cpp at 6be25b93855b947b4799b22323e8d50162d07560. Three added synthetic diagnostic checks (58 per architecture expected, actual CI pending); compile-time exclusion of UI, shared-session publication, forced download and short timeout. After green, same local command and matched artifact; collect full sanitized result. If IndependentLogon still fails, compare against official MrMAPI on the same profile/bitness and inspect MAPI/provider environment rather than blindly cycle flags. FAST2 stays closed.
