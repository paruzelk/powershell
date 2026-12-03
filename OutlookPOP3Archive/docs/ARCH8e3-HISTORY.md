# ARCH8e3 — completed history memo and index preparation

## Measured baseline
Local ARCH8e2 CI 47086685743 passed 5030/168. Operator ZIP (5) reopened: twenty worker performance records. E2 mean worker 131.309 s per 500; source verification 0.412 s versus e1 56.052 s; cumulative 4984 verified. Source Table used for all 40 folders, 0 fallback; stable-state dual scan not yet done. E2 batch growth (seconds):

| Batch | DeferredHistory | IndexPreparation | Total workers |
|---|---:|---:|---:|
| 6 | 5.739 | 2.895 | 126.180 |
| 7 | 7.320 | 4.000 | 124.452 |
| 8 | 9.122 | 5.153 | 131.037 |
| 9 | 10.682 | 6.357 | 129.034 |
| 10 | 12.658 | 8.246 | 145.843 |

These are cumulative tests on different messages, not strict A/B. Target lower growth, no guaranteed fixed rate. RDS 60GB reported slow; no server test or changes.

## Implementation
- Original Get-OPAARCH6DeferredIds replays checkpoint, step and operation journals for every completed deferred/held ledger on every new batch. In explicit long fresh Archive with no pending under existing exclusive ARCH4.lease, memoize successful original validation. Read current ledger and validate schema/name/source/store/profile before considering memo. Memo is only an 84-byte-ish string of validation domain and SHA256 fingerprint, no message data. Hash the complete original checkpoint, steps, operations and disposition ledger, optional Held ledger including absence marker for Deferred, plus exact source, store, profile, directory, transaction and proof kind. Missing required evidence (including missing operations for legitimate zero-Move), unreadable file, reparse, wrong scope, cache mismatch: original proof replay, not silently ignored. On full validation success rehash and store only if identical. Cross-transaction duplicate/terminal and retry time decisions recomputed every time; historical Threat untouched. Held overlap with earlier retry reloads checkpoint time. Cache writes optional; temp + replace or move in same directory, interrupted/malformed/unwritable cache only costs full replay. Keep originals. Do not use cache for pending recovery, legacy path, or missing-index proof. Bump proof domain if validators change. Local trusted storage model; a writer able to forge journals and memo can fabricate a memo; no keyed authentication. Original raw files are hashed every batch so O(total evidence bytes) remains, but JSON deserialization, object allocation and proof replay avoided on hits. No promise of constant I/O. Cache files may be removed when archive stopped, with no loss of authority. Do not delete journal files.
- In fresh long Archive existing archive parts share one imported index. Iterate Entries once, memoize normalized source path matches and use case-insensitive HashSet for unique IDs. Preserve original source scope and exclude policy; unchanged legacy Resume branch. Full Import-OPADuplicateIndex still happens; no persistent index cache, no write changes. Keep e2 full readback. Further import, journal and checkpoint optimizations e4.
- Keep metric prefix/schema; new DeferredProofCacheHits/Misses/Writes, DeferredProofFingerprintMs, IndexImportMs, IndexSourceFilterMs. Fingerprint time includes lookup and rehash, subset of DeferredHistory. Import/filter subset IndexPreparation. Do not sum inclusive phases. First e3 batch cold, subsequent unchanged proofs warm. Existing proof remains valid even across worker process restart; changes invalidate by bytes, not just mtime. Simultaneous external manual edits during archival are unsupported (existing lease guards tool writers).
- Eight focused synthetic tests: warm real completed deferred fixture, changed steps, missing ops, changed ledger, damaged memo rebuild, Held memo (no Verified/retry), store/profile mismatch, index source filtering. Expected 5038/168, 159 focused. Actual CI and local Outlook results not yet known.

## Acceptance
Cumulative local 500 x 5 or more, preserve previous data, no RDS changes. Compare per-batch history and index slope as well as total and verified count. First batch cold replay expected; subsequent hits expected for unchanged completed evidence, new transaction miss. On memo failures original proof gates stay active. Test removal/corruption of disposable memo only on stopped local test or synthetic fixtures; no experiments on real user PST. Original source table parity still pending. No new automatic retry policy, no reduction of journal flushes, no deletion/compaction of source evidence, no GPO changes.
