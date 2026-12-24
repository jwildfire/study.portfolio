# Helpers for the tests that run a study.

raw_copy_dir <- file.path(repo_root, "studies", "demo-301", "workflows", "1_raw")
# A git clone of sim.data for the clone comparison: SIM_DATA_PATH when it
# names one, else .deps/sim.data.
deps_clone <- local({
  p <- Sys.getenv("SIM_DATA_PATH", "")
  if (nzchar(p) && file.exists(file.path(p, ".git"))) p else file.path(repo_root, ".deps", "sim.data")
})

# TRUE when run_study() can find sim.data (see run.R: load_sim_data()).
sim_data_found <- function() {
  isNamespaceLoaded("sim.data") || nzchar(system.file(package = "sim.data")) ||
    dir.exists(Sys.getenv("SIM_DATA_PATH", "")) || dir.exists(deps_clone)
}

skip_without_sim_data <- function() {
  if (!sim_data_found()) skip("sim.data was not found, so no study can be run")
}

copy_dir <- function(from, to) {
  dir.create(to, recursive = TRUE, showWarnings = FALSE)
  for (f in list.files(from, recursive = TRUE, all.files = TRUE, no.. = TRUE)) {
    dir.create(dirname(file.path(to, f)), recursive = TRUE, showWarnings = FALSE)
    file.copy(file.path(from, f), file.path(to, f))
  }
  invisible(to)
}

# A temporary repository holding the tiny-1 study with demo-301's copy of
# sim.data's workflows, and a portfolio listing it. With `layers = TRUE`, the
# workr fixture's layer folders are added beside 1_raw; with
# `layers = "demo-301"`, demo-301's own layer folders (SDTM and ADaM).
tiny_root <- function(layers = FALSE, env = parent.frame()) {
  root <- local_temp("tiny-root-", env = env)
  study <- file.path(root, "studies", "tiny-1")
  dir.create(study, recursive = TRUE)
  file.copy(file.path(repo_root, "tests", "fixtures", "studies", "tiny-1", "study.yaml"), study)
  copy_dir(raw_copy_dir, file.path(study, "workflows", "1_raw"))
  if (identical(layers, "demo-301")) {
    for (l in c("2_standard", "3_adam")) {
      copy_dir(file.path(repo_root, "studies", "demo-301", "workflows", l), file.path(study, "workflows", l))
    }
  } else if (isTRUE(layers)) {
    copy_dir(file.path(repo_root, "tests", "fixtures", "workr-layers"), file.path(study, "workflows"))
  }
  dir.create(file.path(root, "portfolio"))
  writeLines(c("format: study.portfolio/portfolio/1", "id: tiny", "title: Tiny", "studies: [tiny-1]"),
             file.path(root, "portfolio", "tiny.yaml"))
  root
}

files_under <- function(dir) list.files(dir, recursive = TRUE, full.names = TRUE, all.files = TRUE)

file_text <- function(path) rawToChar(readBin(path, "raw", file.size(path)))

# A table a run wrote, read back with every column as text and empty as NA.
read_written <- function(run_path, snapshot, folder, table) {
  utils::read.csv(file.path(run_path, "snapshots", snapshot, folder, paste0(table, ".csv")),
                  colClasses = "character", na.strings = "", check.names = FALSE)
}

# One full run of demo-301 into a temporary folder, made once and shared by
# every test file that needs it.
demo_run <- local({
  cache <- NULL
  function() {
    if (is.null(cache)) {
      # Shared by every test file, so removed when the whole test run ends.
      out <- local_temp("runs-", env = testthat::teardown_env())
      t0 <- Sys.time()
      r <- run_study("demo-301", out = out, quiet = TRUE)
      r$seconds <- as.numeric(Sys.time() - t0, units = "secs")
      r$out <- out
      cache <<- r
    }
    cache
  }
})

# The five tables demo-301's adverse event rate metric writes.
KRI_TABLES <- paste0("Analysis_kri0001_", c("Input", "Transformed", "Analyzed", "Flagged", "Summary"))

# Sequence numbers that changed from one snapshot to the next: for every
# record in `before`, keyed by `id`, whose `seq` differs in `after`. A record
# missing from `after` counts as moved too.
seq_moved <- function(before, after, id, seq) {
  m <- match(before[[id]], after[[id]])
  moved <- is.na(m) | as.character(before[[seq]]) != as.character(after[[seq]][m])
  before[[id]][moved %in% TRUE]
}

# The SQL of a workflow's one RunSQL step.
workflow_sql <- function(path) read_checked_yaml(path, "workflow")$steps[[1]]$params$strQuery

# The raw tables a run wrote at one snapshot, read back with dates as dates
# and numbers as numbers, ready to give to RunSQL.
read_raw_tables <- function(run_path, snapshot, tables) {
  out <- lapply(tables, function(t) {
    df <- utils::read.csv(file.path(run_path, "snapshots", snapshot, "1_raw", paste0(t, ".csv")),
                          na.strings = "", check.names = FALSE, stringsAsFactors = FALSE)
    for (n in names(df)) {
      v <- df[[n]]
      if (is.character(v) && any(!is.na(v)) && all(grepl("^\\d{4}-\\d{2}-\\d{2}$", v[!is.na(v)]))) {
        df[[n]] <- as.Date(v)
      }
    }
    df
  })
  stats::setNames(out, tables)
}
