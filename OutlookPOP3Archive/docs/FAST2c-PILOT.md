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
