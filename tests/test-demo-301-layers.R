# demo-301's own layer folders (SDTM and ADaM), run on the small tiny-1 study
# so they can be run more than once quickly.

demo_layers <- file.path(repo_root, "studies", "demo-301", "workflows")

test_that("two runs give identical SDTM and ADaM tables, byte for byte", {
  skip_without_sim_data()
  root <- tiny_root(layers = "demo-301")
  t0 <- Sys.time()
  a <- run_study("tiny-1", out = local_temp("runs-a-"), root = root, quiet = TRUE)
  message(sprintf("tiny-1 run with demo-301's layers: %.1f s", as.numeric(Sys.time() - t0, units = "secs")))
  b <- run_study("tiny-1", out = local_temp("runs-b-"), root = root, quiet = TRUE)
  fa <- sort(list.files(a$path, recursive = TRUE))
  expect_equal(fa, sort(list.files(b$path, recursive = TRUE)))
  derived <- fa[grepl("/(2_standard|3_adam)/", fa)]
  expect_length(derived, 2 * 6)
  for (f in c(derived, "run.json", "lock.json")) {
    expect_identical(read_bytes(file.path(a$path, f)), read_bytes(file.path(b$path, f)), info = f)
  }
  # With codes held no real arm shows in any derived table.
  for (f in derived) expect_false(grepl("Arm A|Arm B", file_text(file.path(a$path, f))), info = f)
})

test_that("with codes released, SDTM and ADaM show the real arms", {
  skip_without_sim_data()
  root <- tiny_root(layers = "demo-301")
  r <- run_study("tiny-1", out = local_temp("runs-"), root = root, treatment_codes = "released", quiet = TRUE)
  adsl <- read_written(r$path, "2024-06-30", "3_adam", "ADaM_ADSL")
  arms <- unique(adsl$ARM[!is.na(adsl$ARM)])
  expect_gt(length(arms), 0)
  expect_false("Blinded" %in% arms)
  # At every snapshot, each table that carries an arm shows the participant's
  # own arm from Raw_Randomization, and nothing reads Blinded.
  for (d in c("2024-03-31", "2024-06-30")) {
    rand <- read_written(r$path, d, "1_raw", "Raw_Randomization")
    expect_gt(nrow(rand), 0)
    expect_false("Blinded" %in% rand$arm)
    real <- stats::setNames(rand$arm, paste0(rand$studyid, "-", rand$subjid))
    dm <- read_written(r$path, d, "2_standard/2_1_sdtm", "SDTM_DM")
    adsl <- read_written(r$path, d, "3_adam", "ADaM_ADSL")
    adae <- read_written(r$path, d, "3_adam", "ADaM_ADAE")
    expect_gt(nrow(adae), 0)
    for (t in list(list("SDTM_DM", dm, "ARM"), list("ADaM_ADSL", adsl, "ARM"), list("ADaM_ADSL", adsl, "TRT01P"),
                   list("ADaM_ADAE", adae, "ARM"), list("ADaM_ADAE", adae, "TRT01P"))) {
      df <- t[[2]]
      v <- df[[t[[3]]]]
      info <- paste(d, t[[1]], t[[3]])
      expect_false("Blinded" %in% v, info = info)
      expect_equal(v, unname(real[df$USUBJID]), info = info)
    }
    expect_gt(sum(!is.na(adae$ARM)), 0)
  }
})

test_that("in a copy of demo-301's layers, a repeated result name stops the run and names both files", {
  dir <- local_temp("demo-layers-")
  for (l in c("2_standard", "3_adam")) copy_dir(file.path(demo_layers, l), file.path(dir, l))
  file.copy(file.path(dir, "2_standard", "2_1_sdtm", "DM.yaml"), file.path(dir, "3_adam", "DM_copy.yaml"))
  err <- expect_error(layer_plan(dir), "cannot run")
  expect_match(conditionMessage(err), "The result name `SDTM_DM` is used twice", fixed = TRUE)
  expect_match(conditionMessage(err), "2_standard/2_1_sdtm/DM.yaml", fixed = TRUE)
  expect_match(conditionMessage(err), "3_adam/DM_copy.yaml", fixed = TRUE)
})

test_that("run_study stops, writing nothing, when a real study layout repeats a result name", {
  skip_without_sim_data()
  root <- tiny_root(layers = "demo-301")
  wf <- file.path(root, "studies", "tiny-1", "workflows")
  file.copy(file.path(wf, "3_adam", "ADSL.yaml"), file.path(wf, "2_standard", "2_1_sdtm", "ADSL_early.yaml"))
  out <- local_temp("runs-")
  err <- expect_error(run_study("tiny-1", out = out, root = root, quiet = TRUE), "used twice")
  expect_match(conditionMessage(err), "2_standard/2_1_sdtm/ADSL_early.yaml", fixed = TRUE)
  expect_match(conditionMessage(err), "3_adam/ADSL.yaml", fixed = TRUE)
  expect_false(dir.exists(file.path(out, "tiny-1")))
})

test_that("RunSQL joins the tables a query names and refuses a query that names none", {
  ld <- list(A = data.frame(k = c(2L, 1L), x = c("b", "a")), B = data.frame(k = 1:2, y = c("p", "q")),
             AB = "not a table")
  got <- RunSQL(ld, "SELECT A.k, x, y FROM A JOIN B ON A.k = B.k ORDER BY A.k")
  expect_equal(got, data.frame(k = 1:2, x = c("a", "b"), y = c("p", "q")))
  expect_error(RunSQL(ld, "SELECT 1 FROM C"), "names none of the tables")
})

test_that("RunSQL cannot read a file, write one or turn external access back on", {
  f <- local_temp(fileext = ".csv")
  writeLines(c("k,z", "1,secret"), f)
  ld <- list(A = data.frame(k = 1:2))
  # The registered table works ...
  expect_equal(RunSQL(ld, "SELECT k FROM A ORDER BY k"), data.frame(k = 1:2))
  # ... but a file named in the query does not.
  expect_error(RunSQL(ld, sprintf("SELECT * FROM A JOIN read_csv('%s') r USING (k)", f)),
               "disabled by configuration")
  out <- local_temp(fileext = ".csv")
  expect_error(RunSQL(ld, sprintf("COPY (SELECT * FROM A) TO '%s'", out)))
  expect_false(file.exists(out))
  # External access is off inside the query itself; this fails if RunSQL
  # stops turning it off.
  setting <- RunSQL(ld, "SELECT current_setting('enable_external_access') AS v FROM A LIMIT 1")$v
  expect_identical(setting, FALSE)
})
