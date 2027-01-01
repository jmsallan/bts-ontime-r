# Write and read the clean dataset, in Parquet.
# Functions only: sourcing this file has no side effects.

#' Path of the file of one month
#'
#' The folders give the year and the month, so arrow reads them as columns.
#'
#' @param dir Folder of the dataset.
#' @param year,month Period.
month_path <- function(dir, year, month) {
  file.path(dir, sprintf("year=%d", year), sprintf("month=%d", month), "part-0.parquet")
}

#' Write one month
#'
#' It is written to a temporary name first, so the dataset never has an
#' incomplete file.
#'
#' @param flights Result of `clean_month()`.
#' @inheritParams month_path
write_month <- function(flights, dir, year, month) {
  path <- month_path(dir, year, month)
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  # arrow ignores the files whose names start with a dot.
  part <- file.path(dirname(path), ".part-0.parquet")
  on.exit(unlink(part))
  arrow::write_parquet(
    flights[setdiff(names(flights), c("year", "month"))], part,
    compression = "zstd"
  )
  if (!file.rename(part, path)) stop("Could not save ", path, call. = FALSE)
  invisible(path)
}

#' Read one month of the clean dataset
#'
#' @inheritParams month_path
read_clean_month <- function(dir, year, month) {
  path <- month_path(dir, year, month)
  if (!file.exists(path)) stop("File not found: ", path, call. = FALSE)
  flights <- arrow::read_parquet(path)
  tibble::add_column(
    flights,
    year = as.integer(year), month = as.integer(month), .before = 1
  )
}

#' Months to process, from the command line
#'
#' @param args Arguments: `--year=YYYY` and `--month=M`, both optional.
#' @param config Project configuration, which gives the default values.
#' @return A data frame with `year` and `month`.
chosen_periods <- function(args, config) {
  unknown <- args[!grepl("^(--year=[0-9]{4}|--month=([1-9]|0[1-9]|1[0-2]))$", args)]
  if (length(unknown) > 0) {
    stop("Unknown option: ", paste(unknown, collapse = " "), call. = FALSE)
  }
  value <- function(name, default) {
    found <- grep(paste0("^--", name, "="), args, value = TRUE)
    if (length(found) == 0) default else as.integer(sub(".*=", "", found))
  }
  expand.grid(month = value("month", config$months), year = value("year", config$years))
}
