# A study's own copy of sim.data's workflows (studies/<id>/workflows/1_raw/),
# and the checks that it is still the copy SOURCE.json says it is.
#
#   source("portfolio/run.R")      # sources this file too
#   check_raw_copy("studies/demo-301/workflows/1_raw")
#   compare_raw_copy_to_clone("studies/demo-301/workflows/1_raw", ".deps/sim.data")
#
# SOURCE.json names the repository, the commit, the folder copied
# (inst/workflows), the git tree hash of that folder at that commit, the
# license, and a sha256 for every copied file. It may also name the release
# tag of that commit, for the record: no check reads the tag, because a tag
# is a name that can move. The checks rest on the commit, the tree and the
# file hashes. Two files in the folder are
# not part of the copy: SOURCE.json itself and NOTICE (sim.data's notice,
# which its Apache-2.0 license asks to travel with a copy).
#
# check_raw_copy() needs no git and no sim.data: it checks each file's sha256
# and works out the git tree hash of the copy from the bytes on disk.
# compare_raw_copy_to_clone() also checks the copy against a clone of
# sim.data, file by file, at the commit SOURCE.json names.
#
# Needs jsonlite and digest; the clone comparison needs git.

RAW_COPY_EXTRA <- c("SOURCE.json", "NOTICE")
RAW_COPY_IGNORED <- c(".DS_Store")

# Every file in the copy, as paths relative to `dir`, in C sort order.
raw_copy_files <- function(dir) {
  files <- list.files(dir, recursive = TRUE, all.files = TRUE, no.. = TRUE)
  files <- files[!basename(files) %in% RAW_COPY_IGNORED & !files %in% RAW_COPY_EXTRA]
  sort_c(files)
}

# Sorted byte by byte (C locale), whatever the machine's locale: radix
# ordering of text in R always uses the C locale.
sort_c <- function(x) x[order(x, method = "radix")]

sha256_file <- function(path) digest::digest(file = path, algo = "sha256")
sha256_text <- function(text) digest::digest(charToRaw(enc2utf8(text)), algo = "sha256", serialize = FALSE)

# The git object id of a file's bytes (a blob), as git would give it.
git_blob_id <- function(path) {
  bytes <- readBin(path, "raw", file.size(path))
  digest::digest(c(charToRaw(sprintf("blob %d", length(bytes))), as.raw(0), bytes),
                 algo = "sha1", serialize = FALSE)
}

# The git tree hash of a folder's files (regular files, mode 100644), worked
# out from the bytes alone. `files` are paths relative to `dir`.
git_tree_id <- function(dir, files) {
  hex_raw <- function(h) as.raw(strtoi(substring(h, seq(1, 39, 2), seq(2, 40, 2)), 16L))
  tree_of <- function(paths, prefix) {
    first <- sub("/.*$", "", paths)
    is_dir <- grepl("/", paths)
    names <- unique(first)
    # git sorts a folder's entries as if a folder name ended in "/".
    keys <- vapply(names, function(n) if (any(is_dir[first == n])) paste0(n, "/") else n, character(1))
    names <- names[match(sort_c(keys), keys)]
    body <- raw()
    for (n in names) {
      if (any(is_dir[first == n])) {
        sub_paths <- sub("^[^/]*/", "", paths[first == n & is_dir])
        id <- tree_of(sub_paths, file.path(prefix, n))
        mode <- "40000"
      } else {
        id <- git_blob_id(file.path(dir, prefix, n))
        mode <- "100644"
      }
      body <- c(body, charToRaw(paste0(mode, " ", n)), as.raw(0), hex_raw(id))
    }
    digest::digest(c(charToRaw(sprintf("tree %d", length(body))), as.raw(0), body),
                   algo = "sha1", serialize = FALSE)
  }
  tree_of(files, ".")
}

read_raw_source <- function(dir) {
  path <- file.path(dir, "SOURCE.json")
  if (!file.exists(path)) stop(sprintf("%s has no SOURCE.json, so the copy cannot be checked.", dir), call. = FALSE)
  jsonlite::read_json(path)
}

#' Check a study's 1_raw copy against its SOURCE.json.
#'
#' @param dir The copy's folder, for example studies/demo-301/workflows/1_raw.
#' @param error When TRUE, stop with every problem; when FALSE, return them.
#' @return Invisibly, the SOURCE.json contents (error = TRUE), or the
#'   problems as sentences (error = FALSE; empty when the copy matches).
check_raw_copy <- function(dir, error = TRUE) {
  if (!dir.exists(dir)) {
    p <- sprintf("There is no workflow copy at %s.", dir)
    if (error) stop(p, call. = FALSE) else return(p)
  }
  src <- read_raw_source(dir)
  problems <- character()
  listed <- names(src$files)
  on_disk <- raw_copy_files(dir)
  for (f in setdiff(listed, on_disk)) {
    problems <- c(problems, sprintf("`%s` is listed in SOURCE.json but missing from the copy.", f))
  }
  for (f in setdiff(on_disk, listed)) {
    problems <- c(problems, sprintf("`%s` is in the copy but not in SOURCE.json.", f))
  }
  for (f in intersect(listed, on_disk)) {
    if (!identical(sha256_file(file.path(dir, f)), src$files[[f]])) {
      problems <- c(problems, sprintf("`%s` has changed: its sha256 is not the one in SOURCE.json.", f))
    }
  }
  if (!length(problems)) {
    tree <- git_tree_id(dir, on_disk)
    if (!identical(tree, src$tree)) {
      problems <- c(problems, sprintf("The copy's git tree hash is %s, but SOURCE.json says %s.", tree, src$tree))
    }
  }
  if (!error) return(problems)
  if (length(problems)) {
    stop(paste0(dir, " no longer matches its SOURCE.json:", paste0("\n- ", problems, collapse = "")), call. = FALSE)
  }
  invisible(src)
}

#' Compare a study's 1_raw copy with a clone of sim.data, at the commit
#' SOURCE.json names.
#'
#' @return The problems as sentences; empty when the copy matches the clone.
compare_raw_copy_to_clone <- function(dir, clone) {
  src <- read_raw_source(dir)
  git <- function(...) {
    out <- suppressWarnings(system2("git", c("-C", shQuote(clone), ...), stdout = TRUE, stderr = FALSE))
    if (!is.null(attr(out, "status"))) NULL else out
  }
  tree <- git("rev-parse", paste0(src$commit, ":", src$path))
  if (is.null(tree)) {
    return(sprintf("The clone at %s does not have commit %s.", clone, src$commit))
  }
  problems <- character()
  if (!identical(tree, src$tree)) {
    problems <- c(problems, sprintf("At commit %s the clone's %s has tree %s, but SOURCE.json says %s.",
                                    substr(src$commit, 1, 7), src$path, tree, src$tree))
  }
  ls <- git("ls-tree", "-r", src$commit, "--", paste0(src$path, "/"))
  blob <- sub("^\\S+ blob (\\S+)\t.*$", "\\1", ls)
  path <- sub(paste0("^[^\t]*\t", src$path, "/"), "", ls)
  names(blob) <- path
  copy <- raw_copy_files(dir)
  for (f in setdiff(path, copy)) problems <- c(problems, sprintf("`%s` is in the clone but not in the copy.", f))
  for (f in setdiff(copy, path)) problems <- c(problems, sprintf("`%s` is in the copy but not in the clone.", f))
  for (f in intersect(path, copy)) {
    if (!identical(git_blob_id(file.path(dir, f)), blob[[f]])) {
      problems <- c(problems, sprintf("`%s` differs from the clone's file at that commit.", f))
    }
  }
  problems
}

#' Make (or remake) a study's 1_raw copy from a clone of sim.data.
#'
#' The clone must be at `commit` with no changes in inst/workflows. Writes the
#' copied files, NOTICE and SOURCE.json. Used once per pin; the result is
#' committed.
#'
#' @param tag Optional: the release tag of the clone's commit, for example
#'   "v0.5.0". It must name that commit in the clone; it is written to
#'   SOURCE.json beside the commit, for the record only.
make_raw_copy <- function(clone, dest, repository = "jwildfire/sim.data", license = "Apache-2.0",
                          path = "inst/workflows", tag = NULL) {
  git <- function(...) system2("git", c("-C", shQuote(clone), ...), stdout = TRUE)
  commit <- git("rev-parse", "HEAD")
  if (length(git("status", "--porcelain", "--", path))) {
    stop(sprintf("The clone has uncommitted changes in %s; the copy must come from a commit.", path), call. = FALSE)
  }
  tree <- git("rev-parse", paste0("HEAD:", path))
  if (!is.null(tag)) {
    tagged <- suppressWarnings(system2("git", c("-C", shQuote(clone), "rev-parse", "--verify", "--quiet",
                                                shQuote(paste0("refs/tags/", tag, "^{commit}"))),
                                       stdout = TRUE, stderr = FALSE))
    if (!identical(tagged, commit)) {
      stop(sprintf("The clone's tag %s does not name its commit %s.", tag, commit), call. = FALSE)
    }
  }
  files <- sort_c(sub(paste0("^", path, "/"), "", git("ls-tree", "-r", "--name-only", "HEAD", "--", paste0(path, "/"))))
  if (dir.exists(dest)) unlink(dest, recursive = TRUE)
  for (f in files) {
    dir.create(dirname(file.path(dest, f)), recursive = TRUE, showWarnings = FALSE)
    file.copy(file.path(clone, path, f), file.path(dest, f))
  }
  notice <- c(
    sprintf("The files in this folder, apart from NOTICE and SOURCE.json, are copied unchanged from %s", repository),
    sprintf("(https://github.com/%s), folder %s, at commit %s.", repository, path, commit),
    "They are licensed under the Apache License, Version 2.0. sim.data's own NOTICE follows, unchanged.",
    "",
    "----",
    "",
    readLines(file.path(clone, "NOTICE"), warn = FALSE)
  )
  writeLines(notice, file.path(dest, "NOTICE"), useBytes = TRUE)
  shas <- lapply(files, function(f) sha256_file(file.path(dest, f)))
  names(shas) <- files
  src <- c(list(repository = repository, commit = commit), if (!is.null(tag)) list(tag = tag),
           list(path = path, tree = tree, license = license, files = shas))
  write_json_file(src, file.path(dest, "SOURCE.json"))
  check_raw_copy(dest)
}

# JSON written the same way every time: two-space indent, "\n" line ends,
# UTF-8, a final newline.
write_json_file <- function(x, path) {
  txt <- jsonlite::toJSON(x, auto_unbox = TRUE, pretty = 2, digits = NA, null = "null")
  con <- file(path, open = "wb")
  on.exit(close(con))
  writeBin(charToRaw(enc2utf8(paste0(gsub("\r\n", "\n", txt), "\n"))), con)
  invisible(path)
}
