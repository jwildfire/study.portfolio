# One full run of demo-301 (demo_run() is in helper-run.R), compared with its committed lock, then built.

test_that("a fresh run of demo-301 gives its committed lock.json, byte for byte", {
  skip_without_sim_data()
  r <- demo_run()
  message(sprintf("demo-301 run: %.1f s", r$seconds))
  expect_true(r$matches_committed_lock)
  expect_identical(read_bytes(file.path(r$path, "lock.json")),
                   read_bytes(file.path(repo_root, "studies", "demo-301", "lock.json")))
  expect_length(r$lock$tables, 50)
})

test_that("demo-301's run shows Blinded in place of every arm", {
  skip_without_sim_data()
  r <- demo_run()
  for (d in c("2024-06-30", "2024-12-31")) {
    f <- file.path(r$path, "snapshots", d, "1_raw", "Raw_Randomization.csv")
    expect_equal(unique(utils::read.csv(f)$arm), "Blinded")
  }
  for (f in files_under(r$path)) {
    expect_false(grepl("Arm A|Arm B", file_text(f)), info = basename(f))
  }
})

test_that("building sim-study publishes demo-301's run", {
  skip_without_sim_data()
  r <- demo_run()
  out <- local_temp("build-")
  suppressMessages(build_portfolio("sim-study", out = out, runs = r$out))
  sdir <- file.path(out, "sim-study", "studies", "demo-301")
  idx <- jsonlite::read_json(file.path(sdir, "index.json"))
  expect_equal(idx$format, "study.portfolio/index/1")
  expect_equal(idx$study_id, "demo-301")
  expect_equal(idx$name, "DEMO-301 — Safety Review")
  expect_equal(vapply(idx$snapshots, `[[`, "", "date"), c("2024-06-30", "2024-12-31"))
  n <- 0
  for (s in idx$snapshots) {
    expect_equal(vapply(s$folders, `[[`, "", "id"), c("raw", "sdtm", "adam", "ard", "metrics"))
    expect_equal(vapply(s$folders, `[[`, "", "label"), c("1 Raw", "2.1 SDTM", "3 ADaM", "4.1 ARD", "4.2 Metrics"))
    expect_equal(vapply(s$folders[[2]]$tables, `[[`, "", "id"), c("SDTM_AE", "SDTM_DM", "SDTM_DS", "SDTM_EX"))
    expect_equal(vapply(s$folders[[3]]$tables, `[[`, "", "id"), c("ADaM_ADAE", "ADaM_ADSL"))
    expect_equal(vapply(s$folders[[4]]$tables, `[[`, "", "id"), "ARD_AE_COUNTS")
    expect_equal(vapply(s$folders[[5]]$tables, `[[`, "", "id"), sort(KRI_TABLES))
    for (fo in s$folders) {
      for (t in fo$tables) {
        f <- file.path(sdir, "snapshots", s$date, fo$path, t$file)
        expect_equal(t$file, paste0(t$id, ".csv"))
        expect_null(t$source_id)
        expect_false(identical(t$label, t$id), info = t$id)
        expect_equal(t$sha256, sha256_file(f))
        expect_equal(t$bytes, file.size(f))
        expect_equal(unlist(t$columns), strsplit(readLines(f, n = 1), ",")[[1]])
        n <- n + 1
      }
    }
  }
  expect_equal(n, 50 + 2 * 12)
  # Table ids are unique across each whole snapshot, all folders together.
  for (s in idx$snapshots) {
    ids <- unlist(lapply(s$folders, function(fo) vapply(fo$tables, `[[`, "", "id")))
    expect_false(anyDuplicated(ids) > 0, info = s$date)
    expect_gt(length(ids), 30)
  }
  # The rows match the lock's.
  lock <- jsonlite::read_json(file.path(repo_root, "studies", "demo-301", "lock.json"))
  rows <- stats::setNames(vapply(lock$tables, `[[`, 0, "rows"),
                          paste(vapply(lock$tables, `[[`, "", "snapshot"), vapply(lock$tables, `[[`, "", "table")))
  for (s in idx$snapshots) for (t in s$folders[[1]]$tables) expect_equal(t$rows, rows[[paste(s$date, t$id)]])
  pj <- jsonlite::read_json(file.path(out, "sim-study", "portfolio.json"))
  expect_true(pj$studies[[1]]$run$published)
  expect_equal(unlist(pj$studies[[1]]$run$snapshots), c("2024-06-30", "2024-12-31"))
})

test_that("a portfolio built with no run says so", {
  out <- local_temp("build-")
  suppressMessages(build_portfolio("sim-study", out = out, runs = local_temp("no-runs-")))
  pj <- jsonlite::read_json(file.path(out, "sim-study", "portfolio.json"))
  expect_false(pj$studies[[1]]$run$published)
  expect_length(pj$studies[[1]]$run$snapshots, 0)
  expect_false(file.exists(file.path(out, "sim-study", "studies", "demo-301", "index.json")))
})

# demo-301's SDTM and ADaM tables, checked against the raw tables they came
# from, at both snapshots of the one cached run.

SDTM <- file.path("2_standard", "2_1_sdtm")
ADAM <- "3_adam"
ARD <- file.path("4_reporting", "4_1_ard")
METRICS <- file.path("4_reporting", "4_2_metrics")
DEMO_DATES <- c("2024-06-30", "2024-12-31")
days <- function(a, b) as.integer(as.Date(a) - as.Date(b))

test_that("demo-301's run writes the twelve SDTM, ADaM, ARD and metric tables at each snapshot, with checksums in run.json", {
  skip_without_sim_data()
  r <- demo_run()
  run <- jsonlite::read_json(file.path(r$path, "run.json"))
  for (d in DEMO_DATES) {
    got <- Filter(function(t) t$snapshot == d && t$folder != "1_raw", run$tables)
    expect_equal(sort(paste(vapply(got, `[[`, "", "folder"), vapply(got, `[[`, "", "table"))),
                 sort(c(paste(SDTM, c("SDTM_AE", "SDTM_DM", "SDTM_DS", "SDTM_EX")),
                        paste(ADAM, c("ADaM_ADAE", "ADaM_ADSL")),
                        paste(ARD, "ARD_AE_COUNTS"), paste(METRICS, KRI_TABLES))))
  }
  for (t in run$tables) {
    f <- file.path(r$path, "snapshots", t$snapshot, t$folder, t$file)
    expect_equal(t$sha256, sha256_file(f), info = t$table)
  }
})

test_that("SDTM DM has exactly one row per screened participant (one per Raw_SUBJ row)", {
  skip_without_sim_data()
  r <- demo_run()
  for (d in DEMO_DATES) {
    dm <- read_written(r$path, d, SDTM, "SDTM_DM")
    subj <- read_written(r$path, d, "1_raw", "Raw_SUBJ")
    ie <- read_written(r$path, d, "1_raw", "Raw_IE")
    expect_equal(nrow(dm), nrow(subj), info = d)
    expect_false(anyDuplicated(dm$USUBJID) > 0)
    expect_setequal(dm$SUBJID, subj$subjid)
    # Every screened participant has inclusion and exclusion answers, and no one else does.
    expect_setequal(dm$SUBJID, unique(ie$subjid))
    expect_equal(dm$USUBJID, paste0(dm$STUDYID, "-", dm$SUBJID))
    expect_equal(sum(dm$ARMNRS %in% "SCREEN FAILURE"), sum(subj$enrollyn == "N"))
  }
})

test_that("ADSL days on study equal Raw_SUBJ timeonstudy for every enrolled participant", {
  skip_without_sim_data()
  r <- demo_run()
  for (d in DEMO_DATES) {
    adsl <- read_written(r$path, d, ADAM, "ADaM_ADSL")
    subj <- read_written(r$path, d, "1_raw", "Raw_SUBJ")
    m <- merge(adsl, subj, by.x = "SUBJID", by.y = "subjid")
    expect_equal(nrow(m), nrow(subj))
    en <- m$enrollyn == "Y"
    expect_equal(sum(adsl$ENRLFL == "Y"), sum(en))
    expect_equal(m$STUDYDUR[en], m$timeonstudy[en], info = d)
    expect_true(all(is.na(m$STUDYDUR[!en])))
    # Where the study has ended, the days are a date difference, not a copy.
    ended <- en & !is.na(m$EOSDT)
    expect_equal(days(m$EOSDT[ended], m$ENRLDT[ended]), as.integer(m$timeonstudy[ended]))
    dosed <- !is.na(m$TRTSDT)
    expect_equal(m$TRTDUR[dosed], m$timeontreatment[dosed])
  }
})

test_that("the derived end of study agrees with the death and withdrawal dates sim.data records", {
  skip_without_sim_data()
  r <- demo_run()
  for (d in DEMO_DATES) {
    adsl <- read_written(r$path, d, ADAM, "ADaM_ADSL")
    death <- read_written(r$path, d, "1_raw", "Raw_Death")
    cons <- read_written(r$path, d, "1_raw", "Raw_Consents")
    md <- merge(adsl, death, by.x = "SUBJID", by.y = "subjid")
    expect_gt(nrow(md), 0)
    expect_equal(md$EOSDT, md$death_dt, info = d)
    expect_equal(md$DTHDT, md$death_dt)
    mc <- merge(adsl, cons, by.x = "SUBJID", by.y = "subjid")
    expect_gt(nrow(mc), 0)
    expect_equal(mc$EOSDT, mc$cons_dt, info = d)
    expect_true(all(mc$DCSREAS == "WITHDRAWAL BY SUBJECT"))
  }
})

test_that("ADAE has exactly the Raw_AE rows of enrolled participants, by key", {
  skip_without_sim_data()
  r <- demo_run()
  for (d in DEMO_DATES) {
    adae <- read_written(r$path, d, ADAM, "ADaM_ADAE")
    ae <- read_written(r$path, d, "1_raw", "Raw_AE")
    subj <- read_written(r$path, d, "1_raw", "Raw_SUBJ")
    ae <- ae[ae$subjid %in% subj$subjid[subj$enrollyn == "Y"], ]
    expect_equal(nrow(adae), nrow(ae), info = d)
    expect_setequal(paste(adae$USUBJID, adae$AESPID), paste0(ae$studyid, "-", ae$subjid, " ", ae$event_id))
    expect_false(anyDuplicated(paste(adae$USUBJID, adae$AESPID)) > 0)
    sdtm <- read_written(r$path, d, SDTM, "SDTM_AE")
    expect_equal(nrow(sdtm), nrow(read_written(r$path, d, "1_raw", "Raw_AE")))
    # Treatment emergent means on or after the first dose.
    te <- adae$TRTEMFL %in% "Y"
    expect_true(all(as.Date(adae$ASTDT[te]) >= as.Date(adae$TRTSDT[te])))
    expect_true(all(is.na(adae$TRTSDT[!te]) | as.Date(adae$ASTDT[!te]) < as.Date(adae$TRTSDT[!te])))
  }
})

test_that("ADAE study days, worked out again from the written file, have no day 0", {
  skip_without_sim_data()
  r <- demo_run()
  study_day <- function(x, from) {
    n <- as.integer(as.Date(x) - as.Date(from))
    ifelse(is.na(n), NA_integer_, ifelse(n >= 0, n + 1L, n))
  }
  for (d in DEMO_DATES) {
    adae <- read_written(r$path, d, ADAM, "ADaM_ADAE")
    for (p in list(c("ASTDY", "ASTDT"), c("AENDY", "AENDT"))) {
      got <- as.integer(adae[[p[[1]]]])
      want <- study_day(adae[[p[[2]]]], adae$TRTSDT)
      expect_identical(got, want, info = paste(d, p[[1]]))
      expect_false(any(got %in% 0L), info = paste(d, p[[1]]))
    }
    # Events that start on the day of first dose are day 1, the case that
    # tells "plus one" from "no day 0". demo-301 has no event before first
    # dose for a dosed participant, so the negative side is not exercised here.
    s <- as.integer(adae$ASTDY)
    expect_gt(sum(s %in% 1L), 0)
    expect_true(all(is.na(s) == (is.na(adae$TRTSDT) | is.na(adae$ASTDT))))
  }
})

test_that("EX has one row per dosed participant, and its span is Raw_SUBJ timeontreatment", {
  skip_without_sim_data()
  r <- demo_run()
  for (d in DEMO_DATES) {
    ex <- read_written(r$path, d, SDTM, "SDTM_EX")
    subj <- read_written(r$path, d, "1_raw", "Raw_SUBJ")
    dosed <- subj[!is.na(subj$firstdosedate), ]
    expect_equal(nrow(ex), nrow(dosed), info = d)
    expect_setequal(ex$USUBJID, paste0(dosed$studyid, "-", dosed$subjid))
    m <- merge(ex, transform(dosed, USUBJID = paste0(studyid, "-", subjid)), by = "USUBJID")
    ended <- !is.na(m$EXENDTC)
    expect_equal(sum(ended), nrow(read_written(r$path, d, "1_raw", "Raw_SDRGCOMP")))
    expect_equal(days(m$EXENDTC[ended], m$EXSTDTC[ended]), as.integer(m$timeontreatment[ended]))
  }
})

test_that("DS has one end of study row per Raw_STUDCOMP row and one end of treatment row per Raw_SDRGCOMP row", {
  skip_without_sim_data()
  r <- demo_run()
  for (d in DEMO_DATES) {
    ds <- read_written(r$path, d, SDTM, "SDTM_DS")
    raw <- function(t) read_written(r$path, d, "1_raw", t)
    eos <- ds[ds$DSSCAT %in% "STUDY PARTICIPATION" & !ds$DSDECOD %in% "SCREEN FAILURE", ]
    eot <- ds[ds$DSSCAT %in% "STUDY TREATMENT", ]
    expect_equal(nrow(eos), nrow(raw("Raw_STUDCOMP")), info = d)
    expect_setequal(eos$DSSPID, raw("Raw_STUDCOMP")$event_id)
    expect_equal(nrow(eot), nrow(raw("Raw_SDRGCOMP")))
    expect_setequal(eot$DSSPID, raw("Raw_SDRGCOMP")$event_id)
    expect_equal(sum(ds$DSDECOD %in% "SCREEN FAILURE"), sum(raw("Raw_ENROLL")$enrollyn == "N"))
    expect_equal(sum(ds$DSDECOD %in% "RANDOMIZED"), nrow(raw("Raw_Randomization")))
    # No participant has two disposition events of the same kind.
    ev <- ds[ds$DSCAT == "DISPOSITION EVENT", ]
    expect_false(anyDuplicated(paste(ev$USUBJID, ev$DSSCAT)) > 0)
    expect_false(anyDuplicated(paste(ds$USUBJID, ds$DSSEQ)) > 0)
  }
})

test_that("the end dates come from Raw_STUDCOMP.study_end_dt and Raw_SDRGCOMP.treatment_end_dt", {
  skip_without_sim_data()
  r <- demo_run()
  for (d in DEMO_DATES) {
    raw <- function(t) read_written(r$path, d, "1_raw", t)
    usubjid <- function(x) paste0(x$studyid, "-", x$subjid)
    dm <- read_written(r$path, d, SDTM, "SDTM_DM")
    ds <- read_written(r$path, d, SDTM, "SDTM_DS")
    ex <- read_written(r$path, d, SDTM, "SDTM_EX")
    adsl <- read_written(r$path, d, ADAM, "ADaM_ADSL")
    adae <- read_written(r$path, d, ADAM, "ADaM_ADAE")
    sc <- raw("Raw_STUDCOMP")
    st <- raw("Raw_SDRGCOMP")
    # End of study: DM RFENDTC and RFPENDTC, ADSL EOSDT, the DS end of study row.
    eos <- sc$study_end_dt[match(dm$USUBJID, usubjid(sc))]
    expect_equal(dm$RFENDTC, eos, info = d)
    expect_equal(dm$RFPENDTC, eos, info = d)
    expect_equal(adsl$EOSDT, sc$study_end_dt[match(adsl$USUBJID, usubjid(sc))], info = d)
    dse <- ds[ds$DSSCAT %in% "STUDY PARTICIPATION" & !ds$DSDECOD %in% "SCREEN FAILURE", ]
    expect_equal(dse$DSSTDTC, sc$study_end_dt[match(dse$DSSPID, sc$event_id)], info = d)
    # End of treatment: DM RFXENDTC, EX EXENDTC, ADSL TRTEDT, ADAE TRTEDT, the DS row.
    eot <- st$treatment_end_dt[match(dm$USUBJID, usubjid(st))]
    expect_equal(dm$RFXENDTC, eot, info = d)
    expect_equal(ex$EXENDTC, st$treatment_end_dt[match(ex$USUBJID, usubjid(st))], info = d)
    expect_equal(adsl$TRTEDT, st$treatment_end_dt[match(adsl$USUBJID, usubjid(st))], info = d)
    expect_equal(adae$TRTEDT, adsl$TRTEDT[match(adae$USUBJID, adsl$USUBJID)], info = d)
    dst <- ds[ds$DSSCAT %in% "STUDY TREATMENT", ]
    expect_equal(dst$DSSTDTC, st$treatment_end_dt[match(dst$DSSPID, st$event_id)], info = d)
    # Every date is set, and none is after the snapshot date.
    expect_false(anyNA(sc$study_end_dt))
    expect_false(anyNA(st$treatment_end_dt))
    expect_true(all(as.Date(c(sc$study_end_dt, st$treatment_end_dt)) <= as.Date(d)))
  }
})

test_that("AETERM is the reported term and AEDECOD the coded term", {
  skip_without_sim_data()
  r <- demo_run()
  # Rows whose reported term differs from the coded term, at each snapshot.
  differs <- c("2024-06-30" = 504L, "2024-12-31" = 1489L)
  for (d in DEMO_DATES) {
    ae <- read_written(r$path, d, SDTM, "SDTM_AE")
    raw <- read_written(r$path, d, "1_raw", "Raw_AE")
    raw <- raw[match(ae$AESPID, raw$event_id), ]
    expect_equal(ae$AETERM, raw$aeterm, info = d)
    expect_equal(ae$AEDECOD, raw$mdrpt_nsv, info = d)
    expect_false(anyNA(ae$AETERM))
    expect_equal(sum(ae$AETERM != ae$AEDECOD), differs[[d]], info = d)
    adae <- read_written(r$path, d, ADAM, "ADaM_ADAE")
    expect_equal(adae$AETERM, ae$AETERM[match(paste(adae$USUBJID, adae$AESPID), paste(ae$USUBJID, ae$AESPID))])
  }
})

test_that("from one snapshot to the next an event's toxicity grade may rise but never falls", {
  skip_without_sim_data()
  r <- demo_run()
  for (t in list(c(SDTM, "SDTM_AE"), c(ADAM, "ADaM_ADAE"))) {
    a <- read_written(r$path, DEMO_DATES[[1]], t[[1]], t[[2]])
    b <- read_written(r$path, DEMO_DATES[[2]], t[[1]], t[[2]])
    m <- match(a$AESPID, b$AESPID)
    expect_false(anyNA(m))
    change <- as.integer(b$AETOXGR[m]) - as.integer(a$AETOXGR)
    expect_false(anyNA(change))
    expect_equal(sum(change < 0), 0, info = t[[2]])
    # At these two snapshots one event's grade rises, and the others stay.
    expect_equal(sum(change > 0), 1, info = t[[2]])
    # The reported and coded terms of an event do not change.
    expect_identical(b$AETERM[m], a$AETERM, info = t[[2]])
    expect_identical(b$AEDECOD[m], a$AEDECOD, info = t[[2]])
  }
})

test_that("with codes held, every arm in SDTM and ADaM reads Blinded", {
  skip_without_sim_data()
  r <- demo_run()
  for (d in DEMO_DATES) {
    rand <- read_written(r$path, d, "1_raw", "Raw_Randomization")
    dm <- read_written(r$path, d, SDTM, "SDTM_DM")
    adsl <- read_written(r$path, d, ADAM, "ADaM_ADSL")
    adae <- read_written(r$path, d, ADAM, "ADaM_ADAE")
    expect_equal(sum(dm$ARM %in% "Blinded"), nrow(rand))
    for (v in list(dm$ARM, adsl$ARM, adsl$TRT01P, adae$ARM, adae$TRT01P)) {
      expect_equal(unique(v[!is.na(v)]), "Blinded")
    }
    # The ARD and metric tables carry no arm at all.
    for (t in names(r$tables[[d]])) {
      if (startsWith(t, "ARD_") || startsWith(t, "Analysis_")) {
        expect_false(any(c("ARM", "TRT01P", "ACTARM", "arm") %in% names(r$tables[[d]][[t]])), info = t)
      }
    }
  }
})

test_that("every DS and AE record keeps its sequence number from one snapshot to the next", {
  skip_without_sim_data()
  r <- demo_run()
  for (tab in list(c("SDTM_DS", "DSSPID", "DSSEQ"), c("SDTM_AE", "AESPID", "AESEQ"),
                   c("ADaM_ADAE", "AESPID", "AESEQ"))) {
    folder <- if (startsWith(tab[[1]], "ADaM")) ADAM else SDTM
    a <- read_written(r$path, DEMO_DATES[[1]], folder, tab[[1]])
    b <- read_written(r$path, DEMO_DATES[[2]], folder, tab[[1]])
    expect_gt(nrow(a), 0)
    expect_gt(nrow(b), nrow(a))
    # The raw record id is unique, so it can be the key.
    expect_false(anyDuplicated(a[[tab[[2]]]]) > 0)
    expect_identical(seq_moved(a, b, tab[[2]], tab[[3]]), character(), info = tab[[1]])
    # And each number is used once per participant, at each snapshot.
    for (x in list(a, b)) {
      expect_false(anyDuplicated(paste(x$USUBJID, x[[tab[[3]]]])) > 0, info = tab[[1]])
      expect_true(all(as.integer(x[[tab[[3]]]]) >= 1))
    }
  }
})

test_that("the sequence number check catches numbering by date, which moves one DS row", {
  skip_without_sim_data()
  r <- demo_run()
  sql <- workflow_sql(file.path(repo_root, "studies", "demo-301", "workflows", "2_standard", "2_1_sdtm", "DS.yaml"))
  # The ordering DS used before sequence numbers were made stable.
  by_date <- sub("ORDER BY entry_dt, DSSTDTC, kind_order, DSSPID", "ORDER BY DSSTDTC, DSSPID", sql, fixed = TRUE)
  expect_false(identical(by_date, sql))
  raw <- lapply(DEMO_DATES, function(d) {
    read_raw_tables(r$path, d, c("Raw_ENROLL", "Raw_Randomization", "Raw_SDRGCOMP", "Raw_STUDCOMP", "Raw_SUBJ"))
  })
  old <- lapply(raw, RunSQL, strQuery = by_date)
  new <- lapply(raw, RunSQL, strQuery = sql)
  # The new SQL on the tables read back gives what the run wrote.
  for (i in seq_along(DEMO_DATES)) {
    expect_equal(as.character(new[[i]]$DSSEQ), read_written(r$path, DEMO_DATES[[i]], SDTM, "SDTM_DS")$DSSEQ)
  }
  # Exactly one row, as the SDTM README says.
  moved <- seq_moved(old[[1]], old[[2]], "DSSPID", "DSSEQ")
  expect_length(moved, 1)
  expect_identical(seq_moved(new[[1]], new[[2]], "DSSPID", "DSSEQ"), character())
})

test_that("numbering adverse events by start date moves none at these two snapshots", {
  skip_without_sim_data()
  r <- demo_run()
  sql <- workflow_sql(file.path(repo_root, "studies", "demo-301", "workflows", "2_standard", "2_1_sdtm", "AE.yaml"))
  # The ordering AE used before sequence numbers were made stable.
  by_start <- sub("ORDER BY a.entered_dt, a.aest_dt, a.event_id", "ORDER BY a.aest_dt, a.event_id", sql, fixed = TRUE)
  expect_false(identical(by_start, sql))
  raw <- lapply(DEMO_DATES, function(d) read_raw_tables(r$path, d, "Raw_AE"))
  old <- lapply(raw, RunSQL, strQuery = by_start)
  new <- lapply(raw, RunSQL, strQuery = sql)
  for (i in seq_along(DEMO_DATES)) {
    expect_equal(as.character(new[[i]]$AESEQ), read_written(r$path, DEMO_DATES[[i]], SDTM, "SDTM_AE")$AESEQ)
  }
  # None, as the SDTM README says: here the entry date ordering is a safeguard.
  expect_identical(seq_moved(old[[1]], old[[2]], "AESPID", "AESEQ"), character())
  expect_identical(seq_moved(new[[1]], new[[2]], "AESPID", "AESEQ"), character())
})
