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
sim.data at the commit the study pins. demo-301's reporting layer also needs gsm.core (and the
packages it imports, among them dplyr), and its tests need gsm.mapping. `manifest.csv` names that commit and the package versions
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
  - `snapshots/<date>/<folder>/<Table>.csv`: each later layer's tables, in the same plain CSV;
    a number with decimals (the metric's rates and scores) is written to 15 significant digits,
    so the files are for display and do not reproduce the doubles in memory exactly;
  - `run.json`: every table written, raw and later layers, with its rows, columns and sha256,
    read by the build. `lock.json` stays the raw tables' lock only.
- When the study's treatment codes are `held`, every treatment arm is written as `Blinded`: in
  the raw tables and in every SDTM and ADaM table made from them (ARM in SDTM_DM, ARM and TRT01P
  in ADaM_ADSL and ADaM_ADAE). The ARD and metric tables carry no arm. The later layers read
  the arm only after it is hidden. The
  lock is taken before that, so it is the same held or released. `run_study("demo-301",
  treatment_codes = "released")` shows the arms.
- What `Blinded` does and does not hide. It is a display rule for practicing a blinded review,
  not real blinding, in the raw, SDTM and ADaM tables alike. The study's seed is public, the copied sim.data files under
  `workflows/1_raw/` name the arms (in `reference/arms.yaml`), and anyone can run sim.data again from the seed
  and see each participant's arm. Do not treat a held study as concealing anything.
- A study runs sim.data's workflows from its own copy, `studies/<id>/workflows/1_raw/`, made
  unchanged from sim.data at the pinned commit. Its `SOURCE.json` lists the repository, commit,
  release tag, git tree hash, license and a sha256 per file; the run checks the copy against it
  first, by the commit, the tree and the file hashes. The tag is for the record only: a tag is a
  name that can move, so no check rests on it.
- Layers 2 to 5, when a study has them, are folders beside `1_raw` (`2_standard/2_1_sdtm`,
  `3_adam`, and so on), run by workr in sorted order. Each workflow's result is named from its
  `Type` and `ID`; a name used twice stops the run, naming both files.

## demo-301's SDTM and ADaM tables

demo-301 has two later layers. Each workflow is one SQL query, run by `RunSQL()`
(`portfolio/steps.R`), which joins the tables the query names in an in-memory duckdb. workr's
own `RunQuery` takes one table only. Nothing in these layers makes data: every value is read or
worked out from the raw tables, and a standard column with no raw source is left out.

| Folder | Table | What it is | Rows |
|---|---|---|---|
| `2_standard/2_1_sdtm` | SDTM_DM | Demographics | one per screened participant (a `Raw_SUBJ` row) |
| | SDTM_DS | Disposition | one per screen failure, randomization, end of treatment and end of study |
| | SDTM_EX | Exposure | one per dosed participant, first dose to end of treatment |
| | SDTM_AE | Adverse events | one per `Raw_AE` row |
| `3_adam` | ADaM_ADSL | Subject level | one per screened participant, with enrolled, randomized and dosed flags |
| | ADaM_ADAE | Adverse events for analysis | one per adverse event of an enrolled participant, with study days and a treatment emergent flag |

Each folder's `README.md` lists every column, where it comes from, and what is left out and why.
In short: no arm codes or actual treatment, no consent or birth date, no single doses, no
severity (sim.data grades toxicity instead), and no analysis set rules beyond the three flags.

### End dates and reported terms

Since sim.data 0.4.0 the snapshot tables hold each of these directly, and the SQL reads them:

1. End of study: `Raw_STUDCOMP.study_end_dt`, the participant's last day on study. Used in
   SDTM_DM (RFENDTC, RFPENDTC), SDTM_DS and ADaM_ADSL (EOSDT, and STUDYDUR for a participant
   whose study has ended).
2. End of treatment: `Raw_SDRGCOMP.treatment_end_dt`, the last day of treatment. Used in SDTM_DM
   (RFXENDTC), SDTM_DS, SDTM_EX, ADaM_ADSL (TRTEDT, TRTDUR) and ADaM_ADAE (TRTEDT).
3. Reported term: `Raw_AE.aeterm`, the event in the site's own words. Used in SDTM_AE and
   ADaM_ADAE (AETERM). AEDECOD stays the coded term `Raw_AE.mdrpt_nsv`.

A snapshot holds a `Raw_STUDCOMP` or `Raw_SDRGCOMP` row only once it is entered, so a participant
still on study or on treatment has no end date. The tests check every end date against its raw
column, and the end of study against `Raw_SUBJ.timeonstudy` and the death and withdrawal dates
sim.data records separately.

## demo-301's adverse event counts and rate

demo-301's reporting layer reads the ADaM datasets only.

| Folder | Table | What it is | Rows |
|---|---|---|---|
| `4_reporting/4_1_ard` | ARD_AE_COUNTS | Adverse event counts by site | one per site with an enrolled participant, sites with no adverse event included |
| `4_reporting/4_2_metrics` | Analysis_kri0001_Input | Adverse event rate (KRI 0001): input | one per enrolled participant |
| | Analysis_kri0001_Transformed, _Analyzed, _Flagged, _Summary | Adverse event rate (KRI 0001): rate, score and flag | one per site |

- ARD_AE_COUNTS is one SQL query, wide: one row per site, with the enrolled participants, the
  adverse events (all, serious and treatment emergent) and the total days on study.
- The rate is gsm's own key risk indicator 0001, from gsm.kri 1.7.0 (Gilead Sciences, Apache
  License 2.0), copied with a NOTICE that lists the changes, and changed only to read ADaM_ADSL (enrolled
  participants) and ADaM_ADAE in place of gsm.mapping's mapped tables. gsm.core's functions do
  the work; nothing here reimplements gsm's statistics.
- The tests run gsm's own route on the same raw tables (gsm.mapping's AE and SUBJ mappings, then
  the published kri0001.yaml, kept unmodified in `tests/fixtures/gsm.kri/`) and check that the
  numerator, denominator, metric, score and flag are identical for every site at both snapshots,
  with no tolerance. For a participant whose study has ended the two denominators come from
  different columns (`Raw_STUDCOMP.study_end_dt` for the ADaM route, `Raw_SUBJ.timeonstudy` for
  gsm's), so there the match is a check that the two agree. They also check that the ARD's counts and days equal the metric's input,
  and that a route that drops the sites with no adverse event is caught.
- Each folder's `README.md` lists the columns, and the metrics folder says how the tables are
  named.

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
- Before any study file, portfolio file or layer workflow file is parsed, it must pass the plain
  YAML rule in `schema/yaml_guard.R`, which is sim.data's rule for its own study files: no
  anchors (`&`), aliases (`*`), tags (`!`), merge keys (`<<`), lists or mappings used as names
  (`?`), `%` directive lines, second documents, byte order marks past the very start, or escaped
  NULs; at most 1,000,000 bytes and 100 levels. The same signs in quotes, plain text, a block
  text or a comment are fine. A refusal names the line and the construct. The rule does not make
  a workflow file safe to run: workflow files are code, and their SQL runs as written. The one
  more thing refused in layers 2 to 5 is a text value that starts with `expr(` or `exprs(`, which
  workr would run as R code.
- Build a portfolio's index into `build/` (ignored by git):

  ```sh
  Rscript -e 'source("portfolio/build.R"); build_portfolio("sim-study")'
  ```

  The build stops, writing nothing, if a listed study is missing or fails the check. When a study
  has a run in `runs/<id>/`, the build also publishes it: the tables under
  `studies/<id>/snapshots/`, and `studies/<id>/index.json` listing each snapshot, folder and
  table with its rows, columns, size and sha256. Folder ids are `raw`, `sdtm`, `operations`,
  `adam`, `ard`, `metrics`, `results` and `displays`; only folders with tables are listed. The
  build stops if a copied table does not match the sha256 in `run.json`. It also stops, and
  removes nothing, if an earlier build left a hidden `.<id>-old-*` or `.<id>-new-*` folder in
  `build/`: that is an earlier build kept aside when the new one could not be moved in, or a new
  one a crash left behind. Look inside, keep what you need, and remove it before building again.
- Run the tests:

  ```sh
  Rscript -e 'testthat::test_dir("tests", stop_on_failure = TRUE)'
  ```

The version is in `VERSION`.

## License

Apache-2.0. See `LICENSE`.
