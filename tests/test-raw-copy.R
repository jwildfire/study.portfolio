test_that("demo-301's copy of sim.data's workflows matches its SOURCE.json", {
  src <- check_raw_copy(raw_copy_dir)
  expect_equal(src$repository, "jwildfire/sim.data")
  expect_equal(src$commit, "0db809af251fed9df54650badfb7067b71928425")
  expect_equal(src$tree, "d3f92c4a7cf9c6e738a7546c52c5c6bdb5efb62d")
  expect_equal(src$path, "inst/workflows")
  expect_equal(src$license, "Apache-2.0")
  expect_length(check_raw_copy(raw_copy_dir, error = FALSE), 0)
  # Every sha256 is listed, one per file, and the file is there.
  expect_setequal(names(src$files), raw_copy_files(raw_copy_dir))
  expect_true(all(grepl("^[0-9a-f]{64}$", unlist(src$files))))
  # The study pins the same commit.
  doc <- read_study_yaml(file.path(repo_root, "studies", "demo-301", "study.yaml"))
  expect_equal(doc$build$packages$sim.data, src$commit)
})

test_that("the copy check fails on a changed, an added or a missing file", {
  copy <- copy_dir(raw_copy_dir, local_temp("raw-copy-"))
  expect_length(check_raw_copy(copy, error = FALSE), 0)

  f <- file.path(copy, "leaf", "raw_randomization.yaml")
  txt <- readLines(f)
  writeLines(sub("Arm B", "Arm C", txt, fixed = TRUE), f)
  p <- check_raw_copy(copy, error = FALSE)
  expect_match(p, "leaf/raw_randomization.yaml` has changed", fixed = TRUE, all = FALSE)
  expect_error(check_raw_copy(copy), "no longer matches its SOURCE.json")
  writeLines(txt, f)
  expect_length(check_raw_copy(copy, error = FALSE), 0)

  writeLines("meta: {}", file.path(copy, "leaf", "extra.yaml"))
  expect_match(check_raw_copy(copy, error = FALSE), "extra.yaml` is in the copy but not in SOURCE.json", fixed = TRUE)
  unlink(file.path(copy, "leaf", "extra.yaml"))

  file.remove(file.path(copy, "README.md"))
  expect_match(check_raw_copy(copy, error = FALSE), "README.md` is listed in SOURCE.json but missing", fixed = TRUE)
})

test_that("the copy's tree hash is worked out from its bytes", {
  files <- raw_copy_files(raw_copy_dir)
  expect_equal(git_tree_id(raw_copy_dir, files), "d3f92c4a7cf9c6e738a7546c52c5c6bdb5efb62d")
  # The same bytes under another name make another tree.
  copy <- copy_dir(raw_copy_dir, local_temp("raw-copy-"))
  file.rename(file.path(copy, "README.md"), file.path(copy, "README.txt"))
  renamed <- sort_c(sub("README.md", "README.txt", files, fixed = TRUE))
  expect_false(identical(git_tree_id(copy, renamed), "d3f92c4a7cf9c6e738a7546c52c5c6bdb5efb62d"))
})

test_that("the copy matches the clone of sim.data, when there is one", {
  skip_if_not(dir.exists(deps_clone), "no clone of sim.data at .deps/sim.data")
  expect_length(compare_raw_copy_to_clone(raw_copy_dir, deps_clone), 0)
  copy <- copy_dir(raw_copy_dir, local_temp("raw-copy-"))
  cat("# planted\n", file = file.path(copy, "leaf", "raw_ae.yaml"), append = TRUE)
  expect_match(compare_raw_copy_to_clone(copy, deps_clone), "raw_ae.yaml` differs from the clone", fixed = TRUE)
})

test_that("manifest.csv names the same sim.data commit and tree", {
  m <- utils::read.csv(file.path(repo_root, "manifest.csv"), stringsAsFactors = FALSE, na.strings = "")
  src <- jsonlite::read_json(file.path(raw_copy_dir, "SOURCE.json"))
  row <- m[m$package == "sim.data", ]
  expect_equal(nrow(row), 1)
  expect_equal(row$repository, src$repository)
  expect_equal(row$commit, src$commit)
  expect_equal(row$tree, src$tree)
  expect_true(all(c("workr", "R") %in% m$package))
})
