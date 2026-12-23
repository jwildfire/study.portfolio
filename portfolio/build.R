# build_portfolio(): builds one portfolio's index from the studies it lists.
#
#   source("portfolio/build.R")
#   build_portfolio("sim-study")
#
# Reads portfolio/<id>.yaml, checks every study it lists with check_study(),
# and writes:
#   build/<id>/portfolio.json      the index (format study.portfolio/portfolio/1):
#                                  the portfolio, each study's id, title,
#                                  origin and phase, and the commit it was
#                                  built from
#   build/<id>/studies/<study>/    a copy of each study's folder
#
# The build stops, writing nothing, if the portfolio file is wrong, a listed
# study is missing, or a study fails the check. A portfolio only picks and
# orders studies; every study fact comes from the study's own study.yaml.
#
# Run it from the repository's top folder. Needs yaml and jsonlite, and git
# for the commit.

local({
  here <- NULL
  for (i in rev(seq_len(sys.nframe()))) {
    f <- sys.frame(i)$ofile
    if (!is.null(f)) {
      here <- dirname(normalizePath(f))
      break
    }
  }
  if (is.null(here)) here <- normalizePath("portfolio", mustWork = FALSE)
  source(file.path(dirname(here), "schema", "check.R"), local = globalenv())
  assign(".portfolio_root", dirname(here), envir = globalenv())
})

PORTFOLIO_FORMAT <- "study.portfolio/portfolio/1"

#' Build one portfolio.
#'
#' @param id The portfolio's id: the name of portfolio/<id>.yaml.
#' @param out The folder to write into. build/<id>/ inside it is replaced.
#' @param root The repository's top folder.
#' @return Invisibly, the path of the portfolio.json written.
build_portfolio <- function(id, out = "build", root = .portfolio_root) {
  file <- file.path(root, "portfolio", paste0(id, ".yaml"))
  if (!file.exists(file)) {
    stop(sprintf("There is no portfolio called `%s`: portfolio/%s.yaml does not exist.", id, id), call. = FALSE)
  }
  pf <- read_study_yaml(file)
  problems <- portfolio_problems(pf, id)
  if (length(problems)) {
    stop(paste0("portfolio/", id, ".yaml has problems:", paste0("\n- ", problems, collapse = "")), call. = FALSE)
  }

  ids <- unlist(pf$studies)
  schema <- study_schema()
  studies <- list()
  failures <- character()
  for (sid in ids) {
    path <- file.path(root, "studies", sid, "study.yaml")
    if (!file.exists(path)) {
      failures <- c(failures, sprintf("The portfolio lists `%s`, but studies/%s/study.yaml does not exist.", sid, sid))
      next
    }
    p <- study_problems(path, schema)
    if (length(p)) {
      failures <- c(failures, paste0("studies/", sid, "/study.yaml fails the check: ", paste(p, collapse = " ")))
      next
    }
    studies[[sid]] <- read_study_yaml(path)
  }
  if (length(failures)) {
    stop(paste0("The build stopped; nothing was written.", paste0("\n- ", failures, collapse = "")), call. = FALSE)
  }

  index <- list(
    format = PORTFOLIO_FORMAT,
    id = pf$id,
    title = pf$title,
    description = pf$description,
    built_from = git_state(root),
    studies = unname(lapply(ids, function(sid) {
      s <- studies[[sid]]
      entry <- list(
        id = s$id,
        title = s$study$title,
        origin = s$origin,
        phase = s$study$phase,
        path = file.path("studies", sid)
      )
      entry[!vapply(entry, is.null, logical(1))]
    }))
  )
  index <- index[!vapply(index, is.null, logical(1))]

  dest <- file.path(out, id)
  if (dir.exists(dest)) unlink(dest, recursive = TRUE)
  dir.create(file.path(dest, "studies"), recursive = TRUE)
  for (sid in ids) {
    file.copy(file.path(root, "studies", sid), file.path(dest, "studies"), recursive = TRUE)
  }
  json <- file.path(dest, "portfolio.json")
  jsonlite::write_json(index, json, auto_unbox = TRUE, pretty = TRUE)
  message(sprintf("Built %s: %d %s.", json, length(ids), if (length(ids) == 1) "study" else "studies"))
  invisible(json)
}

portfolio_problems <- function(pf, id) {
  if (!is_object(pf)) return("The file must be a set of named parts (a YAML mapping).")
  out <- character()
  known <- c("format", "id", "title", "description", "studies")
  for (k in setdiff(c("format", "id", "title", "studies"), names(pf))) {
    out <- c(out, sprintf("The file has no `%s`, which every portfolio needs.", k))
  }
  for (k in setdiff(names(pf), known)) {
    out <- c(out, sprintf("The file has a part this build does not know: `%s`. A portfolio only lists studies.", k))
  }
  if (!is.null(pf$format) && !identical(pf$format, PORTFOLIO_FORMAT)) {
    out <- c(out, sprintf("`format` is %s, but this build reads only `%s`.", show_value(pf$format), PORTFOLIO_FORMAT))
  }
  if (!is.null(pf$id) && !identical(pf$id, id)) {
    out <- c(out, sprintf("The `id` is %s, but the file is named `%s.yaml`. They must match.", show_value(pf$id), id))
  }
  if (!is.null(pf$title) && !is_kind(pf$title, "string")) {
    out <- c(out, "`title` must be text.")
  }
  if (!is.null(pf$studies)) {
    ok <- is_seq(pf$studies) && length(pf$studies) > 0 &&
      all(vapply(pf$studies, function(s) is_kind(s, "string"), logical(1)))
    if (!ok) {
      out <- c(out, "`studies` must be a list of study folder names, with at least one.")
    } else {
      ids <- unlist(pf$studies)
      for (d in unique(ids[duplicated(ids)])) {
        out <- c(out, sprintf("`studies` lists `%s` more than once.", d))
      }
      for (b in ids[!grepl("^[a-z0-9][a-z0-9-]*$", ids)]) {
        out <- c(out, sprintf("`%s` is not a study id: use lower-case letters, digits and hyphens.", b))
      }
    }
  }
  out
}

# The commit the build was made from, and whether the working tree had
# changes that commit does not hold.
git_state <- function(root) {
  run <- function(...) {
    out <- tryCatch(
      suppressWarnings(system2("git", c("-C", shQuote(root), ...), stdout = TRUE, stderr = FALSE)),
      error = function(e) structure(character(), status = 1L)
    )
    if (!is.null(attr(out, "status")) && attr(out, "status") != 0) NULL else out
  }
  commit <- run("rev-parse", "HEAD")
  if (is.null(commit) || !length(commit)) {
    return(list(commit = NULL, dirty = NULL, note = "Not built from a git repository."))
  }
  status <- run("status", "--porcelain", "--untracked-files=normal")
  list(commit = commit[[1]], dirty = length(status) > 0)
}
