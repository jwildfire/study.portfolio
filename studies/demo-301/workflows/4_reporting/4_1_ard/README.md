# 4.1 ARD

Analysis results datasets: summary tables made from the ADaM datasets and nothing else. Each
file is one workr workflow with one `RunSQL` step (see `portfolio/steps.R`). Nothing here makes
data.

## ARD_AE_COUNTS: adverse event counts by site

One row per site with at least one enrolled participant (`ADaM_ADSL.ENRLFL` is `Y`). A site
where no enrolled participant has had an adverse event is kept, with zero counts: the table
starts from the enrolled participants and joins their adverse events to them, never the other
way round. In demo-301 that is 8 sites at 2024-06-30 and 2 at 2024-12-31, out of 150.

| Column | From |
|---|---|
| SITEID | ADaM_ADSL |
| ENROLLED | the number of enrolled participants at the site |
| PARTICIPANTS_WITH_AE | of those, the number with at least one ADaM_ADAE row |
| AE_COUNT | ADaM_ADAE rows of the site's enrolled participants |
| SERIOUS_AE_COUNT | of those, the rows with AESER `Y` |
| TREATMENT_EMERGENT_AE_COUNT | of those, the rows with TRTEMFL `Y` |
| DAYS_ON_STUDY | the sum of ADaM_ADSL.STUDYDUR over the site's enrolled participants |

Wide, not long. The table is one row per site with one column per count, because each row is
then the input of a per-site rate: AE_COUNT and DAYS_ON_STUDY are the numerator and denominator
of the adverse event rate in `../4_2_metrics`, and the tests check that they equal its
`Analysis_kri0001_Input` summed by site. A long table (one row per site and statistic) would
suit many statistics of differing types; with a handful of integer counts it would only need
pivoting back before use.

DAYS_ON_STUDY runs from enrollment, not first dose, and counts every enrolled participant,
dosed or not. In demo-301, 47 enrolled participants were never dosed at each snapshot; they have
6 adverse events between them, none treatment emergent. So TREATMENT_EMERGENT_AE_COUNT divided
by DAYS_ON_STUDY would mix two populations: events counted from first dose over days counted
from enrollment, including people who were never dosed. A treatment emergent rate needs days on
treatment (ADaM_ADSL.TRTDUR over the dosed) as its denominator.

No arm column: the counts are for all arms together, so the table is the same whether
treatment codes are held or not.

Left out: counts by arm, by system organ class or by toxicity grade, and rates.
