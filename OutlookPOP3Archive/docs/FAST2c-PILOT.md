# FAST2c — isolated first group move (DEV)

This build adds a separate native OPAFast2cPilot.exe. The accepted OPAFast1Probe remains read-only. CI runs parser/metadata/state fixtures only; no live Move in CI. One-shot experiment, not Auto/Archive/Resume, no Safe index import/append, no production permission.

## Operator steps after successful CI

1. Close Outlook normally, stop Safe tasks for the test environment. In Windows PowerShell 5.1 from extracted x64 build, prepare a separate copy and backup. The script requires an existing local parent directory with free space for two full PST copies plus the destination. It opens the original exclusively read-only, copies and hashes both copies, creates a unique OPA-FAST2C-<guid> directory. No original modifications; a failed preparation leaves its files for inspection.

~~~powershell
$prepared = .\Prepare-OPAFast2cPilot.ps1 -OriginalSourcePst $source -PilotParent 'D:\OPA-Test'
$prepared | Format-List
~~~

2. Create a separate classic Outlook profile named exactly OPA-FAST2C, with no POP3 delivery account using either pilot PST. Open that profile. Attach Fast2c-source.pst as a standalone data file (not a delivery store). Do NOT attach Fast2c-source.backup.pst. Create a new empty Fast2c-destination.pst in the same unique pilot root. Do not use the original source or existing archives.
3. In the destination, create the exact nested mail folder for the chosen year/quarter, e.g. 2026 / Q1 / Входящие. Source must be a direct root child Inbox or Входящие, ordinary IPM.Note only. Select an age cutoff that includes that quarter (e.g. 3 months for 2026 Q1 in December 2026). Use the actual source folder name. No automatic creation or route allocator in this one-shot experiment.
4. Read-only plan first:

~~~powershell
$opts = @{
    PilotRoot = $prepared.PilotRoot
    Year = 2026
    Quarter = 1
    SourceFolderName = 'Входящие'
    OlderThanMonths = 3
    Limit = 10
}
.\Invoke-OPAFast2cPilot.ps1 @opts | Format-List
~~~

5. Only after reviewing PilotPlanReady, with the disposable copy and backup, no concurrent actions in either PST, and accepting the reduced evidence (not full Safe semantic verification), explicitly execute:

~~~powershell
.\Invoke-OPAFast2cPilot.ps1 @opts -Execute -ConfirmIsolatedProfile -AcceptReducedVerification | Format-List
~~~

The execute run reselects a fresh group, verifies backup and helper hashes, profile/store/path identities, exact folder route and current native keys, creates durable owner and exact Intent with Flush(true)/readback before starting the separate native helper. Native rechecks the exact identities/date, unique SearchKey, empty destination; one CopyMessages(MESSAGE_MOVE) call, no UI, then separate native process/session observes source and destination tables. Source absence by EntryID and SearchKey in that folder, exactly one matching destination key with same date/class; no full mail/attachment hash. HRESULT alone never proves success. If helper fails/times out after claim, preserve owner and intent, no repeat, no blind fallback. MoveInvocations=null means invocation count unknown. On any owner/intent/return/outcome present, the same root cannot be used for another run even if complete; no automatic recovery or reset implemented. Keep the backup, files and all records. Do not delete records to bypass the fence.

## Limits

Pilot only, standalone PST copy not active POP3 store, one folder pair, up to 10 ordinary messages, empty destination. Native preflight rejects missing search keys in either folder, skips source duplicate keys during selection; fresh read requires stable counts, not an atomic snapshot. Correlation only in exact two folders, not all store folders. Date is strict native received time; controller uses local year/quarter boundaries and cutoff converted to UTC; no native verification of literal folder names apart from controller's exact identities. No whole-content witness or provider guarantee of SearchKey preservation. User confirmation and separate profile/non-delivery stores are administrative isolation, not a proven persistent interlock understood by legacy Safe. The native executable's protocol is a private controller interface: do not call it directly. The controller's owner/intent fence is not a cryptographically authenticated native authorization and is not a security boundary against a user manually calling the helper. ProductionReady=False. No RDS changes. FAST3 must implement recovery and integration fence.


## Real acceptance — 10.12.2026

FAST2c real isolated move acceptance, 10.12.2026. Tested runtime 865293775fb5c887951ce35e3266a73feb86cd75; [CI 48567103446](https://github.com/paruzelk/powershell/actions/runs/48567103446) completed/success, actual 139 FAST1/FAST2b + 38 FAST2a + 21 FAST2c =198 counted synthetic checks per architecture. x64 artifact 16416605408, x86 16414863367. Operator reported PilotCopyPrepared, BackupVerified=True, MoveInvocations=0; separate OPA-FAST2C profile and standalone source copy, fresh destination. Q1 2026 read-only plan empty; Q3 2026 with 3-month cutoff yielded PilotPlanReady, Planned=10, no intent or move. Explicit Execute/ConfirmIsolatedProfile/AcceptReducedVerification run: PilotMoveObserved, IndependentNativeReadback, Planned=10, IntentWritten=True, MoveAttempted=True, MoveInvocations=1, ProviderHResult=0x00000000, MovedObserved=10, NotMovedObserved=0, Unknown=0, AutomaticRetryAllowed=False, SafeVerified=False, PersistentLegacyWriterFenceProven=False, ProductionReady=False. Accept real one-group cross-store SearchKey correlation for these ten ordinary messages: source folder absence by EntryID and SearchKey, one matching destination key with exact received time/class, separate fresh session. No universal provider guarantee, no full semantic proof, no real recovery test yet. Operator directory listing: backup 246 bytes, owner 1675, intent 3009, return 153, outcome 2340; total 7423 bytes, per-group intent/return/outcome 5502 bytes. Coarse filesystem last-write timestamps Intent/Owner 17:32:17, Return 17:32:18, Outcome 17:32:20 local operator clock; about 3 seconds from Intent to Outcome, not end-to-end or precise throughput; no speedup claim. No private paths or live IDs persisted in docs. Preserve current pilot root, source/destination/backup and all evidence; no reset, deletion or repeat Execute. Next proposed FAST3a: read-only replay of existing owner/intent/return/outcome with exact scope and durable request correlation, attach-only recovery observation of original claimed IDs (no Move retry), handle completed, missing return, missing outcome, partial/ambiguous and torn evidence with synthetic fixtures, then use existing completed pilot for real read-only recovery acceptance. Design append-only recovery receipt and new-group authorization separately; no new real Move until owner/intent recovery semantics are proven. Avoid rehashing entire backup on every future group, repeated full history replay, and body/attachment scans; backup integrity remains prerequisite. Persistent legacy Safe exclusion and compatible Fast/Safe transition still unproven, no production/RDS/GPO change. This acceptance commit modifies documentation only; tested executable remains 86529377.
