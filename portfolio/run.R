# run_study(): runs one study and writes its tables.
#
#   source("portfolio/run.R")
#   run_study("demo-301")
#
# What a run does, in order:
#   1. checks studies/<id>/study.yaml with check_study(), and the study's copy
#      of sim.data's workflows (workflows/1_raw) against its SOURCE.json;
#   2. simulates the study with sim.data from its seed, using that copy, and
#      cuts it at each date in build.snapshots;
#   3. writes a sha256 of every raw table at every snapshot to lock.json,
#      taken from the table's CSV bytes BEFORE any arm is hidden, so the lock
#      is the same whether treatment codes are held or released;
#   4. when treatment codes are held, replaces every treatment arm value with
#      "Blinded" (ARM_COLUMNS below), and stops if a real arm value still
#      shows anywhere it would write;
#   5. runs the later layers (2 to 5), when the study has them, through workr:
#      one RunProject() call per layer folder, in sorted order (run_layers());
#   6. writes runs/<id>/snapshots/<YYYY-MM-DD>/<folder>/<Table>.csv,
#      runs/<id>/lock.json and runs/<id>/run.json. run.json lists every table
#      written, raw and later layers, with its rows, columns and sha256.
#      lock.json stays the raw tables' lock and nothing else.
#
# runs/ is ignored by git: raw tables are never committed. The study's
# committed lock (studies/<id>/lock.json) is the lock of the pinned run; the
# run says whether its lock matches it.
#
# sim.data is found, in order: an installed package, the folder named by the
# environment variable SIM_DATA_PATH, .deps/sim.data. It must be at the commit
# the study's SOURCE.json names.
#
# Run it from the repository's top folder. Needs yaml, jsonlite, digest and
# workr; sim.data needs DBI and duckdb; loading a clone needs pkgload.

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
  source(file.path(here, "raw_copy.R"), local = globalenv())
  source(file.path(here, "steps.R"), local = globalenv())
  assign(".portfolio_root", dirname(here), envir = globalenv())
})

LOCK_FORMAT <- "study.portfolio/lock/1"
RUN_FORMAT <- "study.portfolio/run/1"
BLINDED <- "Blinded"

# Where treatment arms appear in sim.data's raw tables, read from sim.data's
# workflows at the pinned commit: only Raw_Randomization's `arm` column
# (sim.data's own extra column). The event log and the step trace hold no
# arm, and a run does not write them. If sim.data adds an arm elsewhere, the
# run stops (see blind_tables()) until it is listed here.
ARM_COLUMNS <- list(Raw_Randomization = "arm")

# Every layer folder a study can have, in run order, with the id and label
# the built index uses. The one list of folders: the run, the layer check and
# the build all read it.
LAYER_FOLDERS <- data.frame(
  path = c("1_raw", "2_standard/2_1_sdtm", "2_standard/2_2_operations", "3_adam",
           "4_reporting/4_1_ard", "4_reporting/4_2_metrics", "4_reporting/4_3_results", "5_displays"),
  id = c("raw", "sdtm", "operations", "adam", "ard", "metrics", "results", "displays"),
  label = c("1 Raw", "2.1 SDTM", "2.2 Operations", "3 ADaM", "4.1 ARD", "4.2 Metrics", "4.3 Results", "5 Displays"),
  stringsAsFactors = FALSE
)

`%||%` <- function(a, b) if (is.null(a)) b else a

#' Run one study.
#'
#' @param id The study's id: its folder in studies/.
#' @param out The folder to write into. <out>/<id>/ is replaced.
#' @param treatment_codes "held" or "released". NULL takes the study's
#'   build.treatment_codes.
#' @param root The folder holding studies/ (the repository's top folder).
#' @param quiet When TRUE, print nothing.
#' @return Invisibly, a list: the run folder, the lock, the treatment codes,
#'   whether the lock matches the study's committed lock.json, and `tables`:
#'   every table written, as it was in memory before it became CSV, by
#'   snapshot and then by name.
run_study <- function(id, out = "runs", treatment_codes = NULL, root = .portfolio_root, quiet = FALSE) {
  say <- function(...) if (!quiet) cat(..., sep = "")
  study_dir <- file.path(root, "studies", id)
  path <- file.path(study_dir, "study.yaml")
  if (!file.exists(path)) {
    stop(sprintf("There is no study called `%s`: studies/%s/study.yaml does not exist.", id, id), call. = FALSE)
  }
  check_study(path)
  doc <- read_study_yaml(path)
  if (!identical(doc$origin, "simulated")) {
    stop(sprintf("`%s` is a public study. This version runs simulated studies only.", id), call. = FALSE)
  }
  codes <- treatment_codes %||% doc$build$treatment_codes
  if (!is.character(codes) || length(codes) != 1 || !codes %in% c("held", "released")) {
    stop("`treatment_codes` must be \"held\" or \"released\".", call. = FALSE)
  }

  workflows <- file.path(study_dir, "workflows")
  raw_dir <- file.path(workflows, "1_raw")
  src <- check_raw_copy(raw_dir)
  pinned <- doc$build$packages$sim.data
  if (!is.null(pinned) && !identical(pinned, src$commit)) {
    stop(sprintf("study.yaml pins sim.data at %s, but workflows/1_raw was copied at %s. They must be the same commit.",
                 pinned, src$commit), call. = FALSE)
  }
  sd <- load_sim_data(src$commit)

  args <- study_to_ds_args(doc)
  # sim.data reads these itself; each must pass the plain YAML rule first.
  raw_yaml <- list.files(raw_dir, pattern = "\\.ya?ml$", recursive = TRUE)
  for (f in raw_yaml) checked_yaml_text(file.path(raw_dir, f), paste0("1_raw/", f, " workflow"))
  wf <- sd$ds_workflows(raw_dir)
  run <- sd$ds_run(args$params, seed = args$seed, workflows = wf)
  on.exit(sd$ds_close(run), add = TRUE)
  dates <- vapply(doc$build$snapshots, as.character, character(1))
  snaps <- sd$ds_snapshots(run, dates, engine_columns = TRUE)

  # Lock: checksums of the raw tables exactly as sim.data gave them.
  lock_tables <- list()
  csv <- list()
  for (d in names(snaps)) {
    tabs <- snaps[[d]][sort_c(names(snaps[[d]]))]
    snaps[[d]] <- tabs
    csv[[d]] <- lapply(tabs, table_csv)
    for (t in names(tabs)) {
      lock_tables[[length(lock_tables) + 1]] <- list(
        table = t, snapshot = d, rows = nrow(tabs[[t]]), columns = ncol(tabs[[t]]),
        sha256 = sha256_text(csv[[d]][[t]])
      )
    }
  }
  lock <- list(
    format = LOCK_FORMAT,
    study_id = doc$id,
    seed = doc$seed,
    sim_data = c(list(repository = src$repository, commit = src$commit),
                 if (!is.null(src$tag)) list(tag = src$tag), list(tree = src$tree)),
    tables = lock_tables
  )

  # Hide the arms, then run the later layers on what is left.
  arm_values <- character()
  if (identical(codes, "held")) {
    b <- blind_tables(snaps)
    snaps <- b$snapshots
    arm_values <- b$arm_values
    for (d in names(snaps)) for (t in names(ARM_COLUMNS)) csv[[d]][[t]] <- table_csv(snaps[[d]][[t]])
  }
  written <- list()
  for (d in names(snaps)) {
    for (t in names(snaps[[d]])) {
      written[[length(written) + 1]] <- list(snapshot = d, folder = "1_raw", table = t,
                                             data = snaps[[d]][[t]], csv = csv[[d]][[t]])
    }
    layers <- run_layers(workflows, snaps[[d]], quiet = TRUE)
    for (folder in names(layers)) {
      for (t in names(layers[[folder]])) {
        res <- layers[[folder]][[t]]
        if (!is.data.frame(res)) {
          say(sprintf("Note: %s in %s is not a table; it is not written.\n", t, folder))
          next
        }
        written[[length(written) + 1]] <- list(snapshot = d, folder = folder, table = t,
                                               data = res, csv = table_csv(res))
      }
    }
  }

  run_json <- list(
    format = RUN_FORMAT,
    study_id = doc$id,
    treatment_codes = codes,
    snapshots = as.list(names(snaps)),
    tables = lapply(written, function(w) list(
      snapshot = w$snapshot, folder = w$folder, table = w$table, file = paste0(w$table, ".csv"),
      rows = nrow(w$data), columns = as.list(names(w$data)), sha256 = sha256_text(w$csv)
    ))
  )
  lock_text <- json_text(lock)
  run_text <- json_text(run_json)

  # Nothing that shows a real arm is written when codes are held.
  for (v in arm_values) {
    for (w in written) {
      if (grepl(v, w$csv, fixed = TRUE)) {
        stop(sprintf("The arm value `%s` still shows in %s at %s after blinding. The run stopped and wrote nothing; add the column to ARM_COLUMNS.",
                     v, w$table, w$snapshot), call. = FALSE)
      }
    }
    if (grepl(v, lock_text, fixed = TRUE) || grepl(v, run_text, fixed = TRUE)) {
      stop(sprintf("The arm value `%s` shows in lock.json or run.json. The run stopped and wrote nothing.", v), call. = FALSE)
    }
  }

  dest <- file.path(out, id)
  if (dir.exists(dest)) unlink(dest, recursive = TRUE)
  for (w in written) {
    f <- file.path(dest, "snapshots", w$snapshot, w$folder, paste0(w$table, ".csv"))
    dir.create(dirname(f), recursive = TRUE, showWarnings = FALSE)
    write_text(w$csv, f)
  }
  write_text(lock_text, file.path(dest, "lock.json"))
  write_text(run_text, file.path(dest, "run.json"))

  committed <- file.path(study_dir, "lock.json")
  matches <- if (file.exists(committed)) identical(read_bytes(committed), charToRaw(enc2utf8(lock_text))) else NA

  say(sprintf("Ran %s: seed %s, sim.data %s, %d raw tables at %d snapshots, treatment codes %s.\n",
              doc$id, format(doc$seed), substr(src$commit, 1, 7), length(snaps[[1]]), length(snaps), codes))
  for (d in names(snaps)) {
    say("\n", d, "\n")
    for (e in Filter(function(e) e$snapshot == d, lock_tables)) {
      say(sprintf("  %-20s %7d rows %3d columns  sha256 %s\n", e$table, e$rows, e$columns, e$sha256))
    }
    for (w in Filter(function(w) w$snapshot == d && w$folder != "1_raw", written)) {
      say(sprintf("  %-20s %7d rows %3d columns  sha256 %s  (%s)\n", w$table, nrow(w$data), ncol(w$data),
                  sha256_text(w$csv), w$folder))
    }
  }
  say(sprintf("\nWrote %s: %d tables, lock.json and run.json.\n", dest, length(written)))
  say(if (is.na(matches)) sprintf("There is no studies/%s/lock.json to compare with.\n", id)
      else if (matches) sprintf("lock.json matches studies/%s/lock.json.\n", id)
      else sprintf("lock.json DIFFERS from studies/%s/lock.json.\n", id))
  tables <- list()
  for (w in written) tables[[w$snapshot]][[w$table]] <- w$data
  invisible(list(path = dest, lock = lock, treatment_codes = codes, matches_committed_lock = matches,
                 tables = tables))
}

# STOPGAP, to be removed when sim.data gains its own reader of study.yaml
# (ds_config(), planned for sim.data 0.5.0). Turns the study file's seed and
# its protocol, conduct and findings parts into ds_run() arguments. The three
# parts use sim.data's own setting names, so they are merged into one list;
# sim.data refuses any name it does not know.
study_to_ds_args <- function(doc) {
  parts <- c("protocol", "conduct", "findings")
  params <- list()
  for (p in parts) {
    for (nm in names(doc[[p]])) {
      if (!is.null(params[[nm]])) {
        stop(sprintf("The setting `%s` is given more than once in protocol, conduct and findings.", nm), call. = FALSE)
      }
      v <- doc[[p]][[nm]]
      if (inherits(v, "Date")) v <- format(v, "%Y-%m-%d")
      params[[nm]] <- v
    }
  }
  list(params = params, seed = doc$seed)
}

# Finds sim.data and returns its namespace. Order: an installed package, the
# folder named by SIM_DATA_PATH, .deps/sim.data. A copy already loaded in this
# R session is used as it is. A clone must be at `commit`.
load_sim_data <- function(commit, root = .portfolio_root) {
  if (!isNamespaceLoaded("sim.data")) {
    env <- Sys.getenv("SIM_DATA_PATH")
    deps <- file.path(root, ".deps", "sim.data")
    if (nzchar(system.file(package = "sim.data"))) {
      loadNamespace("sim.data")
    } else if (nzchar(env) && dir.exists(env)) {
      pkgload::load_all(env, quiet = TRUE, export_all = FALSE, helpers = FALSE, attach = FALSE)
    } else if (dir.exists(deps)) {
      pkgload::load_all(deps, quiet = TRUE, export_all = FALSE, helpers = FALSE, attach = FALSE)
    } else {
      stop("sim.data was not found. Install it, set SIM_DATA_PATH to a clone of it, or put a clone at .deps/sim.data (see README: Running locally).", call. = FALSE)
    }
  }
  path <- getNamespaceInfo("sim.data", "path")
  head <- suppressWarnings(tryCatch(
    system2("git", c("-C", shQuote(path), "rev-parse", "HEAD"), stdout = TRUE, stderr = FALSE),
    error = function(e) character()
  ))
  found <- if (length(head) == 1 && is.null(attr(head, "status"))) head else utils::packageDescription("sim.data")$RemoteSha
  if (!is.null(found) && !identical(found, commit)) {
    stop(sprintf("The sim.data found is at commit %s, but this study needs %s. Check out that commit, or point SIM_DATA_PATH at a clone that has it.",
                 substr(found, 1, 7), substr(commit, 1, 7)), call. = FALSE)
  }
  asNamespace("sim.data")
}

# Replaces every arm value with "Blinded" in the columns ARM_COLUMNS lists.
# Returns the snapshots and the real arm values found, which the run then
# looks for in everything it writes.
blind_tables <- function(snapshots) {
  values <- character()
  for (d in names(snapshots)) {
    for (t in names(ARM_COLUMNS)) {
      df <- snapshots[[d]][[t]]
      for (col in ARM_COLUMNS[[t]]) {
        if (is.null(df) || !col %in% names(df)) {
          stop(sprintf("Treatment codes are held, but %s has no column `%s` to blind. sim.data has changed: update ARM_COLUMNS.", t, col), call. = FALSE)
        }
        v <- df[[col]]
        values <- union(values, unique(as.character(v[!is.na(v)])))
        df[[col]][!is.na(v)] <- BLINDED
      }
      snapshots[[d]][[t]] <- df
    }
  }
  list(snapshots = snapshots, arm_values = setdiff(values, BLINDED))
}

#' Run the later layers (2 to 5) of a study through workr.
#'
#' One workr::RunProject() call per top folder of `dir` whose name starts
#' with 2 to 5, in sorted order:
#'   - a folder with subfolders (2_standard, 4_reporting) is the project, and
#'     its subfolders are its phases: RunProject(<dir>/<folder>, lData);
#'   - a folder with no subfolders (3_adam, 5_displays) is one phase of `dir`:
#'     RunProject(<dir>, lData, strPhases = <folder>).
#' Each call gets the raw tables and every result made before it. A result is
#' named by workr from its workflow's meta: "<Type>_<ID>" (SDTM_DM).
#'
#' workr itself does not catch a repeated result name: the later result
#' silently replaces the earlier one. So before anything runs, every
#' workflow's result name is read and the run stops if a name is used twice,
#' or is the name of a raw table; each call's results are checked again as
#' they are added. Names that differ only in letter case count as the same:
#' on a disk that ignores case their files would be one file, and the second
#' would overwrite the first.
#'
#' @param dir A study's workflows folder.
#' @param lData The raw tables, named.
#' @return A list named by folder path (as in LAYER_FOLDERS), each a named
#'   list of results. Empty when the study has no later layers.
run_layers <- function(dir, lData, quiet = TRUE) {
  plan <- layer_plan(dir, names(lData))
  out <- list()
  for (layer in plan$layers) {
    phases <- plan$phases[[layer]]
    call <- function() {
      if (length(phases)) workr::RunProject(file.path(dir, layer), lData = lData)
      else workr::RunProject(dir, lData = lData, strPhases = layer)
    }
    res <- if (quiet) withCallingHandlers(call(), message = function(m) {
      if (!grepl("^\\[(WARN|ERROR|FATAL)\\]", conditionMessage(m))) invokeRestart("muffleMessage")
    }) else call()
    for (ph in names(res)) {
      folder <- if (length(phases)) file.path(layer, ph) else layer
      # Names that differ only in letter case clash too: on a disk that
      # ignores case their files would be one file.
      clash <- names(res[[ph]])[tolower(names(res[[ph]])) %in% tolower(names(lData))]
      if (length(clash)) {
        taken_as <- names(lData)[match(tolower(clash[[1]]), tolower(names(lData)))]
        if (identical(taken_as, clash[[1]])) {
          stop(sprintf("The result name `%s` from %s is already taken. The run stopped.", clash[[1]], folder), call. = FALSE)
        }
        stop(sprintf("The result name `%s` from %s differs only in letter case from `%s`, which is already taken. The run stopped.",
                     clash[[1]], folder, taken_as), call. = FALSE)
      }
      lData <- c(lData, res[[ph]])
      out[[folder]] <- res[[ph]]
    }
  }
  out
}

# Reads the layer folders and every workflow's result name before anything
# runs, and stops with every problem: a folder not in LAYER_FOLDERS, workflow
# files workr would not run, a YAML file the plain YAML rule refuses
# (schema/yaml_guard.R), a text value workr would run as R code (see
# runs_as_code()), a result name used twice or already a raw table, whatever
# its letter case.
layer_plan <- function(dir, taken = character()) {
  top <- if (dir.exists(dir)) sort_c(list.dirs(dir, full.names = FALSE, recursive = FALSE)) else character()
  layers <- top[grepl("^[2-5]_", top)]
  problems <- character()
  phases <- list()
  # Keyed by the lower-cased name: where it was seen, and how it was written.
  names_seen <- stats::setNames(rep("raw table", length(taken)), tolower(taken))
  forms_seen <- stats::setNames(taken, tolower(taken))
  is_wf <- function(f) grepl("\\.ya?ml$", f) & !grepl("^_", basename(f))
  for (layer in layers) {
    subs <- sort_c(list.dirs(file.path(dir, layer), full.names = FALSE, recursive = FALSE))
    phases[[layer]] <- subs
    loose <- list.files(file.path(dir, layer))
    loose <- loose[is_wf(loose) & !dir.exists(file.path(dir, layer, loose))]
    if (length(subs) && length(loose)) {
      problems <- c(problems, sprintf("%s has subfolders and also workflow files of its own (%s); workr would not run those files.",
                                      layer, paste(loose, collapse = ", ")))
    }
    folders <- if (length(subs)) file.path(layer, subs) else layer
    for (folder in folders) {
      if (!folder %in% LAYER_FOLDERS$path) {
        problems <- c(problems, sprintf("`%s` is not a layer folder. Use one of: %s.", folder,
                                        paste(LAYER_FOLDERS$path[-1], collapse = ", ")))
        next
      }
      # Every YAML file workr may read here, its phase settings (_config.yaml)
      # too, must pass the plain YAML rule before workr parses it.
      files <- sort_c(list.files(file.path(dir, folder), recursive = TRUE))
      texts <- list()
      for (f in files[grepl("\\.ya?ml$", files)]) {
        text <- tryCatch(checked_yaml_text(file.path(dir, folder, f), "workflow"), yaml_refused = function(e) e)
        if (inherits(text, "yaml_refused")) {
          problems <- c(problems, sprintf("%s: %s", file.path(folder, f), conditionMessage(text)))
          next
        }
        texts[[f]] <- text
        parsed <- tryCatch(yaml::yaml.load(text, eval.expr = FALSE), error = function(e) NULL)
        code <- runs_as_code(parsed)
        if (length(code)) {
          problems <- c(problems, sprintf("%s holds a text that workr would run as R code: `%s`. A value may not start with expr( or exprs(.",
                                          file.path(folder, f), code[[1]]))
        }
      }
      files <- files[dirname(files) == "."]
      for (f in files[is_wf(files)]) {
        if (is.null(texts[[f]])) next
        meta <- tryCatch(yaml::yaml.load(texts[[f]], eval.expr = FALSE)$meta, error = function(e) NULL)
        where <- file.path(folder, f)
        if (is.null(meta$Type) || is.null(meta$ID)) {
          problems <- c(problems, sprintf("%s has no meta Type and ID, so its result has no name.", where))
          next
        }
        nm <- paste(meta$Type, meta$ID, sep = "_")
        key <- tolower(nm)
        if (!key %in% names(names_seen)) {
          names_seen[[key]] <- where
          forms_seen[[key]] <- nm
        } else if (identical(forms_seen[[key]], nm)) {
          problems <- c(problems, sprintf("The result name `%s` is used twice: by %s and by %s. Each workflow's Type and ID must make a name no other workflow or raw table has.",
                                          nm, names_seen[[key]], where))
        } else {
          problems <- c(problems, sprintf("The result names `%s` (by %s) and `%s` (by %s) differ only in letter case; on a disk that ignores case they would be one file. Each workflow's Type and ID must make a name no other workflow or raw table has, whatever its case.",
                                          forms_seen[[key]], names_seen[[key]], nm, where))
        }
      }
    }
  }
  if (length(problems)) {
    stop(paste0("The layers in ", dir, " cannot run:", paste0("\n- ", problems, collapse = "")), call. = FALSE)
  }
  list(layers = layers, phases = phases)
}

# The text values in `x`, a parsed workflow file, that workr would run as R
# code. workr 1.1.0's RunStep() evaluates a text parameter that, after white
# space, starts with expr(, exprs(, rlang::expr( or rlang::exprs(. Every value
# at every level is looked at, not only a step's params, so nothing moved
# elsewhere in the file slips by. Names are not looked at: workr runs values.
runs_as_code <- function(x) {
  if (is.list(x)) return(unlist(lapply(unname(x), runs_as_code), use.names = FALSE))
  if (!is.character(x)) return(character())
  x[!is.na(x) & grepl("^(rlang::)?exprs?\\(", trimws(x, which = "left"))]
}

#' A table as CSV text, the same bytes on every machine.
#'
#' Columns in the table's order; a header of column names; dates as
#' YYYY-MM-DD; date-times as YYYY-MM-DDTHH:MM:SSZ in UTC; whole numbers as
#' digits; other numbers to 15 significant digits, never in e-notation, with
#' no trailing zeros; TRUE/FALSE as true/false; NA
#' as an empty field; an empty string as "". A field is quoted when it holds
#' a comma, a double quote or a line break, with quotes doubled. UTF-8, "\n"
#' line ends, a final "\n".
table_csv <- function(df) {
  quote <- function(v) {
    need <- grepl("[\",\r\n]", v)
    v[need] <- paste0("\"", gsub("\"", "\"\"", v[need], fixed = TRUE), "\"")
    v
  }
  cols <- lapply(df, function(x) {
    if (inherits(x, "Date")) v <- format(x, "%Y-%m-%d")
    else if (inherits(x, "POSIXt")) v <- format(as.POSIXct(x), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
    else if (is.factor(x)) v <- quote(enc2utf8(as.character(x)))
    else if (is.logical(x)) v <- ifelse(x, "true", "false")
    else if (is.integer(x)) v <- as.character(x)
    else if (is.numeric(x)) v <- trimws(formatC(x, digits = 15, format = "fg"))
    else {
      v <- quote(enc2utf8(as.character(x)))
      v[!is.na(x) & v == ""] <- "\"\""
    }
    v[is.na(x)] <- ""
    v
  })
  header <- paste(quote(enc2utf8(names(df))), collapse = ",")
  body <- if (nrow(df)) do.call(paste, c(unname(cols), sep = ",")) else character()
  paste0(paste(c(header, body), collapse = "\n"), "\n")
}

json_text <- function(x) {
  txt <- jsonlite::toJSON(x, auto_unbox = TRUE, pretty = 2, digits = NA, null = "null")
  paste0(gsub("\r\n", "\n", txt), "\n")
}

write_text <- function(text, path) {
  con <- file(path, open = "wb")
  on.exit(close(con))
  writeBin(charToRaw(enc2utf8(text)), con)
  invisible(path)
}

read_bytes <- function(path) readBin(path, "raw", file.size(path))
