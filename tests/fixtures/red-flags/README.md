# Red-flag diffs

Unified diffs that both red-flag scanners read (2026-10-03, mining round 2 unit A3):
`core.diffRedFlags` (`cc-core.lua`, the merge checker) and its bash port `cc_diff_red_flags`
(`cc-lib.sh`, the Stop hook's fake-completion check, `stopGuards.fakeDone`).
`tests/stop-guards.test.sh` runs both over every `*.diff` here, and over a CRLF copy of each, and
needs the same flags from both: every kind but the checker's own conflict markers and changed tests.
So the two rule sets can't drift. `loosened.diff` and `snapshots.diff` (2026-12-07, mining round 5)
carry the kinds that catch a loosened test; `tests/fixtures/red-flag-lines.tsv` holds both scanners
to the same answer line by line.

Hand-written, not cut from real repos. Keep them LF (the suite makes the CRLF copies itself).
`torn.diff` ends mid-line on purpose: the hook cuts the diff at a fixed size.
