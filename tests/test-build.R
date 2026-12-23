test_that("build_portfolio writes the index with demo-301 and the commit", {
  out <- tempfile("build-")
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
  root <- tempfile("repo-")
  dir.create(file.path(root, "portfolio"), recursive = TRUE)
  dir.create(file.path(root, "studies", "broken"), recursive = TRUE)
  file.copy(example("invalid", "public-with-seed.yaml"), file.path(root, "studies", "broken", "study.yaml"))
  writeLines(c("format: study.portfolio/portfolio/1", "id: p", "title: P", "studies: [broken, absent]"),
             file.path(root, "portfolio", "p.yaml"))
  out <- tempfile("build-")
  err <- expect_error(build_portfolio("p", out = out, root = root), "nothing was written")
  expect_match(conditionMessage(err), "studies/absent/study.yaml does not exist", fixed = TRUE)
  expect_match(conditionMessage(err), "A public study must not have `seed`", fixed = TRUE)
  expect_false(dir.exists(file.path(out, "p")))

  writeLines(c("format: study.portfolio/portfolio/1", "id: q", "title: Q", "phase: Phase 2", "studies: [a, a]"),
             file.path(root, "portfolio", "q.yaml"))
  err <- expect_error(build_portfolio("q", out = out, root = root))
  expect_match(conditionMessage(err), "does not know: `phase`", fixed = TRUE)
  expect_match(conditionMessage(err), "is named `q.yaml`|lists `a` more than once")
  expect_error(build_portfolio("none", out = out, root = root), "There is no portfolio called `none`")
})
