# study.portfolio 0.6.0

demo-301 moves its pin from sim.data 0.4.0 to sim.data 0.5.0, a released tag. Every table it
makes is byte for byte the same.

## What it adds

- The pin moves from sim.data 0.4.0 (tag v0.4.0, commit
  2f4a7f2ce326e6ae6a08a362f43f925c0617b29f, `inst/workflows` tree
  6196146664b9961acfb2a0f55992229d66666c96) to sim.data 0.5.0 (tag v0.5.0, commit
  0dd5773f63411af83c1f7435bdfa8b41d8f64521, `inst/workflows` tree
  a9086e6a4a4d11186d0334495ae8b6620cc9f447). demo-301's study.yaml, the tiny-1 test study,
  `lock.json` and `manifest.csv` name the new commit.
- `studies/demo-301/workflows/1_raw/` is remade with `make_raw_copy()` from v0.5.0: 69 files.
  Against 0.4.0, 25 files change and three are new: `reference/arms.yaml`,
  `reference/lab_catalog.yaml` and `reference/visit_labs.yaml`. NOTICE and SOURCE.json name the
  new commit.
- SOURCE.json and `lock.json` also name the release tag, `v0.5.0`, beside the commit. It is for
  the record only: a tag is a name that can move, so the copy check and the lock comparison still
  rest on the commit, the tree and the file hashes. `make_raw_copy()` takes the tag as an
  optional argument and stops when the tag does not name the clone's commit.
- All 74 tables of a demo-301 run (37 at each of the two snapshots) are byte for byte the same
  under sim.data 0.4.0 and 0.5.0, and so is `run.json`. `lock.json` differs only in the lines
  naming the source: the commit, the tree and the new tag line.
- demo-301 has no operations layer, so nothing there moves.
- `schema/yaml_guard.R` now names its source as sim.data's released tag v0.5.0 (commit
  0dd5773f63411af83c1f7435bdfa8b41d8f64521, tree 2d5c13c9b3fb92b822daa27488c2a73150e1b51c), the
  same tree it was ported from before it was released. Only its header comment changes.
- A note, not a change: sim.data 0.5.0 stops a text seed of more than 10,000 characters. Here such
  a seed passes the study check and stops at the run, when sim.data reads it.
- Unchanged from study.portfolio 0.5.0: the YAML rule was checked with version 2.3.12 of the yaml package, and the
  known reading differences listed there (words such as `yes`, numbers such as `1e3`, block texts
  holding a number) still stand.
- Reading study files through sim.data's own exported reader is planned for a later version, once
  sim.data releases that reader; until then the seed rule here covers the difference.

## How it was checked

- `Rscript -e 'testthat::test_dir("tests", stop_on_failure = TRUE)'` with `SIM_DATA_PATH` at a
  v0.5.0 clone: 2809 passing, 0 failing, 0 warnings, 1 skipped (the YAML case set, which needs
  `STUDY_PORTFOLIO_YAML_CASES`).
- With `STUDY_PORTFOLIO_YAML_CASES` set to sim.data's YAML case set for 0.5.0, kept outside this
  repository: 2813 passing, 0 failing, 0 warnings, 0 skipped.
- Before the pins agreed, 30 tests failed: each one either read the 0.4.0 commit or tree, or ran
  a study whose study.yaml pinned 0.4.0 while its copy was from 0.5.0. One test also planted a
  change on the words "Arm B" in `leaf/raw_randomization.yaml`, which 0.5.0 no longer holds; it
  now plants the change on words the file still holds, and checks that the plant took.
- A fresh run of demo-301 under 0.5.0 and one of the previous commit under 0.4.0 were compared
  file by file: the 74 table files and `run.json` are identical. `check_raw_copy()` and
  `compare_raw_copy_to_clone()` pass against the v0.5.0 clone.
- Not run for this version beyond what the tests run: a demo-301 run with treatment codes
  released, and `build_portfolio()`.

# study.portfolio 0.5.0

demo-301 runs on sim.data 0.4.0, whose snapshots hold the end of study date, the end of treatment
date and the reported adverse event term. The SDTM and ADaM tables now read them directly.

## What it adds

- `studies/demo-301/workflows/1_raw/` is remade with `make_raw_copy()` from sim.data 0.4.0
  (commit 2f4a7f2, tag v0.4.0; `inst/workflows` tree 6196146664b9961acfb2a0f55992229d66666c96,
  66 files: one new, `reference/ae_reported_terms.yaml`, and six changed). demo-301's study.yaml,
  the tiny-1 test study, `lock.json` and `manifest.csv` pin the new commit.
- The three values worked out while sim.data lacked them are now read from the raw tables:
  - end of study: `Raw_STUDCOMP.study_end_dt`, in SDTM_DM RFENDTC and RFPENDTC, SDTM_DS's end of
    study row, and ADaM_ADSL EOSDT and STUDYDUR;
  - end of treatment: `Raw_SDRGCOMP.treatment_end_dt`, in SDTM_DM RFXENDTC, SDTM_DS's end of
    treatment row, SDTM_EX EXENDTC, ADaM_ADSL TRTEDT and TRTDUR, and ADaM_ADAE TRTEDT;
  - reported term: `Raw_AE.aeterm`, in SDTM_AE and ADaM_ADAE AETERM. AEDECOD stays the coded
    term.
  The `SWAP at sim.data 0.4.0` markers are gone, and the root README and both layer READMEs say
  where each value comes from now. No table or column is added, removed or renamed; AETOXGR
  stays, and there is no AESEV.
- Only three raw tables change, each by one column at the end: Raw_AE (`aeterm`), Raw_SDRGCOMP
  (`treatment_end_dt`) and Raw_STUDCOMP (`study_end_dt`). Their rows are the same.
- Of the later tables only SDTM_AE and ADaM_ADAE change (AETERM). SDTM_DM, SDTM_DS, SDTM_EX,
  ADaM_ADSL, ARD_AE_COUNTS and the five metric tables are byte for byte as before: the new end
  dates equal the ones worked out before.
- The test of the metric against gsm's own route now says that, for a participant whose study
  has ended, the two denominators come from different raw columns, so the match is a check that
  they agree rather than true by construction.
- The clone comparison test uses `SIM_DATA_PATH` when it names a git clone, and the test of
  demo-301's sim.data settings reads them from the study's own copy, so neither skips without
  `.deps/sim.data`.
- YAML shortcuts are refused before a file is parsed. A study file, a portfolio file and every
  layer workflow file (a phase's `_config.yaml` too, and the 1_raw files before sim.data reads
  them) must first pass the plain YAML rule in `schema/yaml_guard.R`: no anchors, aliases, tags,
  merge keys, lists or mappings used as names, `%` directive lines, second documents, byte order
  marks past the very start, or escaped NULs; at most 1,000,000 bytes, checked before the file is
  read, and at most 100 levels. The same signs in quotes, plain text, a block text or a comment
  are fine. A refusal names the line and the construct in one sentence. The rule is sim.data's,
  ported from its `R/yaml.R` under the Apache License 2.0; `schema/yaml_guard.R` says so. A `<<`
  alone as a value (`a: <<`, `- <<`) is read as the text `<<`, as sim.data reads it, and an empty
  file is read with no warning.
- A text value in a layer workflow file that starts with `expr(`, `exprs(`, `rlang::expr(` or
  `rlang::exprs(` is refused before anything runs, at any level of the file: workr runs such a
  parameter as R code. The YAML rule does not cover the rest: workflow files are code, and their
  SQL runs as written.
- Result names in layers 2 to 5 that differ only in letter case, from each other or from a raw
  table, stop the run before anything runs and name both forms: on a disk that ignores case the
  second file would overwrite the first.
- The build stops when an earlier build left a hidden `.<id>-old-*` or `.<id>-new-*` folder in the
  build folder, names each one, and removes nothing.
- Table ids in a run that differ only in letter case stop the build, as a repeated id does. So
  do two entries of run.json with the same snapshot, folder and file name, whatever its case.
- A hidden file in a run's snapshots that run.json does not list stops the build; a `.DS_Store`,
  as in the raw copy, is ignored.
- A study file's seed is checked as it is written. sim.data reads a study file by YAML 1.2 rules
  and the yaml package here by YAML 1.1 rules, and for some unquoted numbers the two differ
  without a word: `seed: 017` is 15 here and 17 in sim.data, so the same file would give two
  different studies. The seed now passes only as a plain whole number (digits, an optional minus,
  no leading zero, no plus, from -2147483647 to 2147483647) or as a text in quotes, on its own line
  `seed: ...` at the start of a line. Refused, each in one sentence that names the line and the
  value: exponents (`1e3`), other bases (`0o17`, `0x1F`, `0b101`), leading zeros (`017`, `08`),
  `1,000`, `1_000`, numbers past that range, decimals, words such as `yes` or `true`, `.inf`,
  `.nan`, `.na`, `null`, `~`, no value, an unquoted word, a block text (`|` or `>`), and a
  double-quoted text holding a backslash. A seed written any other way (a quoted name, or on one
  line with other settings) is refused too.
  The check runs wherever a study file is read, so `check_study()`, the run and the build all stop
  before the seed is used. Portfolio and layer workflow files are read as before.
- Known, and not mended here: other study settings can still read differently in sim.data. Words
  such as `yes` and `No` are true and false here and texts there, numbers such as `1e3` are texts
  here and numbers there, and a `>-` or `|-` block text holding a number is a number here and a text
  there. The plan: when sim.data 0.5.0 is released, study files take sim.data's reading whole,
  tested against its expected values.

## How it was checked

- `Rscript -e 'testthat::test_dir("tests", stop_on_failure = TRUE)'`: 2802 passing, 0 failing,
  1 skipped (the YAML case set, which needs `STUDY_PORTFOLIO_YAML_CASES`). The case set is
  sim.data's own, kept outside this repository, and it still changes, so no count is given
  for a run with it: such a run compares every file in the set with sim.data's sentence for it,
  and expects exactly the yaml package's three warnings on `1,000` and two numbers past the
  integer range, so it ends with no warning.
- The YAML rule was checked with version 2.3.12 of the yaml package. A test names that version
  and is red with any other, until the rule is checked again with it.
- At both demo-301 snapshots every end date in SDTM_DM, SDTM_DS, SDTM_EX, ADaM_ADSL and ADaM_ADAE
  equals its raw column, and none is after the snapshot date.
- Enrolled participants whose days on study come from the end of study date: 79 of 754 at
  2024-06-30, 737 of 754 at 2024-12-31. The metric still matches gsm's own route for all 150
  sites at both snapshots, with `expect_identical` and no tolerance.
- AETERM equals `Raw_AE.aeterm` and AEDECOD `mdrpt_nsv`. They differ in 504 of 707 events at
  2024-06-30 and 1489 of 2118 at 2024-12-31.
- Of the 707 events in both snapshots, one event's AETOXGR rises from the first to the second and
  none falls; the tests allow a rise and refuse a fall, in SDTM_AE and ADaM_ADAE.
- `check_raw_copy()` and `compare_raw_copy_to_clone()` pass against the v0.4.0 clone.
- A fresh run gives the committed `lock.json`, byte for byte.
- Each refused construct has a made-up file in `tests/fixtures/yaml-rule/refused/`, and the same
  signs in harmless places one in `read/`. A file of ten lines that stands for a billion values,
  built in the test, is refused at its first line in under two seconds; padded to the size limit
  with the anchor at its end, in under ten.
- With `STUDY_PORTFOLIO_YAML_CASES` set to a folder of sim.data's own YAML test cases, every
  refused file is refused with sim.data's sentence and every other file is read.
- The put-back path of the build is tested: when the new build cannot be moved in, the earlier
  one is put back byte for byte; when that fails too, it is kept aside, the message names it, and
  the next build stops and names it.

# study.portfolio 0.4.0

demo-301's first reporting tables: adverse event counts by site, and gsm's adverse event rate
(KRI 0001) computed from ADaM, shown identical to gsm's own route from the raw tables.

## What it adds

- `studies/demo-301/workflows/4_reporting/4_1_ard/`: ARD_AE_COUNTS, one SQL query on ADaM_ADSL
  and ADaM_ADAE. One row per site with an enrolled participant, sites with no adverse event
  included, with the enrolled count, adverse events (all, serious, treatment emergent) and total
  days on study. Wide, one row per site; the folder's `README.md` says why.
- `studies/demo-301/workflows/4_reporting/4_2_metrics/`: gsm.kri 1.7.0's `kri0001.yaml`
  (Gilead Sciences, Apache License 2.0), copied with a NOTICE and a SOURCE.json and changed only
  to read ADaM_ADSL (enrolled participants) and ADaM_ADAE in place of gsm.mapping's Mapped_SUBJ
  and Mapped_AE. gsm.core 1.3.1 runs it. Five small workflows take its five tables out of the
  list it ends with: `Analysis_kri0001_Input`, `_Transformed`, `_Analyzed`, `_Flagged` and
  `_Summary`. The folder's `README.md` gives the naming.
- `tests/fixtures/gsm.kri/`: the published `kri0001.yaml`, unmodified, for gsm's own route.
- `run_study()` also returns every table it wrote as it was in memory (`tables`), so the tests
  can compare numbers before they become text.
- `build_portfolio()` publishes the `ard` and `metrics` folders, with labels for the six tables.
- The new tables carry no arm, so they read the same with treatment codes held or released.
- `RunSQL()` switches off duckdb's external access before each query, so a workflow's SQL cannot
  read or write a file, attach a database or install an extension; the registered tables work as
  before. A test checks that `read_csv()` and `COPY` fail.
- `build_portfolio()` checks every published table's sha256 against run.json before it touches
  `build/<id>`, and stops, naming the file, when one does not match or run.json has no sha256
  for it. The last build is left in place. Tests cover both.
- ADaM_ADSL compares DSDECOD with `IS DISTINCT FROM` rather than `<>`, so an end of study row
  with no reason is not dropped; enrollyn likewise. No table changes at demo-301's snapshots.
- The kri0001.yaml copy's header and NOTICE now name every change from the upstream file,
  including the ENRLFL column in its spec and the dropped blank line at its end; SOURCE.json
  has the copy's new sha256. Both NOTICE files give what was found when the copy was compared
  against the source repository on 23 December 2026: the test copy's sha256 equals the upstream
  file at the commit tag v1.7.0 points at, DESCRIPTION gives Version 1.7.0 and License "Apache
  License (>= 2)" with Gilead Sciences as copyright holder, LICENSE.md is the Apache License 2.0,
  and there is no upstream NOTICE file at that commit.
- The kri0001.yaml copy's Enrolled_ADSL step uses this project's `RunSQL()` in place of
  `workr::RunQuery`, so it too runs with external access switched off. Its five tables are
  unchanged. The copy's header, NOTICE and SOURCE.json say so.
- `build_portfolio()` is stricter about the run it publishes. Before `build/<id>` is touched, it
  stops when run.json lists no tables; when a snapshot is not a `YYYY-MM-DD` date, a folder is
  not a layer folder, or a table or file name is not a plain name (letters, digits, underscore,
  dot and dash, not starting with a dot, no `..`); when a table id is listed twice in one
  snapshot; and when a file in the run's snapshots folder is not listed in run.json.
- `build_portfolio()` writes the new build into a temporary folder beside `build/<id>`, checks
  every copy, and moves it into place only when all of it has succeeded, so a build that fails
  part way leaves the earlier build as it was.
- `build_portfolio()` stops when portfolio.yaml has an empty `id` or `title`, rather than leaving
  the key out of portfolio.json. Built outside a git repository, `built_from` holds only its
  `note`, with no empty `commit` or `dirty`.
- study.yaml's `phase` stays optional, but may not be empty.
- The SDTM README says that at demo-301's two published snapshots the old adverse event ordering
  moves no event and the old disposition ordering moves one row. It gives no figure from the
  longer run made when the ordering was changed, since that run is not kept. Tests hold both
  counts.
- A test of `RunSQL()` reads the external access setting inside the query, so it fails if the
  setting is no longer switched off. Tests remove the files they write under R's temporary
  folder when they end.
- README notes: where SDTM values differ from the standard terms (RACE `BLACK`, COUNTRY as a
  name, AETOXGR as a number, `NOT ASSIGNED` for a participant dosed before randomization); that
  `Raw_SUBJ` does hold an end of treatment date for early discontinuations; that decimals in the
  written CSVs carry 15 significant digits; and that ARD_AE_COUNTS's DAYS_ON_STUDY includes
  enrolled participants never dosed.

## How it was checked

- `Rscript -e 'testthat::test_dir("tests", stop_on_failure = TRUE)'`: 2401 passing, 0 failing,
  0 skipped.
- At both demo-301 snapshots, gsm's own route (Raw_AE and Raw_SUBJ through gsm.mapping 1.1.6's AE
  and SUBJ mappings, then the unmodified kri0001.yaml, then gsm.core) and the ADaM route give
  identical results: for all 150 sites, numerator, denominator, metric, score and flag are equal
  with `expect_identical` and no tolerance, and so are the five tables whole (the input after
  sorting by participant). Sites with no adverse event: 8 at 2024-06-30, 2 at 2024-12-31.
- ARD_AE_COUNTS's adverse events and days on study equal the metric's input summed by site, for
  every site at both snapshots.
- A copy of the layers that starts from the adverse events, and so drops the sites with none, is
  reported as a mismatch: at 2024-06-30, all 150 sites differ (8 missing, and every other score
  moved, since the overall rate changed), and the ARD check fails too.
- The test copy of `kri0001.yaml` has the sha256 recorded for gsm.kri 1.7.0, and the modified
  copy has the sha256 in its SOURCE.json.
- With Enrolled_ADSL on `RunSQL()`, a fresh run and build give the same 74 table checksums as
  before, and the match test still reports 150 sites and 0 mismatches at both snapshots.
- Each new build check has a test that breaks a copy of a run and shows the earlier build left
  byte for byte, including a build that fails while copying.
- Every column of ARD_AE_COUNTS is counted again in the tests from ADaM_ADAE and ADaM_ADSL, site
  by site, at both snapshots, and equals the table exactly.
- ADAE's ASTDY and AENDY are worked out again from the written file, with no day 0.
- A run of tiny-1 with treatment codes released shows each participant's own arm from
  Raw_Randomization in SDTM_DM, ADaM_ADSL and ADaM_ADAE, at both its snapshots, and no Blinded.
- The match test is a plumbing test: both routes read the same raw days on study and make the
  same gsm.core calls, so it catches lost or doubled rows, a wrong site column, filter or
  mapping, not a fault in gsm's method.
- A fresh run still gives the committed `lock.json`, byte for byte.
- The run and the build were run and their output read: `demos/v0.4.0.md`.

# study.portfolio 0.3.0

demo-301's first SDTM and ADaM tables, made from its raw tables at each snapshot, written and
published beside them.

## What it adds

- `studies/demo-301/workflows/2_standard/2_1_sdtm/`: SDTM_DM, SDTM_DS, SDTM_EX and SDTM_AE.
- `studies/demo-301/workflows/3_adam/`: ADaM_ADSL and ADaM_ADAE.
  - Each is one workr workflow with one SQL step. Each folder's `README.md` lists every column,
    its raw source, the standard columns left out and why.
  - Nothing in them makes data. Three values sim.data 0db809a does not hold in its snapshots are
    worked out from what it does, each marked `SWAP at sim.data 0.4.0:` in its SQL: the end of
    study (enrollment date plus `timeonstudy`), the end of treatment (`Raw_SDRGCOMP.phase`) and
    the reported adverse event term (the coded preferred term).
- `portfolio/steps.R`: `RunSQL(lData, strQuery)`, a workflow step that joins the tables a query
  names in an in-memory duckdb. workr's `RunQuery` takes one table only.
- `run_study()` writes each layer's tables under `snapshots/<date>/<folder>/`, prints them, and
  records every table's sha256 in `run.json`. `lock.json` is unchanged: the raw tables only.
- `build_portfolio()` publishes the `sdtm` and `adam` folders with labels for the six tables, and
  stops if a copied table does not match its sha256 in `run.json`.
- With codes held, ARM and TRT01P read `Blinded` in every SDTM and ADaM table too. This is still
  a display rule for practice, not real blinding: the seed is public and the arms can be recovered.
- Sequence numbers (DSSEQ, AESEQ, and AESEQ in ADaM_ADAE) are stable across snapshots: a record
  keeps its number at every later snapshot. Rows are numbered in the order they were entered,
  then by date (and, in SDTM_DS, by kind of event), so a record that arrives late is numbered
  after every record already there. The tests compare the two snapshots record by record.

## How it was checked

- `Rscript -e 'testthat::test_dir("tests", stop_on_failure = TRUE)'`: 2095 passing, 0 failing,
  0 skipped.
- At both demo-301 snapshots: SDTM_DM has one row per `Raw_SUBJ` row (everyone screened, the
  same people as in `Raw_IE`); ADSL's days on study equal `timeonstudy` for every enrolled
  participant, and its end of study equals every `Raw_Death` and `Raw_Consents` date; ADAE has
  exactly the `Raw_AE` rows of enrolled participants, by key; SDTM_EX has one row per dosed
  participant and its span equals `timeontreatment`; SDTM_DS has one end of study row per
  `Raw_STUDCOMP` row and one end of treatment row per `Raw_SDRGCOMP` row.
- Two runs give identical SDTM and ADaM tables and `run.json`, byte for byte (tiny-1 with
  demo-301's layers); a fresh demo-301 run still gives the committed `lock.json`.
- A repeated result name in a copy of demo-301's layers stops the run, naming both files, and
  writes nothing.
- The run and the build were run and their output read: `demos/v0.3.0.md`.

# study.portfolio 0.2.0

A study's raw tables: run from its seed, locked by checksum, blinded when its codes are held,
and published by the build.

## What it adds

- `studies/demo-301/workflows/1_raw/`: sim.data's workflows, copied unchanged from
  jwildfire/sim.data at commit 0db809a (`inst/workflows`, 65 files), with sim.data's `NOTICE`.
  - `SOURCE.json` names the repository, commit, git tree hash
    (d3f92c4a7cf9c6e738a7546c52c5c6bdb5efb62d), license and a sha256 per file.
  - `portfolio/raw_copy.R`: `check_raw_copy()` checks the copy against `SOURCE.json`, including
    the git tree hash, worked out from the bytes alone. `compare_raw_copy_to_clone()` also checks
    it against a clone of sim.data, file by file.
- `portfolio/run.R`: `run_study(id, out = "runs", treatment_codes = NULL)`.
  - Checks the study and its copy, finds sim.data (installed, `SIM_DATA_PATH`, `.deps/sim.data`)
    and stops if it is at another commit.
  - `study_to_ds_args()` turns the study file into `ds_run()` arguments. It is a stopgap, to be
    removed when sim.data reads study files itself.
  - Runs `ds_run()` and `ds_snapshots()`, takes a sha256 of each raw table's CSV bytes, and writes
    `runs/<id>/lock.json`, `runs/<id>/run.json` and the tables as plain CSV.
  - With treatment codes held, `Raw_Randomization.arm`, sim.data's only arm column, becomes
    `Blinded`. The run then looks for every real arm value in everything it would write and
    stops, writing nothing, if one is left.
  - `Blinded` is a display rule for practice, not real blinding: the seed is public, the copied
    `1_raw` files name the arms, and anyone can run sim.data again and see them.
  - `run_layers()` runs layers 2 to 5 through workr, one `RunProject()` call per layer folder, and
    stops when two workflows would make a result with the same name (workr alone keeps the
    later one).
- `studies/demo-301/lock.json`: the lock of demo-301's pinned run (25 tables at 2 snapshots).
- `portfolio/build.R`: when `runs/<id>/` exists, the build copies the tables into
  `build/<portfolio>/studies/<id>/snapshots/` and writes `index.json` (format
  `study.portfolio/index/1`). `portfolio.json` keeps its format and gains `run.published` and
  `run.snapshots` for each study.
- `manifest.csv`: the sim.data commit and tree, and the versions of workr and the R packages the
  tests ran with.
- `tests/fixtures/`: a tiny study (`tiny-1`, 40 participants) and a three-folder workr fixture.

## How it was checked

- `Rscript -e 'testthat::test_dir("tests", stop_on_failure = TRUE)'`: 1640 passing, 0 failing,
  0 skipped.
- Two runs give the same `lock.json` and the same tables, byte for byte; the lock is the same with
  codes held or released; a fresh demo-301 run gives the committed lock.
- With codes held, no arm label from a released run appears in any file the run writes.
- The copy check passes, and fails on a changed, added or missing file in a temporary copy.
- Every `index.json` field is checked against the files on disk: rows, column names, bytes and
  sha256.
- The run and the build were run and their output read: `demos/v0.2.0.md`.

# study.portfolio 0.1.0

The study file, its check, the first study and the portfolio index.

## What it adds

- `schema/study.schema.json`: the shape of a study's `study.yaml` (JSON Schema, draft 2020-12),
  format line `study.portfolio/study/1`.
  - Every study states its `origin`: `simulated` (made by sim.data from a `seed`) or `public`
    (taken from a pinned `source`: repository, commit, license and the layer it starts at).
  - `study` and `build` belong to study.portfolio. `protocol`, `conduct` and `findings` are open:
    their setting names belong to sim.data.
  - `build` holds the snapshot dates and whether treatment codes are `held` or `released`.
- `schema/check.R`: `check_study(path)` checks a file against the schema and says what is wrong,
  one plain sentence per problem. It also checks three things the schema cannot say: snapshots in
  date order, the `id` matching the study's folder, and `protocol.study_id` matching the `id`.
  It runs from a terminal too: `Rscript schema/check.R <files>`.
- `studies/demo-301/study.yaml`: the first study, simulated, phase 2, 1,000 screened participants
  at 150 sites, treatment codes held.
- `portfolio/sim-study.yaml` and `portfolio/build.R`: `build_portfolio("sim-study")` checks each
  listed study and writes `build/sim-study/portfolio.json` (format `study.portfolio/portfolio/1`)
  with each study's id, title, origin and phase, the commit it was built from, and whether the
  working tree had uncommitted changes. It copies each study's folder beside it.
- `examples/valid/` (two simulated studies, one public) and `examples/invalid/` (one file per
  rule).
- `VERSION`, the one place the version is written.

## How it was checked

- `Rscript -e 'testthat::test_dir("tests", stop_on_failure = TRUE)'`: 147 passing, 0 failing,
  0 skipped.
- The tests read the schema file itself: every required key, enum, pattern, closed object and
  origin rule in it is broken on purpose and must be refused, and the schema may use only the
  keywords the check applies. A rule added to the schema without the check enforcing it fails.
- Every good example passes; each bad example fails with exactly one sentence, its own.
- demo-301's `protocol`, `conduct` and `findings` names are all sim.data settings (read from a
  local copy of sim.data; the test is skipped without one).
- The build was run and its output read: `demos/v0.1.0.md`.
