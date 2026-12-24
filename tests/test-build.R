test_that("build_portfolio writes the index with demo-301 and the commit", {
  out <- local_temp("build-")
  json <- build_portfolio("sim-study", out = out)
  expect_true(file.exists(json))
  idx <- jsonlite::read_json(json)
  expect_equal(idx$format, "study.portfolio/portfolio/1")
  expect_equal(idx$id, "sim-study")
  expect_length(idx$studies, 1)
  s <- idx$studies[[1]]
  demo <- read_study_yaml(file.path(repo_root, "studies", "demo-301", "study.yaml"))
  expect_equal(s$id, "demo-301")
  expect_equal(s$title, demo$study$title)
  expect_equal(s$origin, "simulated")
  # The study file's format line belongs to study.yaml only.
  expect_false(grepl("study.portfolio/study/", paste(readLines(json), collapse = "\n"), fixed = TRUE))
  head <- system2("git", c("-C", shQuote(repo_root), "rev-parse", "HEAD"), stdout = TRUE)
  expect_equal(idx$built_from$commit, head)
  expect_type(idx$built_from$dirty, "logical")
  expect_true(file.exists(file.path(out, "sim-study", "studies", "demo-301", "study.yaml")))
})

test_that("the build stops on a missing or failing study, and on a bad portfolio", {
  root <- local_temp("repo-")
  dir.create(file.path(root, "portfolio"), recursive = TRUE)
  dir.create(file.path(root, "studies", "broken"), recursive = TRUE)
  file.copy(example("invalid", "public-with-seed.yaml"), file.path(root, "studies", "broken", "study.yaml"))
  writeLines(c("format: study.portfolio/portfolio/1", "id: p", "title: P", "studies: [broken, absent]"),
             file.path(root, "portfolio", "p.yaml"))
  out <- local_temp("build-")
  err <- expect_error(build_portfolio("p", out = out, root = root), "nothing was written")
  expect_match(conditionMessage(err), "studies/absent/study.yaml does not exist", fixed = TRUE)
  expect_match(conditionMessage(err), "A public study must not have `seed`", fixed = TRUE)
  expect_false(dir.exists(file.path(out, "p")))

  writeLines(c("format: study.portfolio/portfolio/1", "id: q", "title: Q", "phase: Phase 2", "studies: [a, a]"),
             file.path(root, "portfolio", "q.yaml"))
  err <- expect_error(build_portfolio("q", out = out, root = root))
  expect_match(conditionMessage(err), "does not know: `phase`", fixed = TRUE)
  expect_match(conditionMessage(err), "`studies` lists `a` more than once.", fixed = TRUE)
  expect_error(build_portfolio("none", out = out, root = root), "There is no portfolio called `none`")
})

test_that("the build stops when the portfolio's id or title is empty", {
  root <- tiny_root()
  for (lines in list(c("id:", "title: T"), c("id: p", "title:"), c("id: p", "title: ''"))) {
    writeLines(c("format: study.portfolio/portfolio/1", lines, "studies: [tiny-1]"), file.path(root, "portfolio", "p.yaml"))
    out <- local_temp("build-")
    err <- expect_error(build_portfolio("p", out = out, root = root, runs = local_temp("no-runs-")), "has problems")
    expect_match(conditionMessage(err), "The file has no `id`|The file has no `title`|`title` must be text, and not empty")
    expect_false(dir.exists(file.path(out, "p")))
  }
})

test_that("built outside git, built_from holds only a note", {
  root <- tiny_root()
  gs <- git_state(root)
  expect_equal(names(gs), "note")
  out <- local_temp("build-")
  json <- suppressMessages(build_portfolio("tiny", out = out, root = root, runs = local_temp("no-runs-")))
  pj <- jsonlite::read_json(json)
  expect_equal(pj$built_from, list(note = "Not built from a git repository."))
  expect_false(grepl("\"commit\"|\"dirty\"", file_text(json)))
})

test_that("an empty phase fails the check", {
  sim <- read_study_yaml(example("valid", "simulated-small.yaml"))
  sim$study$phase <- ""
  p <- study_problems(write_study(sim))
  expect_true(any(grepl("phase", p, fixed = TRUE) & grepl("is empty", p, fixed = TRUE)), info = paste(p, collapse = " | "))
  sim$study$phase <- NULL
  expect_length(study_problems(write_study(sim)), 0)
})
