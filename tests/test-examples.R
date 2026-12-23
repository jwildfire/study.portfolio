test_that("every good example and demo-301 pass the check", {
  good <- c(
    list.files(example("valid"), pattern = "[.]yaml$", full.names = TRUE),
    file.path(repo_root, "studies", "demo-301", "study.yaml")
  )
  expect_gte(length(good), 3)
  origins <- character()
  for (f in good) {
    expect_true(check_study(f), info = f)
    origins <- c(origins, read_study_yaml(f)$origin)
  }
  expect_setequal(unique(origins), c("simulated", "public"))
})

# Each bad example breaks one rule, and the check says which in one sentence.
expected <- c(
  "no-origin.yaml" = "The file has no `origin`.",
  "origin-unknown.yaml" = "`origin` is `imagined`, but it must be one of: simulated, public.",
  "simulated-no-seed.yaml" = "A simulated study needs `seed`",
  "simulated-no-build.yaml" = "A simulated study needs `build`",
  "simulated-with-source.yaml" = "A simulated study must not have `source`",
  "public-with-seed.yaml" = "A public study must not have `seed`",
  "public-with-conduct.yaml" = "A public study must not have `conduct`",
  "public-with-findings.yaml" = "A public study must not have `findings`",
  "public-no-source.yaml" = "A public study needs `source`",
  "public-source-no-repository.yaml" = "The `source` part has no `repository`",
  "public-source-no-commit.yaml" = "The `source` part has no `commit`",
  "public-source-no-license.yaml" = "The `source` part has no `license`",
  "public-source-no-starts-at.yaml" = "The `source` part has no `starts_at`",
  "snapshot-not-a-date.yaml" = "`2024-02-30`, is not a real date.",
  "snapshots-out-of-order.yaml" = "The snapshots are out of order",
  "treatment-codes-unknown.yaml" = "`build.treatment_codes` is `shown`",
  "format-unknown.yaml" = "but this check reads only `study.portfolio/study/1`",
  "unknown-part.yaml" = "a part this schema does not know: `conduc`",
  "seed-too-large.yaml" = "write it as a quoted string",
  "id-bad-form.yaml" = "`id` is `Demo_301`, which is not in the right form.",
  "protocol-study-id-differs.yaml" = "`protocol.study_id` is `DEMO-301`, but the study's `id` is `protocol-study-id-differs`.",
  "studies/wrong-folder/study.yaml" = "but the study's folder is `wrong-folder`"
)

test_that("every bad example fails with exactly its own sentence", {
  files <- list.files(example("invalid"), pattern = "[.]yaml$", recursive = TRUE)
  expect_setequal(files, names(expected))
  for (f in names(expected)) {
    p <- check_study(example("invalid", f), error = FALSE)
    expect_length(p, 1)
    expect_true(grepl(expected[[f]], p, fixed = TRUE), info = paste(f, "said:", p))
  }
  all_sentences <- vapply(names(expected), function(f) check_study(example("invalid", f), error = FALSE), "")
  expect_false(anyDuplicated(all_sentences) > 0)
})

test_that("check_study stops with every problem, as its own sentence", {
  err <- tryCatch(check_study(example("invalid", "public-with-seed.yaml")), error = function(e) e)
  expect_s3_class(err, "study_check_error")
  expect_length(err$problems, 1)
  expect_match(conditionMessage(err), "1 problem:\n- A public study must not have `seed`", fixed = TRUE)
})

test_that("files the check cannot read are refused in plain words", {
  expect_match(check_study(file.path(tempdir(), "nope.yaml"), error = FALSE), "There is no file at")
  bad <- local_temp(fileext = ".yaml")
  writeLines(c("id: a", "id: b"), bad)
  expect_match(check_study(bad, error = FALSE), "^The file is not valid YAML")
  writeLines("- just a list", bad)
  expect_match(check_study(bad, error = FALSE), "must be a set of named parts")
})

test_that("the terminal form exits non-zero on a bad file", {
  rscript <- file.path(R.home("bin"), "Rscript")
  check <- file.path(repo_root, "schema", "check.R")
  ok <- system2(rscript, c(shQuote(check), shQuote(example("valid", "public-pilot.yaml"))), stdout = TRUE)
  expect_null(attr(ok, "status"))
  bad <- suppressWarnings(system2(rscript, c(shQuote(check), shQuote(example("invalid", "no-origin.yaml"))), stdout = TRUE))
  expect_equal(attr(bad, "status"), 1L)
})
