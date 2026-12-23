# Finds the repository's top folder from this file's own place (tests/), and
# loads the check and the build.
repo_root <- normalizePath(file.path(testthat::test_path(), ".."))
source(file.path(repo_root, "portfolio", "build.R"), chdir = FALSE)

# A path under R's temporary folder that is removed, with all it holds, when
# the test (or the function) that asked for it ends.
local_temp <- function(pattern = "file", fileext = "", env = parent.frame()) {
  path <- tempfile(pattern, fileext = fileext)
  withr::defer(unlink(path, recursive = TRUE), envir = env)
  path
}

# A study, read as the check reads it, written back to a temporary file.
write_study <- function(doc, dir = NULL) {
  caller <- parent.frame()
  if (is.null(dir)) dir <- local_temp("study-", env = caller)
  dir.create(dir, showWarnings = FALSE, recursive = TRUE)
  path <- file.path(dir, "study.yaml")
  strip <- function(x) {
    if (is.list(x)) {
      seq <- isTRUE(attr(x, "yaml_seq"))
      x <- lapply(x, strip)
      if (seq) x <- unname(x)
    }
    attributes(x)[c("yaml_seq", "read_warnings")] <- NULL
    x
  }
  writeLines(yaml::as.yaml(strip(doc)), path)
  path
}

example <- function(...) file.path(repo_root, "examples", ...)
