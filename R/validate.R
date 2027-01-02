# Checks run on every cleaned month.
# Functions only: sourcing this file has no side effects.

#' Columns and types that a clean month must have
#'
#' @param schema Result of `read_schema()`.
#' @param derived Contents of `metadata/derived_columns.csv`.
#' @return Named character vector: R class of each column.
expected_columns <- function(schema, derived) {
  classes <- c(
    character = "character", integer = "integer", logical = "logical",
    date = "Date", datetime = "POSIXct"
  )
  kept <- schema[schema$kept, ]
  stats::setNames(
    classes[c(kept$type, derived$type)], c(kept$clean_name, derived$clean_name)
  )
}

#' Check a clean month
#'
#' @param flights Result of `clean_month()`, or the same month read from the
#'   clean dataset.
#' @param year,month Period of the file.
#' @param n_rows Number of rows of the raw file, as recorded in the manifest.
#' @param expected Result of `expected_columns()`.
#' @param raw Raw month, used to check the status against the BTS indicators.
#'   If it is `NULL`, that check is left out.
#' @return A data frame with one row per check: `check`, `failures` (number of
#'   flights, columns, days or airports that do not meet it) and `passed`.
validate_month <- function(flights, year, month, n_rows, expected, raw = NULL) {
  classes <- vapply(flights, \(x) class(x)[1], character(1))
  wrong_columns <- union(
    union(setdiff(names(expected), names(classes)), setdiff(names(classes), names(expected))),
    names(which(classes[names(expected)] != expected))
  )
  if (length(wrong_columns) > 0) {
    # The other checks need the right columns.
    return(check_result(c("columns and types are the documented ones" = length(wrong_columns))))
  }

  first_day <- as.Date(sprintf("%d-%02d-01", year, month))
  days <- seq(first_day, by = "day", length.out = 31)
  days <- days[format(days, "%m") == format(first_day, "%m")]
  key <- flights[c(
    "flight_date", "carrier", "flight_number", "origin_airport_id",
    "dest_airport_id", "sched_dep_time"
  )]
  causes <- flights[c(
    "carrier_delay", "weather_delay", "nas_delay", "security_delay", "late_aircraft_delay"
  )]
  given <- rowSums(!is.na(causes))
  late <- flights$arr_del15 %in% TRUE
  flags <- flights[startsWith(names(flights), "flag_")]
  n <- function(condition) sum(is.na(condition) | condition)

  failures <- c(
    "columns and types are the documented ones" = 0,
    "rows are those of the raw file" = abs(nrow(flights) - n_rows),
    "dates are in the month of the file" = n(
      !flights$flight_date %in% days | flights$year != year | flights$month != month
    ),
    "every day of the month is present" = length(setdiff(days, flights$flight_date)),
    "the key of each flight is unique" = sum(duplicated(key)),
    "status is a known value" = n(
      !flights$status %in% c("completed", "cancelled", "diverted")
    ),
    "only cancelled flights have a cancellation code" = n(
      (flights$status == "cancelled") != !is.na(flights$cancellation_code)
    ),
    "delay indicators agree with the delays" =
      sum(!same(flights$arr_del15, flights$arr_delay >= 15)) +
        sum(!same(flights$dep_del15, flights$dep_delay >= 15)),
    "causes are given only for flights 15 minutes late or more" = sum(given > 0 & !late),
    "flights 15 minutes late or more have the five causes, unless flagged" = sum(
      late & given != 5 & !(flights$flag_no_cause & given == 0),
      na.rm = TRUE
    ),
    "causes add up to the arrival delay, unless flagged" = sum(
      late & !flights$flag_no_cause & rowSums(causes) != flights$arr_delay,
      na.rm = TRUE
    ),
    "every flight has a scheduled departure in UTC" = sum(is.na(flights$sched_dep_utc)),
    "flags are never missing" = sum(is.na(flags)),
    "no airport has schedules that suggest a wrong time zone" =
      length(suspicious_airports(flights))
  )
  if (!is.null(raw)) {
    failures["status agrees with the BTS indicators"] <- if (nrow(raw) == nrow(flights)) {
      n((flights$status == "cancelled") != (raw$Cancelled == 1)) +
        n((flights$status == "diverted") != (raw$Diverted == 1))
    } else {
      nrow(raw)
    }
  }
  check_result(failures)
}

#' Arrange the results of the checks
#'
#' @param failures Named vector: number of failures of each check.
check_result <- function(failures) {
  data.frame(
    check = names(failures), failures = as.integer(failures),
    passed = unname(failures == 0), row.names = NULL
  )
}

#' Are two vectors equal, element by element, missing values included?
#'
#' @param x,y Vectors of the same length.
same <- function(x, y) {
  (is.na(x) & is.na(y)) | (x == y) %in% TRUE
}

#' Airports with many inconsistent schedules
#'
#' With a wrong time zone, the scheduled arrival would disagree in nearly all
#' the flights of the airport. Errors in single flights are only flagged.
#'
#' @param flights Clean flights.
#' @param min_flights Airports with fewer flights are not checked.
#' @param max_share Largest share of flagged flights accepted.
#' @return IDs of the airports.
suspicious_airports <- function(flights, min_flights = 20, max_share = 0.1) {
  airport <- c(flights$origin_airport_id, flights$dest_airport_id)
  flagged <- rep(flights$flag_schedule, 2)
  total <- tapply(flagged, airport, length)
  share <- tapply(flagged, airport, mean)
  names(share)[total >= min_flights & share > max_share]
}

#' Stop if a check has failed
#'
#' @param results Result of `validate_month()`.
#' @param period Text that identifies the month.
stop_if_failed <- function(results, period) {
  failed <- results[!results$passed, ]
  if (nrow(failed) > 0) {
    stop(
      period, " does not pass the validation: ",
      paste0(failed$check, " (", failed$failures, " failures)", collapse = "; "),
      call. = FALSE
    )
  }
  invisible(results)
}

#' Save the results of one month, replacing earlier ones
#'
#' @param results Result of `validate_month()`.
#' @param year,month Period.
#' @param path Path to `metadata/validation_results.csv`.
save_results <- function(results, year, month, path) {
  results <- cbind(year = as.integer(year), month = as.integer(month), results)
  if (file.exists(path)) {
    saved <- utils::read.csv(path)
    results <- rbind(saved[!(saved$year == year & saved$month == month), ], results)
  }
  # order() keeps the order of the checks within a month.
  results <- results[order(results$year, results$month), ]
  utils::write.csv(results, path, row.names = FALSE)
}
