# build_portfolio(): builds one portfolio's index from the studies it lists.
#
#   source("portfolio/build.R")
#   build_portfolio("sim-study")
#
# Reads portfolio/<id>.yaml, checks every study it lists with check_study(),
# and writes:
#   build/<id>/portfolio.json      the index (format study.portfolio/portfolio/1):
#                                  the portfolio, each study's id, title,
#                                  origin and phase, whether a run of it was
#                                  published and at which snapshots, and the
#                                  commit it was built from
#   build/<id>/studies/<study>/    a copy of each study's folder
#
# When a study has been run (runs/<study>/ exists, made by run_study()), the
# build also publishes the run:
#   build/<id>/studies/<study>/snapshots/<date>/<folder>/<Table>.csv
#   build/<id>/studies/<study>/index.json   (format study.portfolio/index/1)
# The run must have been made with the study's own treatment_codes setting,
# and its lock.json must equal the study's committed lock.json when there is
# one. index.json lists, oldest snapshot first, each layer folder that has
# tables, and for each table its rows, column names, bytes and the sha256 of
# the file as published.
#
# The build stops, writing nothing, if the portfolio file is wrong, a listed
# study is missing, a study fails the check, or a run's table is missing, has
# no sha256 in run.json or does not match it. It also stops when run.json
# lists no tables, names a snapshot, folder, table or file that is not a
# plain name, lists a table id twice in one snapshot, or does not list a file
# that is in the run's snapshots folder. The new build is written into a
# temporary folder beside build/<id> and moved into place only when every
# copy and check has passed, so a failed build leaves the earlier one as it
# was. A portfolio only picks and
# orders studies; every study fact comes from the study's own study.yaml.
#
# Run it from the repository's top folder. Needs yaml, jsonlite and digest,
# and git for the commit.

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
  source(file.path(here, "run.R"), local = globalenv())
  assign(".portfolio_root", dirname(here), envir = globalenv())
})

PORTFOLIO_FORMAT <- "study.portfolio/portfolio/1"
INDEX_FORMAT <- "study.portfolio/index/1"

# Short labels for the raw tables sim.data makes. A table with no label here
# is labeled with its own name.
TABLE_LABELS <- c(
  Raw_AE = "Adverse events", Raw_AntiCancer = "Anti-cancer therapy", Raw_Baseline = "Baseline",
  Raw_BURDEN = "Investigator protocol load", Raw_ConMeds = "Concomitant medications", Raw_Consents = "Consents",
  Raw_DATACHG = "Data point changes", Raw_DATAENT = "Form data entry", Raw_Death = "Deaths",
  Raw_ENROLL = "Enrollment", Raw_IE = "Inclusion and exclusion criteria", Raw_LB = "Laboratory results",
  Raw_OverallResponse = "Overall response", Raw_PD = "Protocol deviations", Raw_PK = "Pharmacokinetics",
  Raw_QUERY = "Queries", Raw_Randomization = "Randomization", Raw_SDRGCOMP = "End of treatment",
  Raw_SDRWORKLOAD = "Source data review workload", Raw_SITE = "Sites", Raw_STUDCOMP = "End of study",
  Raw_STUDY = "Study", Raw_SUBJ = "Participants", Raw_VISIT = "Visits", Raw_VS = "Vital signs",
  SDTM_DM = "Demographics", SDTM_DS = "Disposition", SDTM_EX = "Exposure", SDTM_AE = "Adverse events",
  ADaM_ADSL = "Subject level analysis dataset", ADaM_ADAE = "Adverse event analysis dataset",
  ARD_AE_COUNTS = "Adverse event counts by site",
  Analysis_kri0001_Input = "Adverse event rate (KRI 0001): input by participant",
  Analysis_kri0001_Transformed = "Adverse event rate (KRI 0001): rate by site",
  Analysis_kri0001_Analyzed = "Adverse event rate (KRI 0001): score by site",
  Analysis_kri0001_Flagged = "Adverse event rate (KRI 0001): flag by site",
  Analysis_kri0001_Summary = "Adverse event rate (KRI 0001): summary by site"
)

#' Build one portfolio.
#'
#' @param id The portfolio's id: the name of portfolio/<id>.yaml.
#' @param out The folder to write into. build/<id>/ inside it is replaced.
#' @param root The repository's top folder.
#' @param runs The folder run_study() wrote into. A study with a folder there
#'   has its run published.
#' @return Invisibly, the path of the portfolio.json written.
build_portfolio <- function(id, out = "build", root = .portfolio_root, runs = "runs") {
  file <- file.path(root, "portfolio", paste0(id, ".yaml"))
  if (!file.exists(file)) {
    stop(sprintf("There is no portfolio called `%s`: portfolio/%s.yaml does not exist.", id, id), call. = FALSE)
  }
  # Hidden folders an earlier build of this portfolio left in `out`: an
  # earlier build kept where it was moved aside, or a new one never moved in.
  # They are not removed here, as this build did not make them.
  left <- list.files(out, all.files = TRUE, no.. = TRUE)
  left <- left[startsWith(left, paste0(".", id, "-")) &
                 grepl("^(old|new)-[0-9a-f]+$", substring(left, nchar(id) + 3)) &
                 dir.exists(file.path(out, left))]
  if (length(left)) {
    stop(sprintf("The build stopped; nothing was written. An earlier build left %s in %s: %s. Look inside, keep what you need, and remove %s before building again.",
                 if (length(left) == 1) "a folder" else "folders", out, paste0("`", left, "`", collapse = ", "),
                 if (length(left) == 1) "it" else "them"), call. = FALSE)
  }
  pf <- read_study_yaml(file, "portfolio")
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
  published <- list()
  for (sid in names(studies)) {
    run_dir <- file.path(runs, sid)
    if (!dir.exists(run_dir)) next
    r <- tryCatch(read_published_run(run_dir, studies[[sid]], file.path(root, "studies", sid)),
                  error = function(e) conditionMessage(e))
    if (is.character(r)) failures <- c(failures, r) else published[[sid]] <- r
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
        path = file.path("studies", sid),
        run = list(
          published = !is.null(published[[sid]]),
          snapshots = as.list(published[[sid]]$snapshots %||% character())
        )
      )
      entry[!vapply(entry, is.null, logical(1))]
    }))
  )
  index <- index[!vapply(index, is.null, logical(1))]

  # Everything is written into a temporary folder beside build/<id>. The
  # earlier build is replaced only after every copy and check has passed.
  dest <- file.path(out, id)
  dir.create(out, recursive = TRUE, showWarnings = FALSE)
  tmp <- tempfile(paste0(".", id, "-new-"), tmpdir = out)
  old <- tempfile(paste0(".", id, "-old-"), tmpdir = out)
  on.exit(unlink(tmp, recursive = TRUE), add = TRUE)
  if (!dir.create(file.path(tmp, "studies"), recursive = TRUE)) {
    stop(sprintf("The build could not make a folder in %s; the earlier build is unchanged.", out), call. = FALSE)
  }
  for (sid in ids) {
    copy_study(file.path(root, "studies", sid), file.path(tmp, "studies"))
    if (!is.null(published[[sid]])) {
      publish_run(published[[sid]], studies[[sid]], file.path(tmp, "studies", sid))
    }
  }
  jsonlite::write_json(index, file.path(tmp, "portfolio.json"), auto_unbox = TRUE, pretty = TRUE)
  if (dir.exists(dest) && !file.rename(dest, old)) {
    stop(sprintf("The build could not move the earlier %s aside; it is unchanged.", dest), call. = FALSE)
  }
  if (!file.rename(tmp, dest)) {
    # The earlier build is put back. If that fails too it is kept where it
    # was moved to, never removed.
    if (dir.exists(old) && !file.rename(old, dest)) {
      stop(sprintf("The build could not move the new build into %s; the earlier build is kept at %s.", dest, old), call. = FALSE)
    }
    stop(sprintf("The build could not move the new build into %s; the earlier build is unchanged.", dest), call. = FALSE)
  }
  # The earlier build goes only now, with the new one in place.
  unlink(old, recursive = TRUE)
  json <- file.path(dest, "portfolio.json")
  message(sprintf("Built %s: %d %s.", json, length(ids), if (length(ids) == 1) "study" else "studies"))
  invisible(json)
}

# Copies a study's folder and checks that every file arrived.
copy_study <- function(from, to) {
  if (!isTRUE(file.copy(from, to, recursive = TRUE))) {
    stop(sprintf("The build could not copy %s; the earlier build is unchanged.", from), call. = FALSE)
  }
  want <- list.files(from, recursive = TRUE, all.files = TRUE, no.. = TRUE)
  got <- list.files(file.path(to, basename(from)), recursive = TRUE, all.files = TRUE, no.. = TRUE)
  if (!setequal(want, got)) {
    stop(sprintf("The build did not copy every file of %s; the earlier build is unchanged.", from), call. = FALSE)
  }
  invisible(TRUE)
}

# A name used in a file path: letters, digits, underscore, dot and dash, not
# starting with a dot, so it cannot be `..`, hidden, or reach another folder.
is_plain_name <- function(x) {
  is.character(x) && length(x) == 1 && !is.na(x) && grepl("^[A-Za-z0-9_-][A-Za-z0-9_.-]*$", x) && !grepl("..", x, fixed = TRUE)
}

# Reads and checks runs/<study>/ before anything is written.
read_published_run <- function(run_dir, doc, study_dir) {
  sid <- doc$id
  rj <- file.path(run_dir, "run.json")
  if (!file.exists(rj)) {
    stop(sprintf("runs/%s has no run.json; run the study again with run_study(\"%s\").", sid, sid), call. = FALSE)
  }
  run <- jsonlite::read_json(rj)
  if (!identical(run$format, RUN_FORMAT) || !identical(run$study_id, sid)) {
    stop(sprintf("runs/%s/run.json is not a run of `%s` in the format this build reads.", sid, sid), call. = FALSE)
  }
  want <- doc$build$treatment_codes
  if (!identical(run$treatment_codes, want)) {
    stop(sprintf("The run in runs/%s was made with treatment codes %s, but study.yaml says %s. Run it again before building.",
                 sid, run$treatment_codes, want), call. = FALSE)
  }
  committed <- file.path(study_dir, "lock.json")
  if (file.exists(committed) && !identical(read_bytes(committed), read_bytes(file.path(run_dir, "lock.json")))) {
    stop(sprintf("runs/%s/lock.json differs from studies/%s/lock.json: the run is not the study's pinned run.", sid, sid), call. = FALSE)
  }
  if (!length(run$tables)) {
    stop(sprintf("runs/%s/run.json lists no tables. Run the study again.", sid), call. = FALSE)
  }
  # Every name used in a file path is checked before any path is built.
  for (t in run$tables) {
    shown <- function(x) if (is.character(x) && length(x) == 1) x else "(not text)"
    if (!(is.character(t$snapshot) && length(t$snapshot) == 1 && is_date(t$snapshot))) {
      stop(sprintf("runs/%s/run.json has a snapshot that is not a YYYY-MM-DD date: `%s`.", sid, shown(t$snapshot)), call. = FALSE)
    }
    if (!(is.character(t$folder) && length(t$folder) == 1 && t$folder %in% LAYER_FOLDERS$path)) {
      stop(sprintf("runs/%s/run.json has a folder that is not a layer folder: `%s`.", sid, shown(t$folder)), call. = FALSE)
    }
    for (k in c("table", "file")) {
      if (!is_plain_name(t[[k]])) {
        stop(sprintf("runs/%s/run.json has a %s name that is not a plain name: `%s`. Use letters, digits, underscore, dot and dash.",
                     sid, k, shown(t[[k]])), call. = FALSE)
      }
    }
  }
  # Ids that differ only in letter case count as the same: on a disk that
  # ignores case their files would be one file.
  snaps <- vapply(run$tables, `[[`, character(1), "snapshot")
  tables <- vapply(run$tables, `[[`, character(1), "table")
  keys <- paste(snaps, tolower(tables))
  for (k in unique(keys[duplicated(keys)])) {
    forms <- unique(tables[keys == k])
    d <- snaps[keys == k][[1]]
    if (length(forms) == 1) {
      stop(sprintf("runs/%s/run.json lists table `%s` twice at snapshot %s; a table id must be unique within a snapshot.",
                   sid, forms, d), call. = FALSE)
    }
    stop(sprintf("runs/%s/run.json lists tables %s at snapshot %s, ids that differ only in letter case; a table id must be unique within a snapshot, whatever its case.",
                 sid, paste0("`", forms, "`", collapse = " and "), d), call. = FALSE)
  }
  # So do file names: two entries with the same snapshot, folder and file
  # name, whatever its case, would be one file, and the second would
  # overwrite the first.
  folders <- vapply(run$tables, `[[`, character(1), "folder")
  files <- vapply(run$tables, `[[`, character(1), "file")
  file_keys <- paste(snaps, folders, tolower(files), sep = "/")
  for (k in unique(file_keys[duplicated(file_keys)])) {
    forms <- unique(files[file_keys == k])
    at <- which(file_keys == k)[[1]]
    where <- file.path("snapshots", snaps[[at]], folders[[at]])
    if (length(forms) == 1) {
      stop(sprintf("runs/%s/run.json lists the file `%s` in %s twice; each table needs a file of its own.",
                   sid, forms, where), call. = FALSE)
    }
    stop(sprintf("runs/%s/run.json lists the files %s in %s, names that differ only in letter case; on a disk that ignores case they would be one file.",
                 sid, paste0("`", forms, "`", collapse = " and "), where), call. = FALSE)
  }
  # Every table is checked against run.json here, before build/<id> is
  # touched, and every file in the run's snapshots folder must be listed, so
  # a changed or unlisted file stops the build with the last build still in
  # place.
  listed <- vapply(run$tables, function(t) file.path(t$snapshot, t$folder, t$file), character(1))
  # Hidden files count too, apart from those in RAW_COPY_IGNORED (.DS_Store),
  # which a Mac's Finder leaves.
  on_disk <- list.files(file.path(run_dir, "snapshots"), recursive = TRUE, all.files = TRUE, no.. = TRUE)
  on_disk <- on_disk[!basename(on_disk) %in% RAW_COPY_IGNORED]
  for (u in setdiff(on_disk, listed)) {
    stop(sprintf("runs/%s/snapshots/%s is not listed in run.json. Run the study again.", sid, u), call. = FALSE)
  }
  for (t in run$tables) {
    rel <- file.path("snapshots", t$snapshot, t$folder, t$file)
    f <- file.path(run_dir, rel)
    if (!file.exists(f)) stop(sprintf("runs/%s is missing %s.", sid, rel), call. = FALSE)
    if (is.null(t$sha256)) {
      stop(sprintf("runs/%s/run.json has no sha256 for %s, so the file cannot be checked. Run the study again.", sid, rel),
           call. = FALSE)
    }
    if (!identical(sha256_file(f), t$sha256)) {
      stop(sprintf("runs/%s/%s does not match the sha256 in run.json. Run the study again.", sid, rel), call. = FALSE)
    }
  }
  list(dir = run_dir, run = run, snapshots = sort(unique(vapply(run$tables, `[[`, character(1), "snapshot"))))
}

# Copies a run's tables into the built study and writes its index.json.
publish_run <- function(pub, doc, dest) {
  run <- pub$run
  snapshots <- list()
  for (d in pub$snapshots) {
    folders <- list()
    for (i in seq_len(nrow(LAYER_FOLDERS))) {
      lf <- LAYER_FOLDERS[i, ]
      tabs <- Filter(function(t) t$snapshot == d && t$folder == lf$path, run$tables)
      if (!length(tabs)) next
      tabs <- tabs[order(vapply(tabs, `[[`, character(1), "table"), method = "radix")]
      entries <- list()
      for (t in tabs) {
        to <- file.path(dest, "snapshots", d, lf$path, paste0(t$table, ".csv"))
        dir.create(dirname(to), recursive = TRUE, showWarnings = FALSE)
        if (!isTRUE(file.copy(file.path(pub$dir, "snapshots", d, t$folder, t$file), to))) {
          stop(sprintf("The build could not copy %s at %s; the earlier build is unchanged.", t$table, d), call. = FALSE)
        }
        sha <- sha256_file(to)
        # Checked once more after the copy; read_published_run() has already
        # checked the file in the run.
        if (!identical(sha, t$sha256)) {
          stop(sprintf("%s at %s does not match the sha256 in run.json. Run the study again.", t$table, d), call. = FALSE)
        }
        e <- list(
          id = t$table,
          file = paste0(t$table, ".csv"),
          label = if (t$table %in% names(TABLE_LABELS)) TABLE_LABELS[[t$table]] else t$table,
          rows = t$rows,
          columns = as.list(unlist(t$columns)),
          bytes = file.size(to),
          sha256 = sha
        )
        if (!is.null(t$source_id) && !identical(t$source_id, t$table)) e$source_id <- t$source_id
        entries[[length(entries) + 1]] <- e
      }
      folders[[length(folders) + 1]] <- list(id = lf$id, path = lf$path, label = lf$label, tables = entries)
    }
    snapshots[[length(snapshots) + 1]] <- list(date = d, folders = folders)
  }
  note <- if (identical(run$treatment_codes, "held")) {
    "Simulated with sim.data from the study's seed; treatment arms are shown as Blinded because the study's treatment codes are held."
  } else {
    "Simulated with sim.data from the study's seed; treatment codes are released, so treatment arms are shown."
  }
  index <- list(
    format = INDEX_FORMAT,
    study_id = doc$id,
    name = doc$study$title,
    source = list(note = note),
    snapshots = snapshots
  )
  write_text(json_text(index), file.path(dest, "index.json"))
  invisible(file.path(dest, "index.json"))
}

portfolio_problems <- function(pf, id) {
  if (!is_object(pf)) return("The file must be a set of named parts (a YAML mapping).")
  out <- character()
  known <- c("format", "id", "title", "description", "studies")
  for (k in c("format", "id", "title", "studies")) {
    if (is.null(pf[[k]])) {
      out <- c(out, sprintf("The file has no `%s`, which every portfolio needs.", k))
    }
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
  if (!is.null(pf$title) && !(is_kind(pf$title, "string") && nzchar(trimws(pf$title)))) {
    out <- c(out, "`title` must be text, and not empty.")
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
    return(list(note = "Not built from a git repository."))
  }
  status <- run("status", "--porcelain", "--untracked-files=normal")
  list(commit = commit[[1]], dirty = length(status) > 0)
}
