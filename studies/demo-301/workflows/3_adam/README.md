# 3 ADaM

Two ADaM datasets, made from the SDTM domains (and `Raw_SUBJ` where SDTM has no place for a
value). Each file is one workr workflow with one `RunSQL` step (see `portfolio/steps.R`).
ADAE has `Priority: 1` so it runs after ADSL, which it reads. Nothing here makes data.

## ADaM_ADSL: subject level

One row per screened participant, as in SDTM_DM, with flags to pick the enrolled, randomized
and dosed.

| Column | From |
|---|---|
| STUDYID, USUBJID, SUBJID, SITEID, COUNTRY, AGE, AGEU, SEX, RACE | SDTM_DM |
| ARM, TRT01P | SDTM_DM.ARM: `Blinded` when treatment codes are held |
| ENRLFL | `Y` when `Raw_SUBJ.enrollyn` is `Y`, else `N` |
| RANDFL | `Y` when SDTM_DS has a `RANDOMIZED` row, else `N` |
| SAFFL | `Y` when dosed (SDTM_DM.RFXSTDTC is set), else `N` |
| ENRLDT | `Raw_SUBJ.enrolldt` |
| RANDDT | SDTM_DS `RANDOMIZED` DSSTDTC |
| TRTSDT, TRTEDT | SDTM_DM RFXSTDTC, RFXENDTC (TRTEDT is `Raw_SDRGCOMP.treatment_end_dt`) |
| EOSDT | SDTM_DM RFPENDTC (`Raw_STUDCOMP.study_end_dt`) |
| EOSSTT, DCSREAS | `COMPLETED`, `DISCONTINUED` (with SDTM_DS's end of study DSDECOD as the reason) or `ONGOING`; empty for screen failures |
| EOTSTT, DCTREAS | the same for treatment, from SDTM_DS's end of treatment row; empty for the undosed |
| DTHFL, DTHDT | SDTM_DM DTHFL, DTHDTC |
| STUDYDUR | days on study: EOSDT minus ENRLDT; for a participant still on study, `Raw_SUBJ.timeonstudy` |
| TRTDUR | days on treatment: TRTEDT minus TRTSDT; still on treatment, `Raw_SUBJ.timeontreatment` |

A participant can be dosed before the randomization row arrives: two were at demo-301's
2024-06-30 snapshot. They read SAFFL `Y`, RANDFL `N` and no ARM, with SDTM_DM's ARMNRS
`NOT ASSIGNED` where the standard would say `UNPLANNED TREATMENT` (see the SDTM folder's
README.md).

STUDYDUR and TRTDUR are end minus start, in days, with no day added, so they can be checked
against sim.data's own `timeonstudy` and `timeontreatment`. For a participant still on study, no
raw table holds the snapshot date, so the value is taken as it stands. The tests check that
STUDYDUR equals `timeonstudy` for every enrolled participant. Where the study has ended, the end
of study date comes from `Raw_STUDCOMP.study_end_dt` and `timeonstudy` from `Raw_SUBJ`, so that
is a check that two raw columns agree; the tests also check EOSDT against the death dates in
`Raw_Death` and the withdrawal dates in `Raw_Consents`, which are recorded separately.

Left out: TRT01A and TRT01AN (no actual treatment is recorded), TRT01PN, AGEGR1, ITTFL and
PPROTFL (no analysis set rules are defined yet), BRTHDT, LSTALVDT, DTHCAUS.

## ADaM_ADAE: adverse events

One row per SDTM_AE row of an enrolled participant (in demo-301 every participant with an adverse
event is enrolled). The key is USUBJID and AESPID. AESEQ is SDTM_AE's, unchanged, so an event
keeps its number at every later snapshot here too.

| Column | From |
|---|---|
| STUDYID, USUBJID, AESEQ, AESPID, AETERM, AEDECOD, AEBODSYS, AESER, AEREL, AETOXGR, AEOUT, AESDTH, AEENRF | SDTM_AE (AETERM is the reported term, AEDECOD the coded term) |
| SUBJID, SITEID, ARM, TRT01P, SAFFL, TRTSDT, TRTEDT | ADaM_ADSL |
| ASTDT, AENDT | SDTM_AE AESTDTC, AEENDTC |
| ASTDY, AENDY | study day from TRTSDT: day 1 is the first dose, and there is no day 0 |
| TRTEMFL | `Y` when the event starts on or after the first dose. No window after the last dose is applied |

Left out: TRTA and TRTAN (no actual treatment), ADURN, the first occurrence flags (AOCCFL and
the like), and a treatment emergent window.

## End dates and reported terms

ADSL and ADAE take their end dates and terms from SDTM, with no change of their own (see the
SDTM folder's README.md):

1. End of study: EOSDT and STUDYDUR, from SDTM_DM RFPENDTC (`Raw_STUDCOMP.study_end_dt`).
2. End of treatment: TRTEDT and TRTDUR in ADSL, TRTEDT in ADAE, from SDTM_DM RFXENDTC
   (`Raw_SDRGCOMP.treatment_end_dt`).
3. Reported term: ADAE AETERM, from SDTM_AE AETERM (`Raw_AE.aeterm`).
