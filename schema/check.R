# check_study(): checks a study.yaml against schema/study.schema.json.
#
# Use it from R:
#   source("schema/check.R")
#   check_study("studies/demo-301/study.yaml")
#
# or from a terminal, for one file or many:
#   Rscript schema/check.R studies/demo-301/study.yaml examples/valid/*.yaml
#
# The rules come from the schema file itself: this script reads it and applies
# the JSON Schema keywords listed in SUPPORTED_KEYWORDS below. Three rules that
# JSON Schema cannot say are written here by hand: snapshots in date order, the
# id matching the folder when the file is studies/<id>/study.yaml, and
# `protocol.study_id`, when given, equal to the id.
#
# Before the yaml package reads a file, it must pass the plain YAML rule of
# yaml_guard.R (sourced below): no anchors, aliases, tags, merge keys,
# complex keys, directives or second documents, within a size and a depth
# limit. It is sim.data's rule for its own study files.
#
# Needs the R packages yaml and jsonlite.

# The folder this script sits in, found when it is sourced or run by Rscript.
.check_dir <- local({
  dir <- NULL
  for (i in rev(seq_len(sys.nframe()))) {
    f <- sys.frame(i)$ofile
    if (!is.null(f)) {
      dir <- dirname(normalizePath(f))
      break
    }
  }
  if (is.null(dir)) {
    arg <- grep("^--file=", commandArgs(trailingOnly = FALSE), value = TRUE)
    if (length(arg)) dir <- dirname(normalizePath(sub("^--file=", "", arg[[1]])))
  }
  if (is.null(dir)) dir <- normalizePath("schema", mustWork = FALSE)
  dir
})

source(file.path(.check_dir, "yaml_guard.R"), local = environment())

# The JSON Schema keywords this check applies. Annotations are read and
# ignored. A test fails if the schema uses any keyword missing from both lists,
# so the schema cannot gain a rule the check does not enforce.
SUPPORTED_KEYWORDS <- c(
  "type", "required", "properties", "additionalProperties", "enum", "const",
  "pattern", "minLength", "minItems", "uniqueItems", "items", "format",
  "allOf", "if", "then", "not", "anyOf"
)
ANNOTATION_KEYWORDS <- c("$schema", "$comment", "title", "description", "examples")

# Reasons added to the conditional rules (origin simulated or public), so each
# refusal says why. Keys are "<origin>.<part>".
.condition_reasons <- c(
  "simulated.seed" = "every raw table is drawn from it",
  "simulated.build" = "it says which snapshots to cut and whether the treatment arms are held",
  "simulated.source" = "its data is made by sim.data, not taken from a published source",
  "public.source" = "it names the repository, commit, license and starts_at, so the data cannot move",
  "public.seed" = "its data comes from its source, not from a simulation",
  "public.conduct" = "conduct settings are for simulated studies",
  "public.findings" = "planted findings are for simulated studies"
)

#' Read the study schema.
study_schema <- function(path = file.path(.check_dir, "study.schema.json")) {
  jsonlite::read_json(path, simplifyVector = FALSE)
}

#' Read a YAML file, keeping lists (sequences) apart from single values. The
#' file must pass the plain YAML rule first (checked_yaml_text()); `what`
#' names it in a refusal. A study file (`what = "study"`) must also pass the
#' seed rule (seed_problem()), checked from the text before the seed is used.
read_study_yaml <- function(path, what = "study") {
  keep_seq <- function(x) {
    x <- as.list(x)
    attr(x, "yaml_seq") <- TRUE
    x
  }
  text <- checked_yaml_text(path, what)
  warnings <- character()
  value <- withCallingHandlers(
    yaml::yaml.load(text, eval.expr = FALSE, handlers = list(seq = keep_seq)),
    warning = function(w) {
      warnings <<- c(warnings, conditionMessage(w))
      invokeRestart("muffleWarning")
    }
  )
  if (identical(what, "study")) {
    problem <- seed_problem(text, value)
    if (nzchar(problem)) {
      stop(structure(class = c("seed_refused", "yaml_refused", "error", "condition"),
                     list(message = problem, call = NULL)))
    }
  }
  attr(value, "read_warnings") <- warnings
  value
}

# ---- The seed rule -----------------------------------------------------------
#
# sim.data reads a study file by YAML 1.2 rules; the yaml package here reads
# it by YAML 1.1 rules. For some unquoted values the two differ silently:
# `seed: 017` is 15 here and 17 in sim.data, `seed: 1e3` is a text here and a
# number there. The same file must give the same study in both, so the seed
# is checked as it is written, not as it is read: it passes only as an
# unquoted whole number in plain digits (an optional minus, no leading zero,
# no plus and no -0, from -2147483647 to 2147483647), or as a text in single or
# double quotes on its own line, with no backslash inside double quotes.
# Other study settings are not checked here.

SEED_MAX <- 2147483647

# The seed's line must be found, as `seed: <value>` at the start of a line.
seed_key_pattern <- "^seed[ \t]*:([ \t]|$)"
# The value after the colon, with an optional comment after it.
seed_whole_pattern <- "^[ \t]+(0|-?[1-9][0-9]*)([ \t]+#.*)?[ \t]*$"
# No backslash inside double quotes: an escape is not surely read alike.
seed_double_pattern <- "^[ \t]+\"[^\"\\\\]*\"([ \t]+#.*)?[ \t]*$"
seed_single_pattern <- "^[ \t]+'([^']|'')*'([ \t]+#.*)?[ \t]*$"

#' The problem with a study file's seed, as one sentence, or "" for none.
#'
#' @param text The file's text, as checked_yaml_text() gives it.
#' @param doc The file as the yaml package read that text.
seed_problem <- function(text, doc) {
  if (!is.list(doc) || !("seed" %in% names(doc))) return("")
  lines <- sub("\r$", "", strsplit(text, "\n", fixed = TRUE)[[1]])
  hits <- grep(seed_key_pattern, lines)
  not_found <- paste(
    "The study file has a seed, but not as one line `seed: <value>` at the start of a line;",
    "write it that way, as a plain whole number or as a quoted string."
  )
  if (length(hits) != 1L) return(not_found)
  value <- sub(seed_key_pattern, "\\1", lines[[hits]])
  whole <- grepl(seed_whole_pattern, value)
  ok <- (whole && abs(as.numeric(sub(seed_whole_pattern, "\\1", value))) <= SEED_MAX) ||
    grepl(seed_double_pattern, value) || grepl(seed_single_pattern, value)
  if (!ok) {
    shown <- trimws(sub("[ \t]+#.*$", "", value))
    return(sprintf(paste(
      "Line %d of the study file gives the seed as %s, which sim.data and this project may read differently;",
      "write it as a plain whole number from -2147483647 to 2147483647 with no leading zero, or write it as a quoted string."
    ), hits, if (nzchar(shown)) paste0("`", shown, "`") else "no value"))
  }
  # That line must be the seed the yaml package read: with its value swapped
  # for a probe, the file must read with the probe as its seed. A line that
  # only looks like one (inside a quoted text, say) fails this.
  probe <- "study.portfolio seed probe"
  lines[[hits]] <- paste0("seed: \"", probe, "\"")
  probed <- tryCatch(suppressWarnings(yaml::yaml.load(paste0(lines, collapse = "\n"), eval.expr = FALSE)),
                     error = function(e) NULL)
  if (identical(doc$seed, probe) || !is.list(probed) || !identical(probed$seed, probe)) return(not_found)
  ""
}

#' The problems in one study.yaml, each as a plain sentence.
#'
#' @return A character vector, empty when the file passes.
study_problems <- function(path, schema = study_schema()) {
  if (!file.exists(path)) {
    return(sprintf("There is no file at %s.", path))
  }
  doc <- tryCatch(read_study_yaml(path), error = function(e) e)
  if (inherits(doc, "yaml_refused")) {
    return(conditionMessage(doc))
  }
  if (inherits(doc, "error")) {
    return(sprintf("The file is not valid YAML: %s.", sub("[.]$", "", conditionMessage(doc))))
  }
  if (!is_object(doc) || length(doc) == 0) {
    return("The file must be a set of named parts (a YAML mapping), starting with format, id and origin.")
  }
  problems <- validate_node(doc, schema, character())
  problems <- c(
    problems, check_snapshot_order(doc), check_id_folder(doc, path),
    check_protocol_study_id(doc)
  )
  unique(problems)
}

#' Check one study.yaml.
#'
#' @param path Path to the file.
#' @param error When TRUE (the default), stop with every problem listed. When
#'   FALSE, return the problems as a character vector instead.
#' @return Invisibly TRUE when the file passes.
check_study <- function(path, error = TRUE, schema = study_schema()) {
  problems <- study_problems(path, schema)
  if (!length(problems)) {
    return(invisible(TRUE))
  }
  if (!error) {
    return(problems)
  }
  msg <- paste0(
    path, " has ", length(problems), if (length(problems) == 1) " problem:" else " problems:",
    paste0("\n- ", problems, collapse = "")
  )
  stop(structure(
    class = c("study_check_error", "error", "condition"),
    list(message = msg, call = NULL, problems = problems)
  ))
}

# ---- Value kinds -------------------------------------------------------------

is_seq <- function(x) is.list(x) && isTRUE(attr(x, "yaml_seq"))

is_object <- function(x) {
  is.list(x) && !is_seq(x) &&
    (length(x) == 0 || (!is.null(names(x)) && all(nzchar(names(x)))))
}

is_scalar <- function(x) is.atomic(x) && length(x) == 1

is_kind <- function(x, type) {
  switch(type,
    object = is_object(x),
    array = is_seq(x),
    string = is_scalar(x) && is.character(x) && !is.na(x),
    integer = is_scalar(x) && is.numeric(x) && !is.na(x) && is.finite(x) && x == round(x),
    number = is_scalar(x) && is.numeric(x) && !is.na(x) && is.finite(x),
    boolean = is_scalar(x) && is.logical(x) && !is.na(x),
    null = is.null(x),
    stop("The schema names a type this check does not know: ", type, call. = FALSE)
  )
}

kind_words <- c(
  object = "a set of named settings", array = "a list", string = "text",
  integer = "a whole number", number = "a number", boolean = "true or false",
  null = "empty"
)

show_value <- function(x) {
  if (is.null(x)) return("empty")
  if (is.list(x)) return(if (is_seq(x)) "a list" else "a set of settings")
  if (length(x) != 1) return("several values")
  if (is.na(x)) return("unreadable")
  paste0("`", format(x, scientific = FALSE, trim = TRUE), "`")
}

# ---- Where a value sits, in words --------------------------------------------

dotted <- function(path) paste(path, collapse = ".")

# "The file" or "The `build` part", for messages about a whole object.
object_words <- function(path) {
  if (!length(path)) "The file" else sprintf("The `%s` part", dotted(path))
}

item_words <- function(path) {
  # path like c("build", "snapshots", "[2]")
  last <- path[length(path)]
  if (grepl("^\\[[0-9]+\\]$", last)) {
    sprintf("Item %s of `%s`", gsub("[^0-9]", "", last), dotted(path[-length(path)]))
  } else {
    sprintf("`%s`", dotted(path))
  }
}

# ---- The schema walk ---------------------------------------------------------

validate_node <- function(x, schema, path) {
  out <- character()

  # type
  if (!is.null(schema$type)) {
    types <- unlist(schema$type)
    ok <- any(vapply(types, function(t) is_kind(x, t), logical(1)))
    if (!ok) {
      if ("integer" %in% types && is.integer(x) && length(x) == 1 && is.na(x)) {
        return(sprintf("%s is a number too large to read exactly; write it as a quoted string.", item_words(path)))
      }
      return(sprintf(
        "%s must be %s, but it is %s.",
        item_words(path), paste(kind_words[types], collapse = " or "), show_value(x)
      ))
    }
  }

  # const and enum
  if (!is.null(schema$const)) {
    if (!(is_scalar(x) && identical(as.character(x), as.character(schema$const)))) {
      return(sprintf(
        "%s is %s, but this check reads only `%s`.",
        item_words(path), show_value(x), schema$const
      ))
    }
  }
  if (!is.null(schema$enum)) {
    allowed <- unlist(schema$enum)
    if (!(is_scalar(x) && !is.na(x) && as.character(x) %in% allowed)) {
      return(sprintf(
        "%s is %s, but it must be one of: %s.",
        item_words(path), show_value(x), paste(allowed, collapse = ", ")
      ))
    }
  }

  # strings
  if (is_scalar(x) && is.character(x) && !is.na(x)) {
    if (!is.null(schema$minLength) && nchar(x) < schema$minLength) {
      out <- c(out, sprintf("%s is empty.", item_words(path)))
    }
    if (!is.null(schema$pattern) && !grepl(schema$pattern, x, perl = TRUE)) {
      out <- c(out, sprintf(
        "%s is %s, which is not in the right form. %s",
        item_words(path), show_value(x), first_sentence(schema$description)
      ))
    }
    if (identical(schema$format, "date") && !is_date(x)) {
      out <- c(out, sprintf(
        "%s, %s, is not a real date. Write dates as YYYY-MM-DD.",
        item_words(path), show_value(x)
      ))
    }
  }

  # arrays
  if (is_seq(x)) {
    if (!is.null(schema$minItems) && length(x) < schema$minItems) {
      out <- c(out, sprintf("%s is empty; give at least %d.", item_words(path), schema$minItems))
    }
    if (!is.null(schema$items)) {
      for (i in seq_along(x)) {
        out <- c(out, validate_node(x[[i]], schema$items, c(path, sprintf("[%d]", i))))
      }
    }
    if (isTRUE(schema$uniqueItems)) {
      shown <- vapply(x, function(v) paste(format(v), collapse = ","), character(1))
      repeats <- unique(shown[duplicated(shown)])
      for (r in repeats) {
        out <- c(out, sprintf("%s lists `%s` more than once.", item_words(path), r))
      }
    }
  }

  # objects
  if (is_object(x)) {
    present <- names(x) %||% character()
    for (key in unlist(schema$required)) {
      if (!(key %in% present)) out <- c(out, missing_message(path, key))
    }
    props <- schema$properties %||% list()
    for (key in present) {
      if (key %in% names(props)) {
        out <- c(out, validate_node(x[[key]], props[[key]], c(path, key)))
      } else if (isFALSE(schema$additionalProperties)) {
        out <- c(out, sprintf(
          "%s has %s this schema does not know: `%s`.",
          object_words(path), if (length(path)) "a setting" else "a part", key
        ))
      } else if (is.list(schema$additionalProperties)) {
        out <- c(out, validate_node(x[[key]], schema$additionalProperties, c(path, key)))
      }
    }
  }

  # allOf, with if / then / not
  for (sub in schema$allOf) {
    out <- c(out, apply_condition(x, sub, path))
  }

  out
}

missing_message <- function(path, key) {
  if (!length(path) && key == "origin") {
    return("The file has no `origin`. Add `origin: simulated` or `origin: public` to say where the study's data comes from.")
  }
  if (!length(path)) {
    return(sprintf("The file has no `%s`, which every study needs.", key))
  }
  sprintf("%s has no `%s`, which it needs.", object_words(path), key)
}

# One conditional rule: if <origin is X> then <these parts are needed> and
# <these parts are refused>. The test file checks the schema keeps this shape.
apply_condition <- function(x, rule, path) {
  if (is.null(rule[["if"]])) {
    return(validate_node(x, rule, path))
  }
  if (length(validate_node(x, rule[["if"]], path))) {
    return(character())
  }
  label <- condition_label(rule[["if"]])
  then <- rule[["then"]] %||% list()
  out <- character()
  present <- names(x) %||% character()
  for (key in unlist(then$required)) {
    if (!(key %in% present)) {
      out <- c(out, with_reason(sprintf("A %s study needs `%s`", label, key), label, key))
    }
  }
  refused <- unlist(lapply(then[["not"]]$anyOf, function(s) unlist(s$required)))
  for (key in refused) {
    if (key %in% present) {
      out <- c(out, with_reason(sprintf("A %s study must not have `%s`", label, key), label, key))
    }
  }
  out
}

condition_label <- function(if_schema) {
  for (p in if_schema$properties) {
    if (!is.null(p$const)) return(p$const)
  }
  "such a"
}

with_reason <- function(text, label, key) {
  reason <- .condition_reasons[paste0(label, ".", key)]
  if (is.na(reason)) paste0(text, ".") else paste0(text, ": ", reason, ".")
}

first_sentence <- function(text) {
  if (is.null(text)) return("")
  sub("^(.*?[.])(\\s.*)?$", "\\1", text, perl = TRUE)
}

is_date <- function(x) {
  if (!grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}$", x)) return(FALSE)
  d <- tryCatch(as.Date(x, format = "%Y-%m-%d"), error = function(e) NA)
  !is.na(d) && format(d, "%Y-%m-%d") == x
}

`%||%` <- function(a, b) if (is.null(a)) b else a

# ---- The rules JSON Schema cannot say ------------------------------------

check_snapshot_order <- function(doc) {
  if (!is_object(doc$build)) return(character())
  snaps <- doc$build$snapshots
  if (!is_seq(snaps) || length(snaps) < 2) return(character())
  vals <- vapply(snaps, function(s) if (is_kind(s, "string") && is_date(s)) s else NA_character_, character(1))
  if (anyNA(vals)) return(character())
  out <- character()
  for (i in seq_len(length(vals) - 1)) {
    if (as.Date(vals[[i + 1]]) < as.Date(vals[[i]])) {
      out <- c(out, sprintf(
        "The snapshots are out of order: `%s` is listed before `%s`. List them earliest first.",
        vals[[i]], vals[[i + 1]]
      ))
    }
  }
  out
}

check_id_folder <- function(doc, path) {
  full <- normalizePath(path, mustWork = FALSE)
  folder <- basename(dirname(full))
  if (basename(full) != "study.yaml" || basename(dirname(dirname(full))) != "studies") {
    return(character())
  }
  if (!is_kind(doc$id, "string") || identical(doc$id, folder)) return(character())
  sprintf("The `id` is `%s`, but the study's folder is `%s`. They must match.", doc$id, folder)
}

# sim.data reads the study's id from this file and its own `study_id` from
# the protocol part; when both are given they must agree.
check_protocol_study_id <- function(doc) {
  sid <- if (is_object(doc$protocol)) doc$protocol$study_id
  if (is.null(sid) || !is_kind(doc$id, "string")) return(character())
  if (is_kind(sid, "string") && identical(sid, doc$id)) return(character())
  sprintf(
    "`protocol.study_id` is %s, but the study's `id` is `%s`. sim.data reads both, so they must be the same.",
    show_value(sid), doc$id
  )
}

# ---- From a terminal ---------------------------------------------------------

if (sys.nframe() == 0L) {
  files <- commandArgs(trailingOnly = TRUE)
  if (!length(files)) {
    cat("Usage: Rscript schema/check.R <study.yaml> [more files]\n")
    quit(status = 2)
  }
  schema <- study_schema()
  failed <- 0L
  for (f in files) {
    problems <- study_problems(f, schema)
    if (length(problems)) {
      failed <- failed + 1L
      cat("FAIL ", f, "\n", paste0("     - ", problems, "\n"), sep = "")
    } else {
      cat("ok   ", f, "\n", sep = "")
    }
  }
  cat(sprintf("%d checked, %d passed, %d failed.\n", length(files), length(files) - failed, failed))
  quit(status = if (failed) 1 else 0)
}
