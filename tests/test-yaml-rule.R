# The plain YAML rule (schema/yaml_guard.R): what a study file or a layer
# workflow file may hold before the yaml package reads it.

rule_dir <- file.path(repo_root, "tests", "fixtures", "yaml-rule")
refused_with <- function(path, what = "study") {
  tryCatch({
    checked_yaml_text(path, what)
    ""
  }, yaml_refused = conditionMessage)
}
written_yaml <- function(text, bytes = NULL) {
  f <- withr::local_tempfile(fileext = ".yaml", .local_envir = parent.frame())
  writeBin(if (is.null(bytes)) charToRaw(enc2utf8(text)) else bytes, f)
  f
}

test_that("each YAML shortcut is refused, naming its line and the construct", {
  want <- c(
    "anchor.yaml" = "line 2 holds an anchor (&)",
    "alias.yaml" = "line 4 holds an alias (*)",
    "tag.yaml" = "line 2 holds a tag (!)",
    "tag-local.yaml" = "line 2 holds a tag (!)",
    "merge.yaml" = "line 3 holds a merge key (<<)",
    "complex-key-question.yaml" = "line 2 holds a ? in front of a name",
    "complex-key-flow.yaml" = "line 2 holds a name that is a list or a mapping",
    "directive.yaml" = "line 1 holds a % at its start",
    "second-document.yaml" = "line 2 holds the start of a second document",
    "bom-inside.yaml" = "it holds a byte order mark (U+FEFF) that is not at its start",
    "escaped-nul.yaml" = "^The study file holds a character that cannot be stored\\.$",
    "too-deep.yaml" = "^The study file is nested too deeply to read: at most 100 levels\\.$"
  )
  files <- list.files(file.path(rule_dir, "refused"))
  expect_setequal(files, names(want))
  for (f in files) {
    msg <- refused_with(file.path(rule_dir, "refused", f))
    expect_match(msg, want[[f]], fixed = !startsWith(want[[f]], "^"), info = f)
  }
  expect_match(refused_with(file.path(rule_dir, "refused", "anchor.yaml"), "workflow"),
               "^The workflow file could not be read: line 2 holds an anchor")
})

test_that("the same signs in quotes, plain text, a block text or a comment are read as the yaml package reads them", {
  files <- list.files(file.path(rule_dir, "read"))
  expect_length(files, 7)
  for (f in files) {
    path <- file.path(rule_dir, "read", f)
    expect_identical(refused_with(path), "", info = f)
    text <- readBin(path, "raw", file.size(path))
    if (identical(text[1:3], as.raw(c(0xef, 0xbb, 0xbf)))) text <- text[-(1:3)]
    expect_identical(read_checked_yaml(path), yaml::yaml.load(rawToChar(text), eval.expr = FALSE), info = f)
  }
  # A byte order mark at the very start is taken off.
  expect_identical(read_checked_yaml(file.path(rule_dir, "read", "bom-at-start.yaml")), list(id = "a", seed = 5L))
})

test_that("~, << and null followed by a letter outside ASCII are texts", {
  f <- written_yaml("a: ~é\nb: nullé\nc: {<<é: 1}\n")
  expect_identical(read_checked_yaml(f), list(a = "~é", b = "nullé", c = list("<<é" = 1L)))
})

test_that("a file over the size limit is refused before it is read", {
  expect_identical(YAML_MAX_BYTES, 1e6)
  f <- written_yaml(paste0("note: ", strrep("x", YAML_MAX_BYTES), "\n"))
  expect_match(refused_with(f), "^The study file is larger than 1,000,000 bytes, the most that is read as YAML\\.$")
  ok <- written_yaml(paste0("note: ", strrep("x", YAML_MAX_BYTES - 20), "\n"))
  expect_identical(refused_with(ok), "")
})

test_that("the depth limit counts levels by indent and by brackets together", {
  expect_identical(YAML_MAX_DEPTH, 100L)
  indent <- function(levels) paste0(strrep(" ", 0:(levels - 1)), "k:", collapse = "\n")
  expect_identical(refused_with(written_yaml(paste0(indent(100), " 1\n"))), "")
  expect_match(refused_with(written_yaml(paste0(indent(101), " 1\n"))), "nested too deeply")
  expect_match(refused_with(written_yaml(paste0(indent(60), " ", strrep("[", 41), strrep("]", 41), "\n"))), "nested too deeply")
})

test_that("a file that is not UTF-8, or holds a NUL, is refused", {
  expect_match(refused_with(written_yaml(bytes = as.raw(c(0x61, 0x3a, 0x20, 0xff, 0x0a)))), "it is not UTF-8 text\\.$")
  expect_match(refused_with(written_yaml(bytes = as.raw(c(0x61, 0x3a, 0x20, 0x00, 0x0a)))), "it holds a NUL character\\.$")
})

test_that("a few lines of aliases that stand for a billion values are refused at once", {
  # Built here, never committed: each level is ten aliases of the one before.
  levels <- c("a0: &a0 [x,x,x,x,x,x,x,x,x,x]", sprintf("a%d: &a%d [%s]", 1:9, 1:9,
    vapply(0:8, function(i) paste(rep(paste0("*a", i), 10), collapse = ","), "")))
  f <- written_yaml(paste0(paste(levels, collapse = "\n"), "\n"))
  took <- system.time(msg <- refused_with(f))[["elapsed"]]
  expect_match(msg, "line 1 holds an anchor")
  expect_lt(took, 2)
  # The same at the size limit, the anchor at its end: one pass, still fast.
  pad <- paste0(strrep("# padding line\n", (YAML_MAX_BYTES - 2000) %/% 15), paste(levels, collapse = "\n"), "\n")
  f2 <- written_yaml(pad)
  took2 <- system.time(msg2 <- refused_with(f2))[["elapsed"]]
  expect_match(msg2, "holds an anchor")
  expect_lt(took2, 10)
})

test_that("a refused study file is refused by check_study in the rule's own words", {
  f <- written_yaml("format: study.portfolio/study/1\nid: a\norigin: &o simulated\n")
  expect_identical(check_study(f, error = FALSE),
                   "The study file could not be read: line 3 holds an anchor (&); write the value out at each place, or put a text that starts with & in quotes.")
})

test_that("a refused layer file stops the run before workr reads it", {
  dir <- withr::local_tempdir()
  dir.create(file.path(dir, "3_adam"))
  writeLines(c("meta:", "  Type: ADaM", "  ID: X", "  Note: &n a", "steps: []"), file.path(dir, "3_adam", "X.yaml"))
  writeLines(c("output: !!str a"), file.path(dir, "3_adam", "_config.yaml"))
  err <- tryCatch(layer_plan(dir), error = conditionMessage)
  expect_match(err, "3_adam/X.yaml: The workflow file could not be read: line 4 holds an anchor", fixed = TRUE)
  expect_match(err, "3_adam/_config.yaml: The workflow file could not be read: line 1 holds a tag", fixed = TRUE)
})

test_that("every study file, example, portfolio file and layer file in the project passes the rule", {
  dirs <- file.path(repo_root, c("studies", "examples", "portfolio", "tests/fixtures/studies", "tests/fixtures/workr-layers"))
  files <- list.files(dirs, pattern = "\\.ya?ml$", recursive = TRUE, full.names = TRUE, all.files = TRUE)
  expect_gt(length(files), 50)
  for (f in files) expect_identical(refused_with(f, "workflow"), "", info = f)
})

test_that("sim.data's own YAML test cases are refused or read as sim.data's rule says", {
  cases <- Sys.getenv("STUDY_PORTFOLIO_YAML_CASES", "")
  skip_if(!nzchar(cases), "STUDY_PORTFOLIO_YAML_CASES is not set")
  want <- utils::read.csv(file.path(cases, "cases.csv"), stringsAsFactors = FALSE, na.strings = character())
  files <- list.files(cases, recursive = TRUE)
  files <- files[grepl("^(refused|read)/", files)]
  # Every case file is listed, and every listed file is there.
  expect_setequal(files, want$file)
  # The kind of file the message names ("study", "protocol").
  what <- ifelse(grepl("^The [a-z]+ file", want$message), sub("^The ([a-z]+) file.*", "\\1", want$message), "study")
  got <- vapply(seq_len(nrow(want)), function(i) {
    tryCatch({
      read_checked_yaml(file.path(cases, want$file[[i]]), what[[i]])
      ""
    }, yaml_refused = conditionMessage, error = function(e) paste("The yaml package stopped:", conditionMessage(e)))
  }, "")
  differ <- which(got != want$message)
  for (i in differ) {
    fail(sprintf("%s: sim.data says \"%s\"; here: \"%s\"", want$file[[i]], want$message[[i]], got[[i]]))
  }
  expect_length(differ, 0)
  expect_identical(sum(startsWith(want$file, "refused/")), sum(nzchar(got)))
})
