# One full run of demo-301, compared with its committed lock, then built.

demo_run <- local({
  cache <- NULL
  function() {
    if (is.null(cache)) {
      out <- tempfile("runs-")
      t0 <- Sys.time()
      r <- run_study("demo-301", out = out, quiet = TRUE)
      r$seconds <- as.numeric(Sys.time() - t0, units = "secs")
      r$out <- out
      cache <<- r
    }
    cache
  }
})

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
  out <- tempfile("build-")
  suppressMessages(build_portfolio("sim-study", out = out, runs = r$out))
  sdir <- file.path(out, "sim-study", "studies", "demo-301")
  idx <- jsonlite::read_json(file.path(sdir, "index.json"))
  expect_equal(idx$format, "study.portfolio/index/1")
  expect_equal(idx$study_id, "demo-301")
  expect_equal(idx$name, "DEMO-301 — Safety Review")
  expect_equal(vapply(idx$snapshots, `[[`, "", "date"), c("2024-06-30", "2024-12-31"))
  n <- 0
  for (s in idx$snapshots) {
    expect_equal(vapply(s$folders, `[[`, "", "id"), "raw")
    expect_equal(s$folders[[1]]$label, "1 Raw")
    for (t in s$folders[[1]]$tables) {
      f <- file.path(sdir, "snapshots", s$date, "1_raw", t$file)
      expect_equal(t$sha256, sha256_file(f))
      expect_equal(t$bytes, file.size(f))
      expect_equal(unlist(t$columns), strsplit(readLines(f, n = 1), ",")[[1]])
      n <- n + 1
    }
  }
  expect_equal(n, 50)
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
  out <- tempfile("build-")
  suppressMessages(build_portfolio("sim-study", out = out, runs = tempfile("no-runs-")))
  pj <- jsonlite::read_json(file.path(out, "sim-study", "portfolio.json"))
  expect_false(pj$studies[[1]]$run$published)
  expect_length(pj$studies[[1]]$run$snapshots, 0)
  expect_false(file.exists(file.path(out, "sim-study", "studies", "demo-301", "index.json")))
})
