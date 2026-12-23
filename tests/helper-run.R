# Helpers for the tests that run a study.

raw_copy_dir <- file.path(repo_root, "studies", "demo-301", "workflows", "1_raw")
deps_clone <- file.path(repo_root, ".deps", "sim.data")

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
tiny_root <- function(layers = FALSE) {
  root <- tempfile("tiny-root-")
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

# Sequence numbers that changed from one snapshot to the next: for every
# record in `before`, keyed by `id`, whose `seq` differs in `after`. A record
# missing from `after` counts as moved too.
seq_moved <- function(before, after, id, seq) {
  m <- match(before[[id]], after[[id]])
  moved <- is.na(m) | as.character(before[[seq]]) != as.character(after[[seq]][m])
  before[[id]][moved %in% TRUE]
}

# The SQL of a workflow's one RunSQL step.
workflow_sql <- function(path) yaml::read_yaml(path)$steps[[1]]$params$strQuery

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
