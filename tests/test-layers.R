# Layers 2 to 5 run through workr, one RunProject() call per layer folder.
# The fixture has two nested phases (2_standard/2_1_sdtm, 2_standard/2_2_operations)
# and one flat layer (3_adam), one trivial workflow each.

layers_fixture <- file.path(repo_root, "tests", "fixtures", "workr-layers")

fake_raw <- function() {
  list(Raw_SUBJ = data.frame(subjid = c("S2", "S1", "S3"), invid = c("A", "A", "B"), stringsAsFactors = FALSE))
}

test_that("nested and flat layer folders run with workr, each seeing the results before it", {
  skip_if_not_installed("workr")
  expect_equal(as.character(utils::packageVersion("workr")), "1.1.0")
  res <- run_layers(layers_fixture, fake_raw())
  expect_equal(names(res), c("2_standard/2_1_sdtm", "2_standard/2_2_operations", "3_adam"))
  expect_equal(names(res[["2_standard/2_1_sdtm"]]), "SDTM_DM")
  expect_equal(res[["2_standard/2_1_sdtm"]]$SDTM_DM$USUBJID, c("S1", "S2", "S3"))
  # 2.2 read 2.1's result; 3 read 2.1's result from the call before it.
  expect_equal(res[["2_standard/2_2_operations"]]$Operations_SITES$N, c(2, 1))
  expect_equal(res[["3_adam"]]$ADaM_ADSL$ENRLFL, rep("Y", 3))
  # Every folder is one of the listed layer folders.
  expect_true(all(names(res) %in% LAYER_FOLDERS$path))
})

test_that("a study with no later layers runs none", {
  expect_length(run_layers(local_temp("none-"), fake_raw()), 0)
  only_raw <- local_temp("only-raw-")
  dir.create(file.path(only_raw, "1_raw"), recursive = TRUE)
  expect_length(run_layers(only_raw, fake_raw()), 0)
})

test_that("a repeated result name stops the run before anything runs", {
  dir <- copy_dir(layers_fixture, local_temp("layers-"))
  # A second workflow in 3_adam whose Type and ID make SDTM_DM again.
  writeLines(c("meta:", "  Type: SDTM", "  ID: DM", "steps:",
               "  - name: workr::RunQuery", "    output: SDTM_DM",
               "    params:", "      df: Raw_SUBJ", "      strQuery: \"SELECT subjid FROM df\""),
             file.path(dir, "3_adam", "DM_again.yaml"))
  err <- expect_error(run_layers(dir, fake_raw()), "cannot run")
  expect_match(conditionMessage(err), "The result name `SDTM_DM` is used twice", fixed = TRUE)
  expect_match(conditionMessage(err), "2_standard/2_1_sdtm/DM.yaml", fixed = TRUE)
  expect_match(conditionMessage(err), "3_adam/DM_again.yaml", fixed = TRUE)
})

test_that("a result named like a raw table, or an unknown folder, stops the run", {
  dir <- copy_dir(layers_fixture, local_temp("layers-"))
  writeLines(c("meta:", "  Type: Raw", "  ID: SUBJ", "steps:",
               "  - name: workr::RunQuery", "    output: Raw_SUBJ",
               "    params:", "      df: Raw_SUBJ", "      strQuery: \"SELECT subjid FROM df\""),
             file.path(dir, "3_adam", "SUBJ.yaml"))
  expect_error(run_layers(dir, fake_raw()), "`Raw_SUBJ` is used twice: by raw table", fixed = TRUE)

  dir <- copy_dir(layers_fixture, local_temp("layers-"))
  dir.create(file.path(dir, "2_standard", "2_9_other"))
  expect_error(run_layers(dir, fake_raw()), "`2_standard/2_9_other` is not a layer folder", fixed = TRUE)
})

test_that("result names that differ only in letter case stop the run before anything runs", {
  dir <- copy_dir(layers_fixture, local_temp("layers-"))
  # sdtm_DM against 2.1's SDTM_DM, and raw_subj against the raw table Raw_SUBJ.
  writeLines(c("meta:", "  Type: sdtm", "  ID: DM", "steps:",
               "  - name: workr::RunQuery", "    output: sdtm_DM",
               "    params:", "      df: Raw_SUBJ", "      strQuery: \"SELECT subjid FROM df\""),
             file.path(dir, "3_adam", "dm_lower.yaml"))
  writeLines(c("meta:", "  Type: raw", "  ID: subj", "steps:",
               "  - name: workr::RunQuery", "    output: raw_subj",
               "    params:", "      df: Raw_SUBJ", "      strQuery: \"SELECT subjid FROM df\""),
             file.path(dir, "3_adam", "subj_lower.yaml"))
  err <- expect_error(run_layers(dir, fake_raw()), "cannot run")
  expect_match(conditionMessage(err),
               "The result names `SDTM_DM` (by 2_standard/2_1_sdtm/DM.yaml) and `sdtm_DM` (by 3_adam/dm_lower.yaml) differ only in letter case",
               fixed = TRUE)
  expect_match(conditionMessage(err),
               "The result names `Raw_SUBJ` (by raw table) and `raw_subj` (by 3_adam/subj_lower.yaml) differ only in letter case",
               fixed = TRUE)
})

test_that("a result from workr that differs only in letter case from one already taken stops the run", {
  skip_if_not_installed("workr")
  dir <- copy_dir(layers_fixture, local_temp("layers-"))
  # Stands in for workr: the plan's names pass, but the first call's result
  # comes back as raw_subj, so the run stops before 3_adam.
  testthat::local_mocked_bindings(
    RunProject = function(...) list("2_1_sdtm" = list(raw_subj = data.frame(a = 1)), "2_2_operations" = list()),
    .package = "workr"
  )
  expect_error(run_layers(dir, fake_raw()),
               "The result name `raw_subj` from 2_standard/2_1_sdtm differs only in letter case from `Raw_SUBJ`, which is already taken.",
               fixed = TRUE)
})

test_that("workr alone does not catch a repeated name, which is why the run checks", {
  skip_if_not_installed("workr")
  dir <- copy_dir(file.path(layers_fixture, "2_standard"), local_temp("layers-"))
  file.copy(file.path(dir, "2_1_sdtm", "DM.yaml"), file.path(dir, "2_1_sdtm", "DM2.yaml"))
  res <- suppressMessages(workr::RunProject(dir, lData = fake_raw()))
  expect_equal(names(res[["2_1_sdtm"]]), "SDTM_DM")
})
