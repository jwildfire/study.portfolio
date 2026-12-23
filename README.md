# study.portfolio

A portfolio of simulated and public clinical studies, each built in the open from one file.

Every study lives in `studies/<id>/` and is described by a `study.yaml`. A run takes that file
through five layers, each a folder of plain workflow files:

1. raw: the tables a study database would hold (simulated by sim.data, or taken from a public source)
2. standard: SDTM domains and operations tables
3. analysis: ADaM datasets
4. reporting: counts, metrics and results
5. displays: tables and listings

This repository is being built one small version at a time. `NEWS.md` says what each version adds
and how it was checked.

## Running locally

A run needs R (4.1 or later), the R packages yaml, jsonlite, digest, workr, DBI and duckdb, and
sim.data at the commit the study pins. `manifest.csv` names that commit and the package versions
the tests were run with.

- sim.data is looked for in this order: an installed package, the folder named by the environment
  variable `SIM_DATA_PATH`, then a clone at `.deps/sim.data` (ignored by git). A clone is loaded
  with pkgload. With none of them, the run stops and says so.
- Run a study:

  ```sh
  Rscript -e 'source("portfolio/run.R"); run_study("demo-301")'
  ```

  It writes `runs/demo-301/` (ignored by git):
  - `snapshots/<date>/1_raw/<Table>.csv`: every raw table at every snapshot date in the study's
    `build.snapshots`, as plain CSV (UTF-8, ISO dates, empty for missing, `\n` line ends);
  - `lock.json`: a sha256 of each raw table at each snapshot, its rows and its number of columns,
    with the study id, the seed and the sim.data commit. No times and no paths, so two runs give
    the same file byte for byte. The study's own copy is committed at `studies/<id>/lock.json`,
    and the run says whether it matches;
  - `run.json`: what was written, read by the build.
- When the study's treatment codes are `held`, every treatment arm is written as `Blinded`. The
  lock is taken before that, so it is the same held or released. `run_study("demo-301",
  treatment_codes = "released")` shows the arms.
- What `Blinded` does and does not hide. It is a display rule for practicing a blinded review,
  not real blinding. The study's seed is public, the copied sim.data files under
  `workflows/1_raw/` name the arms in their SQL, and anyone can run sim.data again from the seed
  and see each participant's arm. Do not treat a held study as concealing anything.
- A study runs sim.data's workflows from its own copy, `studies/<id>/workflows/1_raw/`, made
  unchanged from sim.data at the pinned commit. Its `SOURCE.json` lists the repository, commit,
  git tree hash, license and a sha256 per file; the run checks the copy against it first.
- Layers 2 to 5, when a study has them, are folders beside `1_raw` (`2_standard/2_1_sdtm`,
  `3_adam`, and so on), run by workr in sorted order. Each workflow's result is named from its
  `Type` and `ID`; a name used twice stops the run.

## Checking a study and building a portfolio

These are plain R scripts, sourced by path from the repository's top folder. They are not an R
package. They need R and the packages yaml, jsonlite and digest; the tests need testthat (edition 3);
the build needs git for the commit it records.

- Check one or more study files from a terminal (exits 1 if any fails):

  ```sh
  Rscript schema/check.R studies/demo-301/study.yaml
  ```

- Or from R: `source("schema/check.R"); check_study("studies/demo-301/study.yaml")` returns
  `TRUE` invisibly, or stops with each problem as its own sentence. With `error = FALSE` it
  returns the problems instead.
- Build a portfolio's index into `build/` (ignored by git):

  ```sh
  Rscript -e 'source("portfolio/build.R"); build_portfolio("sim-study")'
  ```

  The build stops, writing nothing, if a listed study is missing or fails the check. When a study
  has a run in `runs/<id>/`, the build also publishes it: the tables under
  `studies/<id>/snapshots/`, and `studies/<id>/index.json` listing each snapshot, folder and
  table with its rows, columns, size and sha256.
- Run the tests:

  ```sh
  Rscript -e 'testthat::test_dir("tests", stop_on_failure = TRUE)'
  ```

The version is in `VERSION`.

## License

Apache-2.0. See `LICENSE`.
