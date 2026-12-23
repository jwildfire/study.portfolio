demo <- file.path(repo_root, "studies", "demo-301", "study.yaml")

test_that("demo-301 is a simulated study with its treatment codes held", {
  expect_true(check_study(demo))
  d <- read_study_yaml(demo)
  expect_equal(d$id, "demo-301")
  expect_equal(d$origin, "simulated")
  expect_equal(d$build$treatment_codes, "held")
  expect_equal(d$protocol$study_id, d$id)
  expect_match(readLines(demo, n = 1), "^# SIMULATED DATA")
})

test_that("demo-301's sim.data settings are names sim.data knows", {
  wf <- file.path(repo_root, ".deps", "sim.data", "inst", "workflows", "study", "study.yaml")
  skip_if_not(file.exists(wf), "No copy of sim.data at .deps/sim.data (see README: Running locally).")
  params <- names(yaml::read_yaml(wf)$meta$Params)
  expect_gt(length(params), 10)
  d <- read_study_yaml(demo)
  used <- c(names(d$protocol), names(d$conduct), names(d$findings))
  expect_equal(setdiff(used, params), character())
})
