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
