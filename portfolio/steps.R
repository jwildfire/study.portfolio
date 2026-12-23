# Steps the study's own workflows (layers 2 to 5) can call by name.
#
# Sourced by run.R into the global environment, so a workflow step written as
# `name: RunSQL` finds it: workr looks for a step function there first.

# RunSQL(lData, strQuery): runs one SQL query on any of the tables in lData.
#
# workr::RunQuery (and gsm.core's) takes one data frame, called `df` in the
# query, so it cannot join two tables. RunSQL registers each data frame in
# lData whose name appears in the query as a whole word, by that name, in a
# fresh in-memory duckdb, runs the query and returns the result as a data
# frame. Nothing is copied to disk and the database is closed afterwards.
# The query cannot reach a file or the network: external access is switched
# off before it runs, so read_csv('...'), COPY, ATTACH and extension installs
# all fail, while the registered tables still work.
#
# In a workflow:
#   steps:
#     - name: RunSQL
#       output: SDTM_DM
#       params:
#         lData: lData
#         strQuery: "SELECT ... FROM Raw_SUBJ s LEFT JOIN Raw_Death d ON ..."
#
# Every query should end with ORDER BY on a key, so the rows come back in the
# same order each run.
RunSQL <- function(lData, strQuery) {
  if (!is.list(lData)) stop("RunSQL: `lData` must be a list of tables.", call. = FALSE)
  if (!is.character(strQuery) || length(strQuery) != 1) {
    stop("RunSQL: `strQuery` must be one SQL query.", call. = FALSE)
  }
  tables <- names(lData)[vapply(names(lData), function(n) {
    is.data.frame(lData[[n]]) && grepl(paste0("\\b", n, "\\b"), strQuery, perl = TRUE)
  }, logical(1))]
  if (!length(tables)) stop("RunSQL: the query names none of the tables it was given.", call. = FALSE)
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  DBI::dbExecute(con, "SET enable_external_access = false")
  for (n in tables) duckdb::duckdb_register(con, n, lData[[n]])
  out <- DBI::dbGetQuery(con, strQuery)
  rownames(out) <- NULL
  out
}
