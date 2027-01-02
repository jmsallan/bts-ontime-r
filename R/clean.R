# Clean one month of flights.
# Functions only: sourcing this file has no side effects.
# clean_month() uses add_utc_times() from R/datetime.R.
# Each rule is explained in the decision log of docs/02-data-cleaning.qmd.

#' Convert a column to its final type
#'
#' @param x Column as read by `read_raw_csv()`.
#' @param type Type given by the schema.
#' @param name Name of the column, for the error message.
convert_type <- function(x, type, name) {
  invalid <- switch(type,
    integer = !is.na(x) & x != round(x),
    logical = !is.na(x) & !x %in% c(0, 1),
    FALSE
  )
  if (any(invalid)) {
    stop("Column ", name, " has values that are not ", type, ".", call. = FALSE)
  }
  switch(type, integer = as.integer(x), logical = as.logical(x), x)
}

#' Status of a flight
#'
#' @param cancelled,diverted Logical vectors.
#' @return "completed", "cancelled" or "diverted".
flight_status <- function(cancelled, diverted) {
  if (anyNA(cancelled) || anyNA(diverted)) {
    stop("There are flights without a cancelled or diverted indicator.", call. = FALSE)
  }
  if (any(cancelled & diverted)) {
    stop("There are flights both cancelled and diverted.", call. = FALSE)
  }
  ifelse(cancelled, "cancelled", ifelse(diverted, "diverted", "completed"))
}

#' Keep, rename and convert columns as the schema says, and add the status
#'
#' @param flights Result of `read_raw_csv()`.
#' @param schema Result of `read_schema()`.
apply_schema <- function(flights, schema) {
  columns <- lapply(seq_len(nrow(schema)), \(i) {
    convert_type(flights[[schema$raw_name[i]]], schema$type[i], schema$raw_name[i])
  })
  names(columns) <- schema$clean_name
  clean <- tibble::as_tibble(columns[schema$kept])
  clean$status <- flight_status(columns$cancelled, columns$diverted)
  clean
}

#' Flights that landed at a diversion airport but are not counted as diverted
#'
#' Nearly all of them returned to the origin airport. If there is no landing time
#' at the diversion airport, there is no sign that the flight landed there.
#'
#' @param flights Flights with clean names.
flag_air_return <- function(flights) {
  flights$status != "diverted" & !is.na(flights$div1_airport) &
    !is.na(flights$div1_wheels_on)
}

#' Delayed flights with the five causes at 0 or missing
#'
#' @param flights Flights with clean names.
flag_no_cause <- function(flights) {
  causes <- flights[c(
    "carrier_delay", "weather_delay", "nas_delay", "security_delay", "late_aircraft_delay"
  )]
  none_given <- rowSums(!is.na(causes)) == 0
  (rowSums(causes) == 0) %in% TRUE | (none_given & flights$arr_del15 %in% TRUE)
}

#' Flights with an average air speed over 700 mph
#'
#' @param flights Flights with clean names.
flag_speed <- function(flights) {
  (flights$distance / (flights$air_time / 60) > 700) %in% TRUE
}

#' Clean one month
#'
#' No row is removed and no value reported by BTS is changed. Doubtful values
#' are marked in the `flag_*` columns.
#'
#' @param flights Result of `read_month()`.
#' @param schema Result of `read_schema()`.
#' @param airports Reference table of airports.
#' @return A tibble with the columns kept in the schema and those of
#'   `metadata/derived_columns.csv`.
clean_month <- function(flights, schema, airports) {
  clean <- apply_schema(flights, schema)
  clean <- add_utc_times(clean, airports)
  clean$flag_air_return <- flag_air_return(clean)
  clean$flag_no_cause <- flag_no_cause(clean)
  clean$flag_speed <- flag_speed(clean)
  clean
}
