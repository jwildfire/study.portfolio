# These tests read schema/study.schema.json itself, so a rule added to the
# schema without the check enforcing it fails here.

schema <- study_schema()
sim <- read_study_yaml(example("valid", "simulated-small.yaml"))
pub <- read_study_yaml(example("valid", "public-pilot.yaml"))

problems_of <- function(doc) study_problems(write_study(doc))

# Every place in the schema that is an object with properties, with the
# path to it, and the subschemas the walk should visit.
walk_schema <- function(node, path = character(), f) {
  f(node, path)
  for (k in names(node$properties)) walk_schema(node$properties[[k]], c(path, k), f)
  if (is.list(node$items)) walk_schema(node$items, c(path, "[]"), f)
}

get_in <- function(x, path) { for (p in path) x <- x[[p]]; x }
set_in <- function(x, path, value) {
  if (length(path) == 1) { x[path] <- list(value); return(x) }
  x[[path[1]]] <- set_in(x[[path[1]]], path[-1], value)
  x
}
drop_in <- function(x, path) {
  if (length(path) == 1) { x[[path]] <- NULL; return(x) }
  x[[path[1]]] <- drop_in(x[[path[1]]], path[-1])
  x
}

test_that("the schema uses only keywords the check applies", {
  used <- character()
  collect <- function(x) {
    if (!is.list(x) || is.null(names(x))) { if (is.list(x)) lapply(x, collect); return() }
    keys <- names(x)
    used <<- c(used, keys)
    for (k in keys) {
      if (k %in% c("properties")) lapply(x[[k]], collect)
      else if (k %in% c("items", "if", "then", "not")) collect(x[[k]])
      else if (k %in% c("allOf", "anyOf")) lapply(x[[k]], collect)
      else if (k == "additionalProperties" && is.list(x[[k]])) collect(x[[k]])
    }
  }
  collect(schema)
  unknown <- setdiff(unique(used), c(SUPPORTED_KEYWORDS, ANNOTATION_KEYWORDS))
  expect_equal(unknown, character(), info = paste("Not enforced:", paste(unknown, collapse = ", ")))
  expect_equal(schema[["$schema"]], "https://json-schema.org/draft/2020-12/schema")
})

test_that("every required key in the schema is enforced", {
  n <- 0
  walk_schema(schema, f = function(node, path) {
    if ("[]" %in% path) return()
    for (key in unlist(node$required)) {
      doc <- if (!is.null(get_in(sim, path)) && !is.null(get_in(sim, c(path, key)))) sim else pub
      if (is.null(get_in(doc, c(path, key)))) next
      p <- problems_of(drop_in(doc, c(path, key)))
      expect_true(any(grepl(paste0("`", key, "`"), p, fixed = TRUE)),
                  info = paste("dropping", paste(c(path, key), collapse = "."), "gave:", paste(p, collapse = " | ")))
      n <<- n + 1
    }
  })
  # format, id, origin, study, study.title, build.snapshots,
  # build.treatment_codes and the four source keys.
  expect_gte(n, 11)
})

test_that("every enum and const in the schema is enforced", {
  n <- 0
  walk_schema(schema, f = function(node, path) {
    if (is.null(node$enum) && is.null(node$const)) return()
    if ("[]" %in% path) return()
    doc <- if (!is.null(get_in(sim, path))) sim else pub
    for (allowed in c(unlist(node$enum), node$const)) {
      expect_length(problems_of(set_in(doc, path, allowed)) |> setdiff(
        # changing origin alone breaks the origin rules; that is tested below
        grep("^A (simulated|public) study", problems_of(set_in(doc, path, allowed)), value = TRUE)
      ), 0)
    }
    p <- problems_of(set_in(doc, path, "not-an-allowed-value"))
    expect_true(any(grepl(paste0("`", paste(path, collapse = "."), "` is `not-an-allowed-value`"), p, fixed = TRUE)),
                info = paste(paste(path, collapse = "."), "gave:", paste(p, collapse = " | ")))
    n <<- n + 1
  })
  # format, origin, build.treatment_codes, source.starts_at
  expect_equal(n, 4)
})

test_that("every pattern, type and closed object in the schema is enforced", {
  walk_schema(schema, f = function(node, path) {
    if ("[]" %in% path || !length(path)) return()
    doc <- if (!is.null(get_in(sim, path))) sim else pub
    if (is.null(get_in(doc, path))) return()
    if (!is.null(node$pattern)) {
      p <- problems_of(set_in(doc, path, "Not Valid!"))
      expect_true(any(grepl("not in the right form", p)), info = paste(path, collapse = "."))
    }
    if (isFALSE(node$additionalProperties)) {
      p <- problems_of(set_in(doc, c(path, "not_a_setting"), 1L))
      expect_true(any(grepl("does not know: `not_a_setting`", p, fixed = TRUE)), info = paste(path, collapse = "."))
    }
    if (identical(unlist(node$type), "object")) {
      p <- problems_of(set_in(doc, path, "text"))
      expect_true(any(grepl("must be a set of named settings", p)), info = paste(path, collapse = "."))
    }
  })
  p <- problems_of(set_in(sim, "not_a_part", 1L))
  expect_true(any(grepl("does not know: `not_a_part`", p, fixed = TRUE)))
})

test_that("every origin rule in the schema's allOf is enforced", {
  rules <- schema$allOf
  expect_length(rules, 2)
  for (rule in rules) {
    origin <- rule[["if"]]$properties$origin$const
    doc <- if (origin == "simulated") sim else pub
    for (key in unlist(rule[["then"]]$required)) {
      p <- problems_of(drop_in(doc, key))
      expect_true(any(grepl(sprintf("A %s study needs `%s`", origin, key), p, fixed = TRUE)), info = key)
    }
    refused <- unlist(lapply(rule[["then"]][["not"]]$anyOf, function(s) unlist(s$required)))
    for (key in refused) {
      other <- if (origin == "simulated") pub else sim
      value <- get_in(other, key) %||% list(x = 1L)
      p <- problems_of(set_in(doc, key, value))
      expect_true(any(grepl(sprintf("A %s study must not have `%s`", origin, key), p, fixed = TRUE)), info = key)
    }
  }
})

test_that("snapshots must be real dates, given once, in order", {
  snaps <- function(...) { s <- list(...); attr(s, "yaml_seq") <- TRUE; set_in(sim, c("build", "snapshots"), s) }
  expect_length(problems_of(snaps("2024-01-31", "2024-02-29")), 0)
  expect_match(problems_of(snaps("2023-02-29")), "is not a real date")
  expect_match(problems_of(snaps("2024-1-31")), "is not a real date")
  expect_match(problems_of(snaps("2024-06-30", "2024-06-30")), "more than once")
  expect_match(problems_of(snaps("2024-06-30", "2024-01-31")), "out of order")
  expect_match(problems_of(snaps()), "is empty")
})
