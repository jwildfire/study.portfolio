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

## License

Apache-2.0. See `LICENSE`.
