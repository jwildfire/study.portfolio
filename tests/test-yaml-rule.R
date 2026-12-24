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
    "anchor-after-quoted-name.yaml" = "line 2 holds an anchor (&)",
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
  expect_length(files, 10)
  # A << alone as a value is read as the text "<<", as sim.data reads it,
  # where the yaml package alone would give a merge marker.
  as_text <- c("merge-sign-value.yaml", "merge-sign-item.yaml")
  for (f in setdiff(files, as_text)) {
    path <- file.path(rule_dir, "read", f)
    expect_identical(refused_with(path), "", info = f)
    text <- readBin(path, "raw", file.size(path))
    if (identical(text[1:3], as.raw(c(0xef, 0xbb, 0xbf)))) text <- text[-(1:3)]
    expect_identical(read_checked_yaml(path), yaml::yaml.load(rawToChar(text), eval.expr = FALSE), info = f)
  }
  # A byte order mark at the very start is taken off.
  expect_identical(read_checked_yaml(file.path(rule_dir, "read", "bom-at-start.yaml")), list(id = "a", seed = 5L))
})

test_that("the rule and the yaml package agree on where a text ends: checked with yaml 2.3.12", {
  # The rule is safe only while its scan and the yaml package's reader agree
  # on where a text ends. That was checked with this version of the package;
  # with any other, this test is red until the rule is checked again.
  expect_identical(as.character(utils::packageVersion("yaml")), "2.3.12")
  # In a list in brackets, a colon with no space after a plain word does not
  # end the word: the & that follows is part of the text, for both.
  plain <- file.path(rule_dir, "read", "anchor-sign-after-plain-colon.yaml")
  expect_identical(read_checked_yaml(plain), list(id = "a", list = c("a:&x b", "c")))
  expect_identical(yaml::yaml.load("l: {a: 1,b:&x 2}\n", eval.expr = FALSE), list(l = list(a = 1L, "b:&x 2" = NULL)))
  # After a name in quotes the colon does end it, and the & is an anchor:
  # the yaml package would take it as one, so the rule refuses it.
  expect_identical(yaml::yaml.load('l: ["a":&x b]\n', eval.expr = FALSE), list(l = list(list(a = "b"))))
  expect_match(refused_with(written_yaml("l: ['a':&x b]\n")), "line 1 holds an anchor (&)", fixed = TRUE)
  expect_match(refused_with(written_yaml('l: {"a":&x b, c: *x}\n')), "line 1 holds an anchor (&)", fixed = TRUE)
  expect_match(refused_with(written_yaml('l: ["a":!!str b]\n')), "line 1 holds a tag (!)", fixed = TRUE)
  # Outside brackets a name needs a space after its colon, in quotes or not.
  # The rule passes this one-line file; the yaml package then stops, and
  # nothing is read: no anchor is made.
  top <- written_yaml('"a":&x b\n')
  expect_identical(refused_with(top), "")
  read <- "nothing"
  expect_error(read <- read_checked_yaml(top), "did not find expected <document start>", fixed = TRUE)
  expect_identical(read, "nothing")
})

test_that("a << alone as a value is a text, and as a name a refused merge key", {
  value <- file.path(rule_dir, "read", "merge-sign-value.yaml")
  item <- file.path(rule_dir, "read", "merge-sign-item.yaml")
  expect_identical(refused_with(value), "")
  expect_identical(refused_with(item), "")
  expect_identical(read_checked_yaml(value), list(id = "a", note = "<<"))
  expect_identical(read_checked_yaml(item), c("a", "<<"))
  # Without the rule the yaml package would give a merge marker, not the text.
  expect_s3_class(yaml::yaml.load("a: <<\n")$a, "_yaml.merge_")
  expect_match(refused_with(written_yaml("<<: {a: 1}\n")), "line 1 holds a merge key (<<)", fixed = TRUE)
})

test_that("an empty file and a one-byte file are read with no warning", {
  empty <- written_yaml(bytes = raw(0))
  expect_no_warning(text <- checked_yaml_text(empty))
  expect_identical(text, "\n")
  expect_null(read_checked_yaml(empty))
  # A line break alone, and a letter alone: the rule adds the line break a
  # file must end with.
  expect_no_warning(text <- checked_yaml_text(written_yaml(bytes = as.raw(10L))))
  expect_identical(text, "\n")
  expect_no_warning(text <- checked_yaml_text(written_yaml("a")))
  expect_identical(text, "a\n")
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

test_that("a layer file with a value workr would run as R code stops the run before workr reads it", {
  dir <- withr::local_tempdir()
  dir.create(file.path(dir, "3_adam"))
  # Made up: one step parameter written as expr(, and one deeper down written
  # as rlang::exprs( after white space.
  writeLines(c("meta:", "  Type: ADaM", "  ID: X", "steps:",
               "  - name: workr::RunQuery", "    output: ADaM_X",
               "    params:", "      df: Raw_SUBJ", "      strQuery: \"expr(Sys.time())\""),
             file.path(dir, "3_adam", "X.yaml"))
  writeLines(c("meta:", "  Type: ADaM", "  ID: Y", "  Notes:", "    - a", "    - more:", "        deep: \"  rlang::exprs(a)\"",
               "steps: []"),
             file.path(dir, "3_adam", "Y.yaml"))
  err <- tryCatch(layer_plan(dir), error = conditionMessage)
  expect_match(err, "3_adam/X.yaml holds a text that workr would run as R code: `expr(Sys.time())`", fixed = TRUE)
  expect_match(err, "3_adam/Y.yaml holds a text that workr would run as R code: `  rlang::exprs(a)`", fixed = TRUE)
  # The same words not at the start, or as a name, are fine.
  expect_identical(runs_as_code(list(a = "x expr(1)", "expr(" = "b", c = list(1L, TRUE, NULL))), character())
  expect_identical(runs_as_code(list(a = list(b = c("ok", "\texprs(1)")))), "\texprs(1)")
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
  warned <- character()
  got <- vapply(seq_len(nrow(want)), function(i) {
    withCallingHandlers(tryCatch({
      read_checked_yaml(file.path(cases, want$file[[i]]), what[[i]])
      ""
    }, yaml_refused = conditionMessage, error = function(e) paste("The yaml package stopped:", conditionMessage(e))),
    warning = function(w) {
      warned <<- c(warned, paste0(want$file[[i]], ": ", conditionMessage(w)))
      invokeRestart("muffleWarning")
    })
  }, "")
  # The yaml package warns on three values it cannot hold as whole numbers:
  # 1,000 (YAML 1.1 reads the comma as a digit separator) and two past the
  # integer range. These are the only warnings the case set gives.
  expect_identical(sort(warned), sort(c(
    "read/w08.yaml: NAs introduced by coercion: 1,000 is not an integer",
    "read/w19.yaml: NAs introduced by coercion: 12345678901 is out of integer range",
    "read/w19.yaml: NAs introduced by coercion: 9007199254740993 is out of integer range"
  )))
  differ <- which(got != want$message)
  for (i in differ) {
    fail(sprintf("%s: sim.data says \"%s\"; here: \"%s\"", want$file[[i]], want$message[[i]], got[[i]]))
  }
  expect_length(differ, 0)
  expect_identical(sum(startsWith(want$file, "refused/")), sum(nzchar(got)))
})
