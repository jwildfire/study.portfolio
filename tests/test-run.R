# run_study() on the tiny-1 fixture study: small enough to run several times.

tiny <- local({
  cache <- new.env()
  function(name, codes = NULL, layers = FALSE) {
    if (is.null(cache[[name]])) {
      # Shared by the tests in this file, so removed when the test run ends.
      root <- tiny_root(layers = layers, env = testthat::teardown_env())
      out <- file.path(root, "runs")
      t0 <- Sys.time()
      r <- run_study("tiny-1", out = out, treatment_codes = codes, root = root, quiet = TRUE)
      r$seconds <- as.numeric(Sys.time() - t0, units = "secs")
      r$root <- root
      r$out <- out
      cache[[name]] <- r
    }
    cache[[name]]
  }
})

test_that("two runs give the same lock.json, byte for byte", {
  skip_without_sim_data()
  a <- tiny("held-a")
  b <- tiny("held-b")
  la <- file.path(a$path, "lock.json")
  expect_identical(read_bytes(la), read_bytes(file.path(b$path, "lock.json")))
  # And the same tables.
  fa <- files_under(file.path(a$path, "snapshots"))
  fb <- files_under(file.path(b$path, "snapshots"))
  expect_equal(sub(a$path, "", fa, fixed = TRUE), sub(b$path, "", fb, fixed = TRUE))
  for (i in seq_along(fa)) expect_identical(read_bytes(fa[[i]]), read_bytes(fb[[i]]))
  message(sprintf("tiny-1 run: %.1f s", a$seconds))
})

test_that("lock.json has the fields the brief names, and no time or machine path", {
  skip_without_sim_data()
  a <- tiny("held-a")
  txt <- file_text(file.path(a$path, "lock.json"))
  lock <- jsonlite::fromJSON(txt, simplifyVector = FALSE)
  expect_equal(names(lock), c("format", "study_id", "seed", "sim_data", "tables"))
  expect_equal(lock$study_id, "tiny-1")
  expect_equal(lock$seed, 7)
  expect_equal(lock$sim_data$commit, "0dd5773f63411af83c1f7435bdfa8b41d8f64521")
  expect_equal(names(lock$sim_data), c("repository", "commit", "tag", "tree"))
  expect_equal(lock$sim_data$tag, "v0.5.0")
  expect_equal(lock$sim_data$tree, "a9086e6a4a4d11186d0334495ae8b6620cc9f447")
  for (e in lock$tables) expect_equal(names(e), c("table", "snapshot", "rows", "columns", "sha256"))
  expect_equal(unique(vapply(lock$tables, `[[`, "", "snapshot")), c("2024-03-31", "2024-06-30"))
  expect_false(grepl(a$root, txt, fixed = TRUE))
  expect_false(grepl("/Users/|/home/|\\\\|T[0-9]{2}:[0-9]{2}", txt))
  expect_false(grepl("\r", txt, fixed = TRUE))
  # The lock's checksum is of the table as written when nothing is blinded.
  e <- lock$tables[[1]]
  f <- file.path(a$path, "snapshots", e$snapshot, "1_raw", paste0(e$table, ".csv"))
  expect_equal(sha256_file(f), e$sha256)
})

test_that("the lock checksums are the same with treatment codes held or released", {
  skip_without_sim_data()
  held <- tiny("held-a")
  rel <- tiny("released", codes = "released")
  expect_equal(held$treatment_codes, "held")
  expect_equal(rel$treatment_codes, "released")
  expect_identical(read_bytes(file.path(held$path, "lock.json")), read_bytes(file.path(rel$path, "lock.json")))
  # Released, every written raw table is the locked one.
  for (e in rel$lock$tables) {
    f <- file.path(rel$path, "snapshots", e$snapshot, "1_raw", paste0(e$table, ".csv"))
    expect_equal(sha256_file(f), e$sha256, info = e$table)
  }
  # Held, only the tables with an arm differ from the lock.
  for (e in held$lock$tables) {
    f <- file.path(held$path, "snapshots", e$snapshot, "1_raw", paste0(e$table, ".csv"))
    expect_equal(sha256_file(f) == e$sha256, !e$table %in% names(ARM_COLUMNS), info = e$table)
  }
})

test_that("with codes held, no real arm label shows in any file the run writes", {
  skip_without_sim_data()
  rel <- tiny("released", codes = "released")
  held <- tiny("held-a")
  rand <- utils::read.csv(file.path(rel$path, "snapshots", "2024-06-30", "1_raw", "Raw_Randomization.csv"),
                          stringsAsFactors = FALSE)
  arms <- unique(rand$arm)
  expect_gte(length(arms), 2)
  expect_false("Blinded" %in% arms)
  files <- files_under(held$path)
  expect_gt(length(files), 10)
  for (f in files) {
    txt <- file_text(f)
    for (a in arms) expect_false(grepl(a, txt, fixed = TRUE), info = paste(basename(f), a))
  }
  hr <- utils::read.csv(file.path(held$path, "snapshots", "2024-06-30", "1_raw", "Raw_Randomization.csv"),
                        stringsAsFactors = FALSE)
  expect_equal(unique(hr$arm), "Blinded")
  expect_equal(nrow(hr), nrow(rand))
})

test_that("the run stops if an arm column it must blind is missing", {
  snaps <- list(`2024-01-01` = list(Raw_Randomization = data.frame(subjid = "S1")))
  expect_error(blind_tables(snaps), "has no column `arm` to blind")
  ok <- blind_tables(list(d = list(Raw_Randomization = data.frame(arm = c("X", NA, "Y")))))
  expect_equal(ok$snapshots$d$Raw_Randomization$arm, c("Blinded", NA, "Blinded"))
  expect_equal(ok$arm_values, c("X", "Y"))
})

test_that("tables are written as plain, fixed CSV", {
  df <- data.frame(
    s = c("a", "b,c", "say \"hi\"", "", NA, "line\nbreak"),
    i = c(1L, NA, 3L, 4L, 5L, 6L),
    n = c(1.5, 100000, 1e-7, NA, 0.1 + 0.2, 2),
    d = as.Date(c("2024-01-02", NA, "2024-12-31", "2024-01-01", "2024-01-01", "2024-01-01")),
    t = as.POSIXct(c("2024-01-02 00:00:00", NA, rep("2024-03-04 05:06:07", 4)), tz = "UTC"),
    l = c(TRUE, FALSE, NA, TRUE, TRUE, TRUE),
    stringsAsFactors = FALSE
  )
  csv <- table_csv(df)
  expect_equal(csv, paste0(
    "s,i,n,d,t,l\n",
    "a,1,1.5,2024-01-02,2024-01-02T00:00:00Z,true\n",
    "\"b,c\",,100000,,,false\n",
    "\"say \"\"hi\"\"\",3,0.0000001,2024-12-31,2024-03-04T05:06:07Z,\n",
    "\"\",4,,2024-01-01,2024-03-04T05:06:07Z,true\n",
    ",5,0.3,2024-01-01,2024-03-04T05:06:07Z,true\n",
    "\"line\nbreak\",6,2,2024-01-01,2024-03-04T05:06:07Z,true\n"
  ))
  expect_equal(table_csv(df[0, ]), "s,i,n,d,t,l\n")
})

test_that("the written tables have the run's columns, in order, and read back", {
  skip_without_sim_data()
  held <- tiny("held-a")
  run <- jsonlite::read_json(file.path(held$path, "run.json"))
  expect_equal(run$treatment_codes, "held")
  for (t in run$tables) {
    f <- file.path(held$path, "snapshots", t$snapshot, t$folder, t$file)
    expect_true(file.exists(f))
    txt <- file_text(f)
    expect_false(grepl("\r", txt, fixed = TRUE))
    expect_true(endsWith(txt, "\n"))
    expect_equal(strsplit(sub("\n.*", "", txt), ",")[[1]], unlist(t$columns))
    expect_equal(nrow(utils::read.csv(f, colClasses = "character")), t$rows, info = t$table)
  }
})

test_that("a study's later layers run inside run_study and are written", {
  skip_without_sim_data()
  r <- tiny("layers", layers = TRUE)
  snap <- file.path(r$path, "snapshots", "2024-06-30")
  expect_true(file.exists(file.path(snap, "2_standard", "2_1_sdtm", "SDTM_DM.csv")))
  expect_true(file.exists(file.path(snap, "2_standard", "2_2_operations", "Operations_SITES.csv")))
  expect_true(file.exists(file.path(snap, "3_adam", "ADaM_ADSL.csv")))
  dm <- utils::read.csv(file.path(snap, "2_standard", "2_1_sdtm", "SDTM_DM.csv"))
  subj <- utils::read.csv(file.path(snap, "1_raw", "Raw_SUBJ.csv"))
  expect_equal(nrow(dm), nrow(subj))
  # The lock covers the raw tables only, so it is the same as without layers.
  expect_identical(read_bytes(file.path(r$path, "lock.json")), read_bytes(file.path(tiny("held-a")$path, "lock.json")))
})

test_that("the build publishes a run with an index.json that matches the files", {
  skip_without_sim_data()
  r <- tiny("layers", layers = TRUE)
  out <- local_temp("build-")
  suppressMessages(build_portfolio("tiny", out = out, root = r$root, runs = r$out))
  sdir <- file.path(out, "tiny", "studies", "tiny-1")
  idx_txt <- file_text(file.path(sdir, "index.json"))
  idx <- jsonlite::fromJSON(idx_txt, simplifyVector = FALSE)

  expect_equal(names(idx), c("format", "study_id", "name", "source", "snapshots"))
  expect_equal(idx$format, "study.portfolio/index/1")
  expect_equal(idx$study_id, "tiny-1")
  expect_equal(idx$name, "TINY-1 — Test Study")
  expect_equal(names(idx$source), "note")
  expect_match(idx$source$note, "Blinded")
  # One entry per date, oldest first.
  dates <- vapply(idx$snapshots, `[[`, "", "date")
  expect_equal(dates, c("2024-03-31", "2024-06-30"))
  # Folder ids, paths and labels, in layer order; folders with no tables left out.
  for (s in idx$snapshots) {
    expect_equal(names(s), c("date", "folders"))
    ids <- vapply(s$folders, `[[`, "", "id")
    expect_equal(ids, c("raw", "sdtm", "operations", "adam"))
    expect_equal(vapply(s$folders, `[[`, "", "path"),
                 c("1_raw", "2_standard/2_1_sdtm", "2_standard/2_2_operations", "3_adam"))
    expect_equal(vapply(s$folders, `[[`, "", "label"), c("1 Raw", "2.1 SDTM", "2.2 Operations", "3 ADaM"))
    for (fo in s$folders) {
      expect_equal(names(fo), c("id", "path", "label", "tables"))
      for (t in fo$tables) {
        expect_equal(names(t), c("id", "file", "label", "rows", "columns", "bytes", "sha256"))
        expect_equal(t$file, paste0(t$id, ".csv"))
        expect_false(grepl("/", t$file, fixed = TRUE))
        f <- file.path(sdir, "snapshots", s$date, fo$path, t$file)
        expect_true(file.exists(f))
        expect_equal(t$bytes, file.size(f))
        expect_equal(t$sha256, sha256_file(f))
        expect_type(t$columns, "list")
        expect_equal(unlist(t$columns), names(utils::read.csv(f, nrows = 1, check.names = FALSE)))
        expect_equal(t$rows, nrow(utils::read.csv(f, colClasses = "character")))
        expect_null(t$source_id)
      }
    }
  }
  raw <- idx$snapshots[[1]]$folders[[1]]$tables
  expect_equal(raw[[which(vapply(raw, `[[`, "", "id") == "Raw_AE")]]$label, "Adverse events")
  expect_false(grepl(r$root, idx_txt, fixed = TRUE))

  pj <- jsonlite::read_json(file.path(out, "tiny", "portfolio.json"))
  expect_equal(pj$format, "study.portfolio/portfolio/1")
  expect_equal(pj$studies[[1]]$run$published, TRUE)
  expect_equal(unlist(pj$studies[[1]]$run$snapshots), dates)
})

test_that("the folder list is written once, with the agreed ids and labels", {
  expect_equal(LAYER_FOLDERS$id, c("raw", "sdtm", "operations", "adam", "ard", "metrics", "results", "displays"))
  expect_equal(LAYER_FOLDERS$label, c("1 Raw", "2.1 SDTM", "2.2 Operations", "3 ADaM", "4.1 ARD", "4.2 Metrics",
                                      "4.3 Results", "5 Displays"))
  expect_equal(LAYER_FOLDERS$path, c("1_raw", "2_standard/2_1_sdtm", "2_standard/2_2_operations", "3_adam",
                                     "4_reporting/4_1_ard", "4_reporting/4_2_metrics", "4_reporting/4_3_results",
                                     "5_displays"))
})

test_that("source_id is written only when it differs from the table id", {
  dest <- local_temp("pub-")
  run_dir <- local_temp("run-")
  dir.create(file.path(run_dir, "snapshots", "2024-01-01", "3_adam"), recursive = TRUE)
  writeLines("a", file.path(run_dir, "snapshots", "2024-01-01", "3_adam", "ADSL.csv"))
  writeLines("a", file.path(run_dir, "snapshots", "2024-01-01", "3_adam", "ADAE.csv"))
  run <- list(treatment_codes = "released", tables = list(
    list(snapshot = "2024-01-01", folder = "3_adam", table = "ADSL", file = "ADSL.csv", rows = 0, columns = list("a"),
         sha256 = sha256_file(file.path(run_dir, "snapshots", "2024-01-01", "3_adam", "ADSL.csv")),
         source_id = "ADaM_ADSL"),
    list(snapshot = "2024-01-01", folder = "3_adam", table = "ADAE", file = "ADAE.csv", rows = 0, columns = list("a"),
         sha256 = sha256_file(file.path(run_dir, "snapshots", "2024-01-01", "3_adam", "ADAE.csv")),
         source_id = "ADAE")
  ))
  publish_run(list(dir = run_dir, run = run, snapshots = "2024-01-01"), list(id = "x", study = list(title = "X")), dest)
  idx <- jsonlite::read_json(file.path(dest, "index.json"))
  tabs <- idx$snapshots[[1]]$folders[[1]]$tables
  expect_equal(vapply(tabs, `[[`, "", "id"), c("ADAE", "ADSL"))
  expect_null(tabs[[1]]$source_id)
  expect_equal(tabs[[2]]$source_id, "ADaM_ADSL")
})

# A copy of a run, to change without touching the cached one.
copy_run <- function(r, env = parent.frame()) {
  runs <- local_temp("runs-", env = env)
  dir.create(runs)
  file.copy(r$path, runs, recursive = TRUE)
  file.path(runs, basename(r$path))
}

# Builds once, then breaks the run with `breaks` and builds again into the same
# folder. Returns the error, and checks the first build was left untouched.
build_after_break <- function(r, breaks, env = parent.frame()) {
  run_dir <- copy_run(r, env)
  out <- local_temp("build-", env = env)
  suppressMessages(build_portfolio("tiny", out = out, root = r$root, runs = dirname(run_dir)))
  before <- files_under(file.path(out, "tiny"))
  sums <- vapply(before, sha256_file, character(1))
  breaks(run_dir)
  err <- expect_error(build_portfolio("tiny", out = out, root = r$root, runs = dirname(run_dir)))
  after <- files_under(file.path(out, "tiny"))
  expect_equal(after, before)
  expect_equal(vapply(after, sha256_file, character(1)), sums)
  err
}

test_that("the build checks every table's sha256 before it touches the last build", {
  skip_without_sim_data()
  r <- tiny("layers", layers = TRUE)
  err <- build_after_break(r, function(run_dir) {
    f <- file.path(run_dir, "snapshots", "2024-06-30", "3_adam", "ADaM_ADSL.csv")
    cat("changed\n", file = f, append = TRUE)
  })
  expect_match(conditionMessage(err), "nothing was written", fixed = TRUE)
  expect_match(conditionMessage(err),
               "runs/tiny-1/snapshots/2024-06-30/3_adam/ADaM_ADSL.csv does not match the sha256 in run.json",
               fixed = TRUE)
})

test_that("the build stops when run.json has no sha256 for a table", {
  skip_without_sim_data()
  r <- tiny("layers", layers = TRUE)
  err <- build_after_break(r, function(run_dir) {
    rj <- file.path(run_dir, "run.json")
    run <- jsonlite::read_json(rj)
    i <- which(vapply(run$tables, function(t) t$table == "SDTM_DM" && t$snapshot == "2024-03-31", logical(1)))
    expect_length(i, 1)
    run$tables[[i]]$sha256 <- NULL
    jsonlite::write_json(run, rj, auto_unbox = TRUE, pretty = TRUE)
  })
  expect_match(conditionMessage(err),
               "runs/tiny-1/run.json has no sha256 for snapshots/2024-03-31/2_standard/2_1_sdtm/SDTM_DM.csv",
               fixed = TRUE)
})

# Rewrites run.json in a run copy with `change`, a function of the run.
change_run <- function(run_dir, change) {
  rj <- file.path(run_dir, "run.json")
  run <- change(jsonlite::read_json(rj))
  jsonlite::write_json(run, rj, auto_unbox = TRUE, pretty = TRUE)
}

test_that("the build stops when run.json lists no tables", {
  skip_without_sim_data()
  r <- tiny("layers", layers = TRUE)
  err <- build_after_break(r, function(run_dir) {
    change_run(run_dir, function(run) { run$tables <- list(); run })
    unlink(file.path(run_dir, "snapshots"), recursive = TRUE)
  })
  expect_match(conditionMessage(err), "runs/tiny-1/run.json lists no tables", fixed = TRUE)
})

test_that("the build stops on a run.json name that would reach outside its folder", {
  skip_without_sim_data()
  r <- tiny("layers", layers = TRUE)
  pick <- function(run) which(vapply(run$tables, function(t) t$table == "SDTM_DM" && t$snapshot == "2024-03-31", logical(1)))
  # A table name with ../ in it, which the copy would follow out of the folder.
  err <- build_after_break(r, function(run_dir) {
    change_run(run_dir, function(run) { i <- pick(run); run$tables[[i]]$table <- "../../SDTM_DM"; run })
  })
  expect_match(conditionMessage(err), "has a table name that is not a plain name: `../../SDTM_DM`", fixed = TRUE)
  # An absolute path as the file name.
  err <- build_after_break(r, function(run_dir) {
    f <- file.path(run_dir, "snapshots", "2024-03-31", "2_standard", "2_1_sdtm", "SDTM_DM.csv")
    change_run(run_dir, function(run) { i <- pick(run); run$tables[[i]]$file <- normalizePath(f); run })
  })
  expect_match(conditionMessage(err), "has a file name that is not a plain name: `/", fixed = TRUE)
  # A snapshot that is not a date, and a folder that is not a layer folder.
  err <- build_after_break(r, function(run_dir) {
    change_run(run_dir, function(run) { i <- pick(run); run$tables[[i]]$snapshot <- "../2024-03-31"; run })
  })
  expect_match(conditionMessage(err), "has a snapshot that is not a YYYY-MM-DD date: `../2024-03-31`", fixed = TRUE)
  err <- build_after_break(r, function(run_dir) {
    change_run(run_dir, function(run) { i <- pick(run); run$tables[[i]]$folder <- "2_standard/../.."; run })
  })
  expect_match(conditionMessage(err), "has a folder that is not a layer folder: `2_standard/../..`", fixed = TRUE)
  expect_true(is_plain_name("Raw_AE.csv"))
  for (bad in c("..", ".hidden", "a/b", "a\\b", "a..b", "", "/abs")) expect_false(is_plain_name(bad), info = bad)
})

test_that("the build stops on a file in the run that run.json does not list", {
  skip_without_sim_data()
  r <- tiny("layers", layers = TRUE)
  err <- build_after_break(r, function(run_dir) {
    writeLines("x", file.path(run_dir, "snapshots", "2024-06-30", "3_adam", "Extra.csv"))
  })
  expect_match(conditionMessage(err), "runs/tiny-1/snapshots/2024-06-30/3_adam/Extra.csv is not listed in run.json",
               fixed = TRUE)
  # A hidden file is caught the same way.
  err <- build_after_break(r, function(run_dir) {
    writeLines("x", file.path(run_dir, "snapshots", "2024-06-30", "3_adam", ".Extra.csv"))
  })
  expect_match(conditionMessage(err), "runs/tiny-1/snapshots/2024-06-30/3_adam/.Extra.csv is not listed in run.json",
               fixed = TRUE)
})

test_that("a .DS_Store in the run's snapshots is ignored, as in the raw copy", {
  skip_without_sim_data()
  expect_true(".DS_Store" %in% RAW_COPY_IGNORED)
  r <- tiny("layers", layers = TRUE)
  run_dir <- copy_run(r)
  writeLines("x", file.path(run_dir, "snapshots", ".DS_Store"))
  writeLines("x", file.path(run_dir, "snapshots", "2024-06-30", "3_adam", ".DS_Store"))
  out <- local_temp("build-")
  suppressMessages(build_portfolio("tiny", out = out, root = r$root, runs = dirname(run_dir)))
  built <- list.files(file.path(out, "tiny"), recursive = TRUE, all.files = TRUE)
  expect_false(any(basename(built) == ".DS_Store"))
})

test_that("the build stops when a table id is listed twice in one snapshot", {
  skip_without_sim_data()
  r <- tiny("layers", layers = TRUE)
  err <- build_after_break(r, function(run_dir) {
    change_run(run_dir, function(run) {
      i <- which(vapply(run$tables, function(t) t$table == "ADaM_ADSL" && t$snapshot == "2024-06-30", logical(1)))
      dup <- run$tables[[i]]
      dup$folder <- "4_reporting/4_1_ard"
      run$tables[[length(run$tables) + 1]] <- dup
      run
    })
    to <- file.path(run_dir, "snapshots", "2024-06-30", "4_reporting", "4_1_ard")
    dir.create(to, recursive = TRUE)
    file.copy(file.path(run_dir, "snapshots", "2024-06-30", "3_adam", "ADaM_ADSL.csv"), to)
  })
  expect_match(conditionMessage(err), "lists table `ADaM_ADSL` twice at snapshot 2024-06-30", fixed = TRUE)
})

test_that("the build stops when two table ids in one snapshot differ only in letter case", {
  skip_without_sim_data()
  r <- tiny("layers", layers = TRUE)
  err <- build_after_break(r, function(run_dir) {
    change_run(run_dir, function(run) {
      i <- which(vapply(run$tables, function(t) t$table == "ADaM_ADSL" && t$snapshot == "2024-06-30", logical(1)))
      dup <- run$tables[[i]]
      dup$table <- "ADAM_ADSL"
      dup$folder <- "4_reporting/4_1_ard"
      dup$file <- "ADAM_ADSL.csv"
      run$tables[[length(run$tables) + 1]] <- dup
      run
    })
    to <- file.path(run_dir, "snapshots", "2024-06-30", "4_reporting", "4_1_ard")
    dir.create(to, recursive = TRUE)
    file.copy(file.path(run_dir, "snapshots", "2024-06-30", "3_adam", "ADaM_ADSL.csv"), file.path(to, "ADAM_ADSL.csv"))
  })
  expect_match(conditionMessage(err),
               "lists tables `ADaM_ADSL` and `ADAM_ADSL` at snapshot 2024-06-30, ids that differ only in letter case",
               fixed = TRUE)
})

test_that("the build stops when two entries of run.json would write one file", {
  skip_without_sim_data()
  r <- tiny("layers", layers = TRUE)
  pick <- function(run) which(vapply(run$tables, function(t) t$table == "ADaM_ADSL" && t$snapshot == "2024-06-30", logical(1)))
  # A second table id whose file name differs from ADaM_ADSL.csv only in case.
  err <- build_after_break(r, function(run_dir) {
    change_run(run_dir, function(run) {
      dup <- run$tables[[pick(run)]]
      dup$table <- "ADaM_ADSL_2"
      dup$file <- "adam_adsl.csv"
      run$tables[[length(run$tables) + 1]] <- dup
      run
    })
  })
  expect_match(conditionMessage(err),
               "lists the files `ADaM_ADSL.csv` and `adam_adsl.csv` in snapshots/2024-06-30/3_adam, names that differ only in letter case",
               fixed = TRUE)
  # And the same file name twice.
  err <- build_after_break(r, function(run_dir) {
    change_run(run_dir, function(run) {
      dup <- run$tables[[pick(run)]]
      dup$table <- "ADaM_ADSL_2"
      run$tables[[length(run$tables) + 1]] <- dup
      run
    })
  })
  expect_match(conditionMessage(err), "lists the file `ADaM_ADSL.csv` in snapshots/2024-06-30/3_adam twice", fixed = TRUE)
})

test_that("a 1_raw YAML file the rule refuses stops the run before sim.data reads the folder", {
  skip_without_sim_data()
  root <- tiny_root()
  raw <- file.path(root, "studies", "tiny-1", "workflows", "1_raw")
  # A made-up file with an anchor, added to the copy. SOURCE.json is remade
  # for it (same commit, its sha256 and the new tree hash), as make_raw_copy()
  # would, so the copy check passes and the YAML rule is what stops the run.
  writeLines(c("note: &n a", "other: *n"), file.path(raw, "reference", "anchored.yaml"))
  src <- jsonlite::read_json(file.path(raw, "SOURCE.json"))
  src$files[["reference/anchored.yaml"]] <- sha256_file(file.path(raw, "reference", "anchored.yaml"))
  src$files <- src$files[sort_c(names(src$files))]
  src$tree <- git_tree_id(raw, raw_copy_files(raw))
  write_json_file(src, file.path(raw, "SOURCE.json"))
  expect_length(check_raw_copy(raw, error = FALSE), 0)
  # sim.data is loaded as the run loads it, and its reader is replaced, so a
  # run that got past the rule would stop with "sim.data read the folder".
  load_sim_data(src$commit)
  testthat::local_mocked_bindings(ds_workflows = function(...) stop("sim.data read the folder"), .package = "sim.data")
  out <- file.path(root, "runs")
  err <- expect_error(run_study("tiny-1", out = out, root = root, quiet = TRUE), class = "yaml_refused")
  expect_identical(conditionMessage(err),
                   "The 1_raw/reference/anchored.yaml workflow file could not be read: line 1 holds an anchor (&); write the value out at each place, or put a text that starts with & in quotes.")
  expect_false(dir.exists(out))
})

test_that("a build that fails while copying leaves the earlier build byte for byte", {
  skip_without_sim_data()
  r <- tiny("layers", layers = TRUE)
  run_dir <- copy_run(r)
  out <- local_temp("build-")
  suppressMessages(build_portfolio("tiny", out = out, root = r$root, runs = dirname(run_dir)))
  before <- files_under(file.path(out, "tiny"))
  sums <- vapply(before, sha256_file, character(1))
  same_as_before <- function() {
    expect_equal(files_under(out)[!grepl("/[.]tiny-", files_under(out))], before)
    expect_equal(vapply(before, sha256_file, character(1)), sums)
    # No temporary folder is left behind.
    expect_equal(list.files(out, all.files = TRUE, no.. = TRUE), "tiny")
  }
  # A failure part way through publishing the run.
  real <- publish_run
  withr::defer(assign("publish_run", real, envir = globalenv()))
  assign("publish_run", function(pub, doc, dest) {
    real(pub, doc, dest)
    stop("copy failed part way")
  }, envir = globalenv())
  expect_error(build_portfolio("tiny", out = out, root = r$root, runs = dirname(run_dir)), "copy failed part way")
  assign("publish_run", real, envir = globalenv())
  same_as_before()
  # A study file that cannot be read, so the copy of the study folder fails.
  f <- file.path(r$root, "studies", "tiny-1", "unreadable.txt")
  writeLines("x", f)
  withr::defer(unlink(f))
  Sys.chmod(f, "0000")
  expect_error(suppressWarnings(build_portfolio("tiny", out = out, root = r$root, runs = dirname(run_dir))),
               "the earlier build is unchanged")
  same_as_before()
  unlink(f)
  # And a good build afterwards still replaces it.
  suppressMessages(build_portfolio("tiny", out = out, root = r$root, runs = dirname(run_dir)))
  expect_equal(list.files(out, all.files = TRUE, no.. = TRUE), "tiny")
})

test_that("when the new build cannot be moved in, the earlier one is put back, or kept aside and named", {
  skip_without_sim_data()
  r <- tiny("layers", layers = TRUE)
  run_dir <- copy_run(r)
  out <- local_temp("build-")
  build <- function() build_portfolio("tiny", out = out, root = r$root, runs = dirname(run_dir))
  suppressMessages(build())
  # Each file's sha256, by its path inside the folder.
  sums_in <- function(d) {
    f <- list.files(d, recursive = TRUE, all.files = TRUE)
    stats::setNames(vapply(file.path(d, f), sha256_file, character(1)), f)
  }
  before <- sums_in(file.path(out, "tiny"))
  expect_gt(length(before), 5)
  # build_portfolio() finds file.rename() in the global environment first.
  withr::defer(if (exists("file.rename", envir = globalenv(), inherits = FALSE)) rm("file.rename", envir = globalenv()))
  fail_moving <- function(pattern) {
    assign("file.rename", function(from, to) {
      if (grepl(pattern, basename(from))) return(FALSE)
      base::file.rename(from, to)
    }, envir = globalenv())
  }
  # The new build cannot be moved in: the earlier one is put back, byte for byte.
  fail_moving("^[.]tiny-new-")
  expect_error(suppressMessages(build()), "could not move the new build into .*; the earlier build is unchanged\\.$")
  expect_equal(sums_in(file.path(out, "tiny")), before)
  expect_equal(list.files(out, all.files = TRUE, no.. = TRUE), "tiny")
  # Nor can the earlier one be put back: it is kept aside, and the message names it.
  fail_moving("^[.]tiny-(new|old)-")
  err <- expect_error(suppressMessages(build()), "the earlier build is kept at")
  rm("file.rename", envir = globalenv())
  kept <- list.files(out, pattern = "^[.]tiny-old-", all.files = TRUE)
  expect_length(kept, 1)
  expect_match(conditionMessage(err), kept, fixed = TRUE)
  expect_false(dir.exists(file.path(out, "tiny")))
  expect_equal(sums_in(file.path(out, kept)), before)
  # The next build stops and names the folder left behind, and removes nothing.
  err <- expect_error(build(), "An earlier build left a folder in")
  expect_match(conditionMessage(err), paste0("`", kept, "`"), fixed = TRUE)
  expect_equal(list.files(out, all.files = TRUE, no.. = TRUE), kept)
  expect_equal(sums_in(file.path(out, kept)), before)
  # A new build left behind by a crash is named the same way.
  dir.create(file.path(out, ".tiny-new-1a2b"))
  err <- expect_error(build(), "An earlier build left folders in")
  expect_match(conditionMessage(err), "`.tiny-new-1a2b`", fixed = TRUE)
  # Once they are cleared away by hand, the build runs again.
  unlink(file.path(out, c(kept, ".tiny-new-1a2b")), recursive = TRUE)
  suppressMessages(build())
  expect_equal(sums_in(file.path(out, "tiny")), before)
})

test_that("a hidden folder of another portfolio, or not of a build's own form, does not stop the build", {
  skip_without_sim_data()
  r <- tiny("layers", layers = TRUE)
  run_dir <- copy_run(r)
  out <- local_temp("build-")
  dir.create(out)
  for (d in c(".tinyx-old-1a2b", ".tiny-old-notes", ".tiny-other-1a2b")) dir.create(file.path(out, d))
  suppressMessages(build_portfolio("tiny", out = out, root = r$root, runs = dirname(run_dir)))
  expect_setequal(list.files(out, all.files = TRUE, no.. = TRUE), c("tiny", ".tinyx-old-1a2b", ".tiny-old-notes", ".tiny-other-1a2b"))
})

test_that("the build refuses a run made with other treatment codes", {
  skip_without_sim_data()
  rel <- tiny("released", codes = "released")
  expect_error(build_portfolio("tiny", out = local_temp("build-"), root = rel$root, runs = rel$out),
               "made with treatment codes released, but study.yaml says held")
})

test_that("run_study says plainly when the study or sim.data is missing", {
  expect_error(run_study("no-such-study"), "There is no study called `no-such-study`")
  expect_error(run_study("tiny-1", root = tiny_root(), treatment_codes = "maybe"),
               "must be \"held\" or \"released\"")
})
