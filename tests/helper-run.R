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
