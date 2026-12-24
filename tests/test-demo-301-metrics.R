# demo-301's adverse event counts (4.1 ARD) and gsm's adverse event rate,
# KRI 0001 (4.2 Metrics), checked against gsm's own route from the raw tables:
# Raw -> gsm.mapping's AE and SUBJ mappings -> gsm.kri's kri0001.yaml as
# published -> gsm.core.

KRI_FIXTURE <- file.path(repo_root, "tests", "fixtures", "gsm.kri")
KRI_UPSTREAM_SHA256 <- "a25e831f1c81283e8c0d54922dcdb2beb4a019e1bdb469dbc730f71368a1a33d"
KRI_FIELDS <- c("Numerator", "Denominator", "Metric", "Score", "Flag")

skip_without_gsm <- function() {
  skip_if_not_installed("gsm.core")
  skip_if_not_installed("gsm.mapping")
}

# gsm's own route. The published kri0001.yaml calls Analyze_NormalApprox with
# no package prefix, so gsm.core is attached while it runs, as gsm expects.
gsm_route <- function(raw) {
  if (!"package:gsm.core" %in% search()) {
    suppressPackageStartupMessages(library(gsm.core))
    on.exit(detach("package:gsm.core"), add = TRUE)
  }
  maps <- workr::MakeWorkflowList(strNames = c("AE", "SUBJ"), strPath = "workflow/1_mappings",
                                  strPackage = "gsm.mapping")
  maps <- maps[c("AE", "SUBJ")]
  mapped <- suppressMessages(workr::RunWorkflows(maps, raw[c("Raw_AE", "Raw_SUBJ")]))
  kri <- workr::MakeWorkflowList(strPath = KRI_FIXTURE, strPackage = NULL)
  res <- suppressMessages(workr::RunWorkflows(kri, mapped))
  res$Analysis_kri0001
}

# The raw tables of one snapshot of a run, as they were in memory.
raw_of <- function(tables) tables[startsWith(names(tables), "Raw_")]

# Compares two routes' site summaries. Returns one row per site that differs:
# missing from one side, or any of numerator, denominator, metric, score and
# flag not exactly equal. No tolerance.
kri_mismatches <- function(adam, gsm) {
  a <- as.data.frame(adam)[c("GroupID", KRI_FIELDS)]
  g <- as.data.frame(gsm)[c("GroupID", KRI_FIELDS)]
  m <- merge(a, g, by = "GroupID", all = TRUE, suffixes = c(".adam", ".gsm"))
  differs <- rep(FALSE, nrow(m))
  for (f in KRI_FIELDS) {
    x <- m[[paste0(f, ".adam")]]
    y <- m[[paste0(f, ".gsm")]]
    same <- (is.na(x) & is.na(y)) | (!is.na(x) & !is.na(y) & x == y)
    same[is.na(same)] <- FALSE
    differs <- differs | !same
  }
  # A site missing from one side has NA in every field there.
  missing <- !(m$GroupID %in% a$GroupID) | !(m$GroupID %in% g$GroupID)
  m[differs | missing, , drop = FALSE]
}

# Compares the ARD's per-site counts with the metric's input summed by site.
ard_mismatches <- function(ard, input) {
  agg <- stats::aggregate(cbind(Numerator, Denominator) ~ GroupID, data = as.data.frame(input), FUN = sum)
  m <- merge(ard[c("SITEID", "AE_COUNT", "DAYS_ON_STUDY")], agg, by.x = "SITEID", by.y = "GroupID", all = TRUE)
  bad <- is.na(m$AE_COUNT) | is.na(m$Numerator) | m$AE_COUNT != m$Numerator | m$DAYS_ON_STUDY != m$Denominator
  m[bad, , drop = FALSE]
}

test_that("the modified kri0001.yaml has the sha256 recorded in its SOURCE.json", {
  meta_dir <- file.path(repo_root, "studies", "demo-301", "workflows", "4_reporting", "4_2_metrics")
  meta <- jsonlite::read_json(file.path(meta_dir, "SOURCE.json"))
  expect_true(meta$modified)
  expect_equal(sha256_file(file.path(meta_dir, "kri0001.yaml")), meta$files[["kri0001.yaml"]])
  # And the unmodified fixture has the upstream sha256 that SOURCE.json records.
  expect_equal(sha256_file(file.path(KRI_FIXTURE, "kri0001.yaml")), meta$upstream_files[["kri0001.yaml"]])
})

test_that("the test copy of gsm.kri's kri0001.yaml is byte for byte the published file", {
  f <- file.path(KRI_FIXTURE, "kri0001.yaml")
  expect_equal(sha256_file(f), KRI_UPSTREAM_SHA256)
  src <- jsonlite::read_json(file.path(KRI_FIXTURE, "SOURCE.json"))
  expect_equal(src$files[["kri0001.yaml"]], KRI_UPSTREAM_SHA256)
  meta <- jsonlite::read_json(file.path(repo_root, "studies", "demo-301", "workflows", "4_reporting",
                                        "4_2_metrics", "SOURCE.json"))
  expect_equal(meta$upstream_files[["kri0001.yaml"]], KRI_UPSTREAM_SHA256)
  expect_equal(meta$commit, src$commit)
})

# What this test does and does not show. Both routes make the same gsm.core
# calls, so it is not a second check of gsm's method. It catches lost or
# doubled event rows, a wrong site column, a wrong enrolled filter or a wrong
# mapping. The denominators come from different columns for a participant
# whose study has ended: gsm.mapping's SUBJ mapping reads
# Raw_SUBJ.timeonstudy, while ADaM_ADSL.STUDYDUR is Raw_STUDCOMP.study_end_dt
# minus the enrollment date. So for them the identical denominator is a real
# check that the two raw columns agree, not true by construction. For a
# participant still on study both routes read Raw_SUBJ.timeonstudy.
test_that("the ADaM route of KRI 0001 is identical to gsm's own route from raw, site by site, at both snapshots", {
  skip_without_sim_data()
  skip_without_gsm()
  r <- demo_run()
  for (d in c("2024-06-30", "2024-12-31")) {
    tb <- r$tables[[d]]
    g <- gsm_route(raw_of(tb))
    adam_sum <- tb$Analysis_kri0001_Summary
    sites <- unique(tb$ADaM_ADSL$SITEID[tb$ADaM_ADSL$ENRLFL == "Y"])
    # Enrolled participants whose days on study come from the end of study
    # date: 79 of 754 at the first snapshot, 737 of 754 at the second.
    ended <- tb$ADaM_ADSL$ENRLFL == "Y" & !is.na(tb$ADaM_ADSL$EOSDT)
    expect_equal(sum(ended), c("2024-06-30" = 79L, "2024-12-31" = 737L)[[d]], info = d)
    expect_equal(sum(tb$ADaM_ADSL$ENRLFL == "Y"), 754L, info = d)
    # Every site with an enrolled participant is compared, the zero event sites among them.
    expect_setequal(adam_sum$GroupID, sites)
    expect_gt(sum(adam_sum$Numerator == 0), 0)
    mm <- kri_mismatches(adam_sum, g$Analysis_Summary)
    message(sprintf("KRI 0001 at %s: %d sites compared, %d mismatches", d, nrow(adam_sum), nrow(mm)))
    expect_equal(nrow(mm), 0, info = d)
    # Field by field, with sites in the same order.
    a <- adam_sum[order(adam_sum$GroupID), ]
    b <- g$Analysis_Summary[order(g$Analysis_Summary$GroupID), ]
    expect_identical(a$GroupID, b$GroupID)
    expect_identical(a$Numerator, b$Numerator)
    expect_identical(a$Denominator, b$Denominator)
    expect_identical(a$Flag, b$Flag)
    expect_identical(a$Metric, b$Metric)
    expect_identical(a$Score, b$Score)
    # And every table of the metric, whole.
    for (p in c("Transformed", "Analyzed", "Flagged", "Summary")) {
      expect_identical(tb[[paste0("Analysis_kri0001_", p)]], g[[paste0("Analysis_", p)]], info = paste(d, p))
    }
    ai <- tb$Analysis_kri0001_Input
    gi <- g$Analysis_Input
    ai <- ai[order(ai$SubjectID), ]
    gi <- gi[order(gi$SubjectID), ]
    rownames(ai) <- NULL
    rownames(gi) <- NULL
    expect_identical(ai, gi, info = paste(d, "Input"))
  }
})

# ARD_AE_COUNTS counted again in R from ADaM_ADSL and ADaM_ADAE: one row per
# site with an enrolled participant, sorted by site, with the table's columns.
ard_recount <- function(adsl, adae) {
  en <- adsl[adsl$ENRLFL %in% "Y", ]
  ae <- adae[adae$USUBJID %in% en$USUBJID, ]
  sites <- sort(unique(en$SITEID), method = "radix")
  count <- function(x) as.integer(vapply(sites, function(s) sum(x == s), numeric(1)))
  data.frame(
    SITEID = sites,
    ENROLLED = count(en$SITEID),
    PARTICIPANTS_WITH_AE = as.integer(vapply(sites, function(s) length(unique(ae$USUBJID[ae$SITEID == s])),
                                             numeric(1))),
    AE_COUNT = count(ae$SITEID),
    SERIOUS_AE_COUNT = count(ae$SITEID[ae$AESER %in% "Y"]),
    TREATMENT_EMERGENT_AE_COUNT = count(ae$SITEID[ae$TRTEMFL %in% "Y"]),
    DAYS_ON_STUDY = as.integer(vapply(sites, function(s) sum(en$STUDYDUR[en$SITEID == s]), numeric(1))),
    stringsAsFactors = FALSE
  )
}

test_that("ARD_AE_COUNTS has one row per site with an enrolled participant, and its counts are the metric's input", {
  skip_without_sim_data()
  r <- demo_run()
  for (d in c("2024-06-30", "2024-12-31")) {
    tb <- r$tables[[d]]
    ard <- tb$ARD_AE_COUNTS
    adsl <- tb$ADaM_ADSL
    en <- adsl[adsl$ENRLFL == "Y", ]
    expect_equal(names(ard), c("SITEID", "ENROLLED", "PARTICIPANTS_WITH_AE", "AE_COUNT", "SERIOUS_AE_COUNT",
                               "TREATMENT_EMERGENT_AE_COUNT", "DAYS_ON_STUDY"))
    expect_false(anyDuplicated(ard$SITEID) > 0)
    expect_setequal(ard$SITEID, unique(en$SITEID))
    expect_equal(sum(ard$ENROLLED), nrow(en))
    expect_equal(sum(ard$AE_COUNT), nrow(tb$ADaM_ADAE))
    # Sites with no adverse event are kept, with zero counts.
    zero <- setdiff(unique(en$SITEID), unique(tb$ADaM_ADAE$SITEID))
    expect_gt(length(zero), 0)
    expect_true(all(ard$AE_COUNT[ard$SITEID %in% zero] == 0))
    expect_true(all(ard$PARTICIPANTS_WITH_AE <= ard$ENROLLED))
    expect_true(all(ard$SERIOUS_AE_COUNT <= ard$AE_COUNT & ard$TREATMENT_EMERGENT_AE_COUNT <= ard$AE_COUNT))
    # Every column counted again from ADaM_ADAE and ADaM_ADSL, site by site.
    expect_equal(as.data.frame(ard), ard_recount(adsl, tb$ADaM_ADAE), info = d)
    expect_equal(nrow(ard_mismatches(ard, tb$Analysis_kri0001_Input)), 0, info = d)
    # The written table is the one in memory.
    w <- read_written(r$path, d, file.path("4_reporting", "4_1_ard"), "ARD_AE_COUNTS")
    expect_equal(w$SITEID, ard$SITEID)
    expect_equal(as.integer(w$AE_COUNT), ard$AE_COUNT)
    expect_equal(as.integer(w$DAYS_ON_STUDY), ard$DAYS_ON_STUDY)
  }
})

test_that("a route that drops the sites with no adverse event is reported as a mismatch", {
  skip_without_sim_data()
  skip_without_gsm()
  r <- demo_run()
  d <- "2024-06-30"
  tb <- r$tables[[d]]
  # A copy of demo-301's layers in which both the ARD and the metric start from
  # the adverse events rather than from the enrolled participants.
  dir <- local_temp("dropped-sites-")
  demo_wf <- file.path(repo_root, "studies", "demo-301", "workflows")
  for (l in c("2_standard", "3_adam", "4_reporting")) copy_dir(file.path(demo_wf, l), file.path(dir, l))
  edit <- function(f, from, to) {
    txt <- file_text(f)
    expect_true(grepl(from, txt, fixed = TRUE))
    writeLines(sub(from, to, txt, fixed = TRUE), f, sep = "")
  }
  edit(file.path(dir, "4_reporting", "4_1_ard", "AE_COUNTS.yaml"), "LEFT JOIN ae", "JOIN ae")
  edit(file.path(dir, "4_reporting", "4_2_metrics", "kri0001.yaml"),
       "      strQuery: \"SELECT * FROM ADaM_ADSL WHERE ENRLFL = 'Y'\"",
       "      strQuery: \"SELECT * FROM ADaM_ADSL WHERE ENRLFL = 'Y' AND SITEID IN (SELECT SITEID FROM ADaM_ADAE)\"")
  broken <- run_layers(dir, raw_of(tb), quiet = TRUE)
  b_sum <- broken[["4_reporting/4_2_metrics"]]$Analysis_kri0001_Summary
  b_ard <- broken[["4_reporting/4_1_ard"]]$ARD_AE_COUNTS
  zero <- setdiff(unique(tb$ADaM_ADSL$SITEID[tb$ADaM_ADSL$ENRLFL == "Y"]), unique(tb$ADaM_ADAE$SITEID))
  expect_gt(length(zero), 0)
  expect_false(any(zero %in% b_sum$GroupID))
  expect_false(any(zero %in% b_ard$SITEID))
  g <- gsm_route(raw_of(tb))
  mm <- kri_mismatches(b_sum, g$Analysis_Summary)
  message(sprintf("Dropped-sites route at %s: %d sites, %d mismatches (%d sites missing)",
                  d, nrow(g$Analysis_Summary), nrow(mm), length(zero)))
  expect_gt(nrow(mm), 0)
  expect_true(all(zero %in% mm$GroupID))
  # The ARD check catches it too, against the true metric input.
  expect_gt(nrow(ard_mismatches(b_ard, tb$Analysis_kri0001_Input)), 0)
})
