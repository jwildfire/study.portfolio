# The seed rule (schema/check.R, seed_problem()): a study file's seed passes
# only in a form that sim.data and the yaml package here read alike.

demo_lines <- readLines(file.path(repo_root, "studies", "demo-301", "study.yaml"))
seed_at <- grep("^seed: 301$", demo_lines)

# demo-301's study.yaml with its seed line written as `line`, in a temporary
# file named studies/demo-301/study.yaml, so the id still matches the folder.
demo_with_seed <- function(line, env = parent.frame()) {
  root <- local_temp("seed-", env = env)
  dir <- file.path(root, "studies", "demo-301")
  dir.create(dir, recursive = TRUE)
  lines <- demo_lines
  lines[[seed_at]] <- line
  path <- file.path(dir, "study.yaml")
  writeLines(lines, path)
  path
}

seed_sentence <- function(shown) {
  sprintf(paste(
    "Line %d of the study file gives the seed as %s, which sim.data and this project may read differently;",
    "write it as a plain whole number from -2147483647 to 2147483647 with no leading zero, or write it as a quoted string."
  ), seed_at, shown)
}

test_that("demo-301's seed line is where the tests expect it", {
  expect_length(seed_at, 1L)
  expect_identical(seed_at, 15L)
})

test_that("each seed form the two readers read differently is refused in one sentence", {
  refused <- c(
    # exponents
    "1e3", "1E-2", "-1e3",
    # other bases, with or without a sign
    "0o17", "0x1F", "-0x1F", "+0x1F", "0b101", "-0b101",
    # leading zeros
    "017", "012", "08", "00", "-017",
    # separators
    "1,000", "1_000", "1:30",
    # past the integer range
    "2147483648", "-2147483648", "12345678901",
    # decimals, a plus, minus zero
    "0.5", "12.25", "1.", ".5", "+5", "-0",
    # words read as true, false or no value
    "yes", "No", "on", "OFF", "y", "n", "true", "False", "TRUE",
    # special numbers
    ".inf", "-.inf", ".Inf", ".nan", ".NaN", ".na", ".NA",
    # no value
    "null", "Null", "NULL", "~",
    # an unquoted text: no committed study file has one
    "abc", "seed1",
    # a backslash inside double quotes
    "\"\\x31\\/\"", "\"a\\nb\""
  )
  for (v in refused) {
    path <- demo_with_seed(paste("seed:", v))
    expect_identical(check_study(path, error = FALSE), seed_sentence(paste0("`", v, "`")), info = v)
  }
  # With a comment after it, the value is shown without the comment.
  expect_identical(check_study(demo_with_seed("seed: 017   # fifteen or seventeen"), error = FALSE),
                   seed_sentence("`017`"))
  # No value at all.
  for (line in c("seed:", "seed:   ", "seed: # none")) {
    expect_identical(check_study(demo_with_seed(line), error = FALSE), seed_sentence("no value"), info = line)
  }
})

test_that("a seed given as a block text is refused, whatever its indicator", {
  for (ind in c("|", ">", "|-", ">-", "|+", ">+", "|2", ">-2", "|2-")) {
    path <- demo_with_seed(paste0("seed: ", ind, "\n  12"))
    expect_identical(check_study(path, error = FALSE), seed_sentence(paste0("`", ind, "`")), info = ind)
  }
})

test_that("the seeds 017, 1e3, 0o17 and 08 are refused, as the run path refuses them too", {
  for (v in c("017", "1e3", "0o17", "08")) {
    path <- demo_with_seed(paste("seed:", v))
    err <- tryCatch(check_study(path), error = function(e) e)
    expect_s3_class(err, "study_check_error")
    expect_identical(err$problems, seed_sentence(paste0("`", v, "`")), info = v)
    # read_study_yaml(), which run_study() and build_portfolio() use, refuses it too.
    err <- tryCatch(read_study_yaml(path), error = function(e) e)
    expect_s3_class(err, "seed_refused")
    expect_identical(conditionMessage(err), seed_sentence(paste0("`", v, "`")), info = v)
  }
})

test_that("run_study() stops on a refused seed before sim.data is loaded", {
  path <- demo_with_seed("seed: 017")
  root <- dirname(dirname(dirname(path)))
  err <- tryCatch(run_study("demo-301", out = file.path(root, "runs"), root = root, quiet = TRUE),
                  error = function(e) e)
  expect_s3_class(err, "study_check_error")
  expect_identical(err$problems, seed_sentence("`017`"))
  expect_false(dir.exists(file.path(root, "runs")))
})

test_that("plain whole numbers and quoted seeds pass, and a quoted seed reads as the same text", {
  passes <- list(
    "seed: 15" = 15L, "seed: 0" = 0L, "seed: -5" = -5L, "seed: 2147483647" = 2147483647L,
    "seed: -2147483647" = -2147483647L, "seed: 301 # with a comment" = 301L,
    "seed: \"017\"" = "017", "seed: '017'" = "017", "seed: 'abc'" = "abc", "seed: \"abc\"" = "abc",
    "seed: \"1e3\"" = "1e3", "seed: 'it''s'" = "it's", "seed: \"9007199254740993\" # big" = "9007199254740993",
    "seed  :  7" = 7L
  )
  for (line in names(passes)) {
    path <- demo_with_seed(line)
    expect_true(check_study(path), info = line)
    expect_identical(read_study_yaml(path)$seed, passes[[line]], info = line)
  }
  # The real demo-301 file.
  demo <- file.path(repo_root, "studies", "demo-301", "study.yaml")
  expect_true(check_study(demo))
  expect_identical(read_study_yaml(demo)$seed, 301L)
})

test_that("a seed the rule cannot find as its own line is refused, not passed", {
  not_found <- paste(
    "The study file has a seed, but not as one line `seed: <value>` at the start of a line;",
    "write it that way, as a plain whole number or as a quoted string."
  )
  # A quoted name.
  expect_identical(check_study(demo_with_seed("\"seed\": 017"), error = FALSE), not_found)
  expect_identical(check_study(demo_with_seed("'seed': 15"), error = FALSE), not_found)
  # The whole file as one mapping in braces.
  root <- local_temp("seed-flow-")
  dir.create(file.path(root, "studies", "x"), recursive = TRUE)
  flow <- file.path(root, "studies", "x", "study.yaml")
  writeLines("{format: study.portfolio/study/1, id: x, origin: simulated, seed: 017, study: {title: T}, build: {snapshots: [2024-06-30], treatment_codes: held}}", flow)
  expect_identical(check_study(flow, error = FALSE), not_found)
  # A line that looks like the seed but sits inside a quoted text: the real
  # seed is written with a quoted name, as 015 (13 here, 15 in sim.data).
  decoy <- demo_with_seed("\"seed\": 015\nnote: \"a\nseed: 15\n  b\"")
  expect_identical(check_study(decoy, error = FALSE), not_found)
  # A study with no seed is left to the schema, which says what is missing.
  none <- demo_with_seed("# no seed")
  expect_match(check_study(none, error = FALSE), "A simulated study needs `seed`", fixed = TRUE, all = FALSE)
})

test_that("only study files get the seed rule", {
  f <- local_temp("not-study-", fileext = ".yaml")
  writeLines(c("id: x", "seed: 017"), f)
  expect_identical(read_study_yaml(f, "portfolio")$seed, 15L)
  expect_identical(read_checked_yaml(f, "workflow")$seed, 15L)
})
