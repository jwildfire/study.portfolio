# 4.2 Metrics

gsm's adverse event rate (KRI 0001), computed from the ADaM datasets. It runs gsm.core's own
functions; nothing here reimplements gsm's statistics, and nothing here makes data.

## Where it comes from

`kri0001.yaml` is a copy of gsm.kri's `inst/workflow/2_metrics/kri0001.yaml` (gsm.kri 1.7.0,
Gilead Sciences, Apache License 2.0), changed only to read ADaM in place of gsm.mapping's
mapped tables. NOTICE lists the changes and SOURCE.json the exact source. The unmodified file is
kept in `tests/fixtures/gsm.kri/`.

| gsm's own route | This route |
|---|---|
| Mapped_SUBJ: `Raw_SUBJ` rows with `enrollyn` `Y` (gsm.mapping's SUBJ mapping) | Enrolled_ADSL: `ADaM_ADSL` rows with `ENRLFL` `Y` |
| Mapped_AE: `Raw_AE`, every row (gsm.mapping's AE mapping) | `ADaM_ADAE` |
| subjid, invid, timeonstudy | SUBJID, SITEID, STUDYDUR |

The steps are gsm.core's `ParseThreshold`, `Input_Rate`, `Transform_Rate`,
`Analyze_NormalApprox`, `Flag` and `Summarize`, with gsm.kri's thresholds (-2, -1, 2, 3), flags,
weights and accrual threshold (30 days on study) unchanged. The tests run both routes on the
same raw tables and check that numerator, denominator, metric, score and flag are identical for
every site at every snapshot, with no tolerance.

## Tables and their names

Every table name here is `<Type>_<ID>`, from the workflow's meta, as in every layer.

- `kri0001.yaml` (Type `Analysis`, ID `kri0001`) ends, as in gsm.kri, with a list of five tables,
  `Analysis_kri0001`. A list is not a table, so it is not written; run_study notes that when not
  quiet.
- Five small workflows, `kri0001_<Part>.yaml` (Type `Analysis`, ID `kri0001_<Part>`,
  `Priority: 1` so they run after it), each take one table out of that list unchanged, with
  base R's `getElement`, and are written:

| Table | Rows | Columns |
|---|---|---|
| Analysis_kri0001_Input | one per enrolled participant | SubjectID, GroupID, GroupLevel, Numerator, Denominator, Metric |
| Analysis_kri0001_Transformed | one per site with days on study | GroupID, GroupLevel, Numerator, Denominator, Metric |
| Analysis_kri0001_Analyzed | one per site | the above, with OverallMetric, Factor and Score |
| Analysis_kri0001_Flagged | one per site | the above, with Flag, Weight and WeightMax |
| Analysis_kri0001_Summary | one per site | GroupID, GroupLevel, Numerator, Denominator, Metric, Score, Flag |

GroupID is the site id (SITEID) and GroupLevel is `Site`. As in gsm, a site with fewer than 30
days on study in all (the accrual threshold) is scored in Analyzed, but has its score, flag and
weight emptied in Flagged and Summary. In
demo-301 that is 2 sites at 2024-06-30 and 1 at 2024-12-31. The names keep gsm's own part names
after the metric's id, so they cannot collide with another metric's (`Analysis_kri0002_...`) or
with gsm's unprefixed `Analysis_Input` and the like. No table carries an arm.

`4_3_results` is listed as a layer but has no workflows yet.
