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

A run needs R (4.1 or later) and a copy of sim.data. Until sim.data is installed as a package, put
a clone of it at `.deps/sim.data` (the folder is ignored by git); `manifest.csv` names the commit.

## Checking a study and building a portfolio

These are plain R scripts, sourced by path from the repository's top folder. They are not an R
package. They need R and the packages yaml and jsonlite; the tests need testthat (edition 3);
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

  The build stops, writing nothing, if a listed study is missing or fails the check.
- Run the tests:

  ```sh
  Rscript -e 'testthat::test_dir("tests", stop_on_failure = TRUE)'
  ```

The version is in `VERSION`.

## License

Apache-2.0. See `LICENSE`.
