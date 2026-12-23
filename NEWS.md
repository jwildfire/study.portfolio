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
  0 skipped, in 33 to 43 seconds (a demo-301 run takes about 14 seconds, tiny-1 about 4).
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
