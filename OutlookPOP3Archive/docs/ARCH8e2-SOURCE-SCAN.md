# ARCH8e2 — source scan and index readback optimization

## Confirmed baseline (local ARCH8e1, 03.12.2026)

Operator log ZIP OutlookPOP3Archive-Transactions(4).zip, read directly; do not publish raw logs. 5 completed checkpoints, 2500 planned, 2495 executed and verified, 5 skipped, 10 aggregate performance records. Source scan 127825 elements total. Worker elapsed excludes startup/supervisor overhead and overlapping phases must not be summed twice.

| Metric | Mean per batch |
|---|---:|
| Archive worker | 83.259 s |
| Resume worker | 96.534 s |
| Source verification | 56.052 s |
| Semantic witness | 28.610 s |
| Intent write incl. checkpoint | 21.720 s |
| Commit | 19.340 s |
| Archive verification | 18.735 s |
| Destination resolve | 9.084 s |
| Actual successful Move | 5.255 s |
| Candidate selection | 2.578 s |
| Deferred history | 1.703 s |
| Index preparation | 0.939 s |

Commit grew 13.139 -> 26.153 s, index grew 500 -> 2495. This is observed correlation, not proof of the contribution of each operation. Worker time average 179.793 s, about 9992 verified/hour excluding supervisor overhead. RDS 60 GB reported much slower; no comparable measurements and no server changes.

## Implemented

- Only explicit long DEV uses the new source Table path. Microsoft Outlook OOM: https://learn.microsoft.com/en-us/office/vba/api/outlook.folder.gettable and https://learn.microsoft.com/en-us/office/vba/api/outlook.table.getarray . Table unfiltered visible user items, only EntryID column, array blocks <=512, count before/after against Items and Table, unique valid nonempty string IDs and complete coverage. Track all IDs in one folder transiently for uniqueness, retain only expected matches across folders. A Table attempt rejected for unsupported/malformed/changed data is discarded, original Items scan from a fresh collection executes. Original source absence/route/semantic checks are unchanged; no negative GetItemFromID shortcut. Count agreement and unique rows are not proof of an atomic snapshot; simultaneous user mutation can race both algorithms. Table parity with actual Outlook 2016/2019 not certified by CI.
- Complete-OPAARCH4VerifiedBatch reads the full DuplicateIndex from disk as before, then builds a transient case-insensitive first-match dictionary and looks up the required readback rows in it. Original import last-wins, conflict checks, reconciliation/append, force flush and on-disk readback unchanged. No persistent cache, deletion, format change or altered receipt proof. Other repeated reads still exist.
- New counters SourceTableFolders, SourceTableFallbackFolders, SourceTableBlocks, SourceTableRowsVisited, SourceLegacyItemsVisited; SourceItemsVisited remains logical successful-path count, failed partial Table work not counted. CommitIndexReadbackMs and CommitIndexLookupMs separate full import and dictionary+validation. Existing ARCH8e1 PERFORMANCE prefix/schema retained for consumers; added fields. No separate new file.
- 8 tests in existing ARCH4Batch container: blocks, empty, mismatch, duplicate/blank, malformed, legacy fallback still finds source ID, cross-folder presence, index lookup. CI expected 5030/168, 151 focused. No local real Outlook execution by developer agent. ProductionReady=False.

## Local acceptance

Use same designated local test PST as e1, accumulated archives/index/history, no reset. Repeat 500 x 5 or needed, same date/group parameters. Check actual counters and time per 1000 source rows, verify no lost index/receipt evidence, no pending, consistent counts. If no Table use, inspect fallback reason/COM shape; don't assume optimization worked. Do read-only dual traversal comparison on stable local folder before promoting to RDS; active changes are not atomic. Keep old full source traversal as fallback. No change in attachment validation or journal durability. Further cache, checkpoint, journal/ledger history work remains in roadmap; no universal acceleration guarantee.
