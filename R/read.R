# Read the raw BTS on-time performance files.
# Functions only: sourcing this file has no side effects.
# read_month() uses build_url() and read_manifest() from R/download.R.

#' Read the column schema
#'
#' @param path Path to `metadata/schema.csv`.
#' @return A data frame with one row per raw column; `kept` is logical.
read_schema <- function(path) {
  schema <- utils::read.csv(path, colClasses = "character", na.strings = character())
  schema$kept <- as.logical(schema$kept)
  schema
}

#' Column names in the first line of a raw CSV
#'
#' @param line First line of the file.
#' @return Character vector. An unnamed column gives an empty string.
parse_header <- function(line) {
  scan(
    text = line, what = character(), sep = ",", quote = "\"",
    strip.white = FALSE, quiet = TRUE
  )
}

#' Check the columns of a raw CSV against the schema
#'
#' BTS ends each line with a comma, which creates an unnamed last column. It is
#' the only column that may be missing from the schema.
#'
#' @param header Result of `parse_header()`.
#' @param schema Result of `read_schema()`.
#' @return `NULL`, invisibly. Fails if a column is unknown, missing or repeated.
check_columns <- function(header, schema) {
  if (header[length(header)] == "") header <- header[-length(header)]
  unknown <- setdiff(header, schema$raw_name)
  missing <- setdiff(schema$raw_name, header)
  repeated <- unique(header[duplicated(header)])
  found <- c(
    if (length(unknown) > 0) paste0("unknown: ", paste(unknown, collapse = ", ")),
    if (length(missing) > 0) paste0("missing: ", paste(missing, collapse = ", ")),
    if (length(repeated) > 0) paste0("repeated: ", paste(repeated, collapse = ", "))
  )
  if (length(found) > 0) {
    stop(
      "The columns do not match the schema. ", paste(found, collapse = "; "),
      call. = FALSE
    )
  }
  invisible(NULL)
}

#' Column types used to read a raw CSV
#'
#' BTS writes whole numbers and indicators with decimals ("15.00", "1.00"), so
#' both are read as double. They take their final type when they are cleaned.
#'
#' @inheritParams check_columns
#' @return A readr column specification, in the order of `header`. Unnamed
#'   columns are skipped.
raw_col_types <- function(header, schema) {
  codes <- c(character = "c", date = "D", integer = "d", logical = "d")
  types <- codes[schema$type[match(header, schema$raw_name)]]
  types[header == ""] <- "-"
  if (anyNA(types)) {
    stop("The schema has columns without a valid type.", call. = FALSE)
  }
  paste(types, collapse = "")
}

#' Read a raw CSV with the types given by the schema
#'
#' All the columns are returned with their original names. Only empty fields are
#' read as `NA`. A value that does not fit its type, or a line with a wrong
#' number of fields, is an error.
#'
#' @param open_file Function without arguments that returns a new connection to
#'   the CSV, open for reading in binary mode.
#' @param schema Result of `read_schema()`.
#' @return A tibble with one row per flight.
read_raw_csv <- function(open_file, schema) {
  con <- open_file()
  header <- tryCatch(
    parse_header(readLines(con, n = 1, warn = FALSE)),
    finally = close(con)
  )
  if (length(header) == 0) stop("The CSV is empty.", call. = FALSE)
  check_columns(header, schema)

  col_names <- header
  col_names[header == ""] <- "unnamed"
  con <- open_file()
  on.exit(close(con))
  # The warning of readr on parsing problems is replaced by the error below.
  flights <- suppressWarnings(
    readr::read_csv(
      con,
      col_names = col_names,
      col_types = raw_col_types(header, schema),
      skip = 1,
      na = "",
      trim_ws = FALSE,
      lazy = FALSE,
      progress = FALSE
    ),
    classes = "vroom_parse_issue"
  )

  problems <- readr::problems(flights)
  if (nrow(problems) > 0) {
    first <- problems[1, ]
    stop(
      nrow(problems), " values could not be read. First one: data row ", first$row,
      ", column ", first$col, ", expected ", first$expected,
      ", found ", first$actual, ".",
      call. = FALSE
    )
  }
  flights
}

#' Read one downloaded month
#'
#' The CSV is read from the ZIP, without extracting it to the project. The
#' number of rows must be the one recorded in the manifest.
#'
#' @param year,month Period to read.
#' @param config Project configuration (see `config.yml`).
#' @return A tibble with one row per flight and the original column names.
read_month <- function(year, month, config) {
  manifest <- read_manifest(config$paths$manifest)
  known <- manifest[manifest$year == year & manifest$month == month, ]
  if (nrow(known) != 1) {
    stop(
      sprintf("%d-%02d is not in the manifest. Download it first.", year, month),
      call. = FALSE
    )
  }
  url <- build_url(config$source$url_template, year, month)
  zip_path <- file.path(config$paths$raw, basename(url))
  if (!file.exists(zip_path)) {
    stop("File not found: ", zip_path, ". Download it first.", call. = FALSE)
  }

  flights <- read_raw_csv(
    function() unz(zip_path, known$csv_name, open = "rb"),
    read_schema(config$paths$schema)
  )
  if (nrow(flights) != known$n_rows) {
    stop(
      sprintf(
        "%d rows read for %d-%02d, but the manifest records %d.",
        nrow(flights), year, month, known$n_rows
      ),
      call. = FALSE
    )
  }
  flights
}
