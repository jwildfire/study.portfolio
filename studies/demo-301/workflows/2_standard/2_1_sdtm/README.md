# 2.1 SDTM

Four SDTM domains, made from the raw tables at each snapshot. Each file is one workr workflow
with one `RunSQL` step (see `portfolio/steps.R`), a SQL query over the raw tables by name.
Nothing here makes data: every value is read or worked out from a raw table, and a column with
no raw source is left out and listed below.

- `USUBJID` is the study id, a dash and the participant id (`demo-301-S0216`), as in
  `Raw_ENROLL.subjectid`.
- Dates are written as ISO dates (`2024-03-26`). sim.data records no times.

## SDTM_DM: demographics

One row per screened participant. Screened means having a `Raw_SUBJ` row: sim.data writes it on
the day a participant is screened, enrolled or not, and every one of them has inclusion and
exclusion answers in `Raw_IE`.

| Column | From |
|---|---|
| STUDYID, SUBJID | `Raw_SUBJ.studyid`, `Raw_SUBJ.subjid` |
| DOMAIN | `DM` |
| RFSTDTC, RFXSTDTC | `Raw_SUBJ.firstdosedate` |
| RFENDTC, RFPENDTC | end of study (SWAP 1 below); empty while on study |
| RFXENDTC | end of treatment (SWAP 2 below); empty while on treatment |
| DTHDTC, DTHFL | `Raw_Death.death_dt`; `Y` when there is a `Raw_Death` row |
| SITEID | `Raw_SUBJ.invid` |
| AGE, AGEU | `Raw_SUBJ.agerep`, `YEARS` |
| SEX | `Raw_SUBJ.sex` |
| RACE | `Raw_SUBJ.race`, in capitals |
| ARM | `Raw_Randomization.arm`: `Blinded` when treatment codes are held |
| ARMNRS | `SCREEN FAILURE` when `Raw_SUBJ.enrollyn` is `N`; `NOT ASSIGNED` when enrolled with no `Raw_Randomization` row yet |
| COUNTRY | `Raw_SUBJ.country`, as sim.data writes it (`Japan`, `UK`, `US`) |

Left out: ARMCD, ACTARM and ACTARMCD (sim.data has no arm codes and records no actual treatment
apart from the planned arm); RFICDTC (no consent date: `Raw_Consents` holds withdrawals only);
BRTHDTC (age only); ETHNIC; DMDTC and DMDY. COUNTRY is not turned into the ISO three-letter
code, because that needs a lookup table sim.data does not give.

## SDTM_DS: disposition

One row per event, from four tables.

| Event | From | DSDECOD | DSCAT, DSSCAT | DSSTDTC |
|---|---|---|---|---|
| Screen failure | `Raw_ENROLL` rows with `enrollyn` `N` | `SCREEN FAILURE` (DSTERM: `sfreas`) | DISPOSITION EVENT, STUDY PARTICIPATION | `enroll_dt` |
| Randomization | `Raw_Randomization` | `RANDOMIZED` | PROTOCOL MILESTONE, empty | `rgmn_dt` |
| End of treatment | `Raw_SDRGCOMP` | `COMPLETED` when `sdrgyn` is `Y`, else `Raw_SUBJ.drv_premature_discontinuation_reason` in capitals | DISPOSITION EVENT, STUDY TREATMENT | SWAP 2 |
| End of study | `Raw_STUDCOMP` | `COMPLETED` when `compyn` is `Y`, else `compreas` in capitals (`Withdrew Consent` becomes `WITHDRAWAL BY SUBJECT`) | DISPOSITION EVENT, STUDY PARTICIPATION | SWAP 1 |

DSSPID is the raw row's `event_id`. When sim.data gives no reason for an early end of treatment,
DSTERM is `NOT COMPLETED` and DSDECOD is empty.

DSSEQ numbers each participant's rows, and a row keeps its number at every later snapshot (see
Sequence numbers below). Rows are numbered in the order they were entered (the raw row's
`entered_dt`), then by DSSTDTC, then by kind of event (screen failure, randomization, end of
treatment, end of study), then by DSSPID. Numbering by date alone, or by date and kind, is not
enough: sim.data sometimes enters an end of study row a few days before the randomization row it
follows, so a row arriving later can sort ahead of one already numbered.

The rule the tests check: one end of study row per `Raw_STUDCOMP` row and one end of treatment
row per `Raw_SDRGCOMP` row, and no participant has two disposition events of the same kind.

Left out: DSSTDY and EPOCH; an informed consent milestone (no consent date).

## SDTM_EX: exposure

One row per dosed participant (`Raw_SUBJ.firstdosedate` is set). sim.data records no single
doses, so the row is one span, from first dose to the end of treatment.

| Column | From |
|---|---|
| EXSEQ | `1` |
| EXTRT | `Raw_STUDY.product`, the study product's name (not the arm) |
| EXSTDTC | `Raw_SUBJ.firstdosedate` |
| EXENDTC | end of treatment (SWAP 2); empty while on treatment |

The rule the tests check: where treatment has ended, EXENDTC minus EXSTDTC equals
`Raw_SUBJ.timeontreatment`.

Left out: EXDOSE, EXDOSU, EXDOSFRM, EXDOSFRQ, EXROUTE and VISIT (no dosing records).

## SDTM_AE: adverse events

One row per `Raw_AE` row.

| Column | From |
|---|---|
| AESEQ, AESPID | numbered within participant in the order events were entered (`entered_dt`), then by start date and `event_id` (see Sequence numbers below); `Raw_AE.event_id` |
| AETERM | the coded preferred term `mdrpt_nsv` (SWAP 3) |
| AEDECOD, AEBODSYS | `mdrpt_nsv`, `mdrsoc_nsv` |
| AESER, AEREL | `aeser`, `aerel` |
| AETOXGR | `aetoxgr` |
| AEOUT | `aeout`, in capitals |
| AESDTH | `aesdth` (`Yes`/`No` as `Y`/`N`) |
| AESTDTC | `aest_dt` |
| AEENDTC | `aeen_dt`, only when `aeongo` is `N`. For an ongoing event sim.data's `aeen_dt` is the last day it was seen, not an end date |
| AEENRF | `ONGOING` when `aeongo` is `Y` |

Left out: AESEV (sim.data grades toxicity, kept as AETOXGR); AEACN; the seriousness criteria
(AESHOSP and the like); AELLT, AEHLT and the MedDRA codes (only the preferred term and the
system organ class are recorded); AESTDY and AEENDY (in ADaM_ADAE as ASTDY and AENDY).

## Where the values differ from the standard

These columns hold sim.data's own values, not the SDTM controlled terms. A reader comparing with
another study should know:

- RACE is `BLACK` where the standard term is `BLACK OR AFRICAN AMERICAN`. The other values
  (`ASIAN`, `OTHER`, `WHITE`) are sim.data's in capitals.
- COUNTRY is a country name or short form (`Japan`, `UK`, `US`), not the ISO three-letter code
  (`JPN`, `GBR`, `USA`) the standard asks for.
- AETOXGR is written as a number (`1` to `5`); SDTM stores it as text.
- A participant dosed before the randomization row arrives (two at demo-301's 2024-06-30
  snapshot, none at 2024-12-31) has no ARM and an ARMNRS of `NOT ASSIGNED`. The standard term
  for a participant treated without being assigned an arm is `UNPLANNED TREATMENT`. In ADaM_ADSL
  that participant reads SAFFL `Y` and RANDFL `N`.

## Sequence numbers

DSSEQ and AESEQ never change once a record has one: the record has the same number at every
later snapshot.

- Why entry date first. A snapshot holds exactly the raw rows entered on or before its date, and
  a row's `entered_dt` never changes from one snapshot to the next. So every row that arrives
  after a snapshot has a later `entered_dt` than every row already in it, and is numbered after
  all of them. The rows already there keep their order between themselves.
- Why not start date first. Adverse events are often reported days or weeks after they start.
  At demo-301's 2024-12-31 snapshot, 51 events that started on or before 2024-06-30 were reported
  after it. Numbered by start date, such an event takes an earlier number and pushes the others
  down. The event id alone does not follow the order events arrive in either.
- How it was checked. When the ordering was changed, demo-301 was run at 50 weekly snapshot
  dates through 2024, plus the study's own two, and every record's number compared with the
  snapshot before. The figures here come from that run. Numbered by date and record id, 24
  disposition rows and 8 adverse events moved at some snapshot; by date and kind of event, 3
  disposition rows still moved; numbered by entry date first, none moved. The tests compare the
  study's two snapshots on every run.
- At demo-301's two published snapshots, the old adverse event ordering (start date, then event
  id) moves no event, and the old disposition ordering (date, then record id) moves one row. So
  for adverse events the entry date ordering is a safeguard there rather than a fix: it keeps
  numbers fixed at snapshots the study may add later.

## SWAP at sim.data 0.4.0

sim.data 0.4.0 will add the true end dates and the reported term. Each place that works around
them today has a `SWAP at sim.data 0.4.0:` comment in its SQL.

1. End of study. Today: `Raw_SUBJ.enrolldt + Raw_SUBJ.timeonstudy`, for participants with a
   `Raw_STUDCOMP` row (timeonstudy stops at the end of study). Becomes `Raw_STUDCOMP.study_end_dt`.
   Used in SDTM_DM RFENDTC and RFPENDTC, and SDTM_DS's end of study DSSTDTC.
2. End of treatment. Today: `Raw_SDRGCOMP.phase`, the day the treatment phase ended. Becomes
   `Raw_SDRGCOMP.treatment_end_dt`. `Raw_SUBJ.drv_treatment_discontinuation_dt` holds the same
   date for a participant who stopped early (all 77 at demo-301's 2024-12-31 snapshot), but none
   for one who completed treatment, so it cannot replace `phase` for everyone. Used in SDTM_DM RFXENDTC, SDTM_DS's end of treatment DSSTDTC
   and SDTM_EX EXENDTC.
3. Reported term. Today: the coded preferred term `Raw_AE.mdrpt_nsv`. Becomes `Raw_AE.aeterm`.
   Used in SDTM_AE AETERM.
