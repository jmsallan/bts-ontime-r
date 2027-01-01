# Clock fields and UTC timestamps.
# Functions only: sourcing this file has no side effects.

#' Minutes since midnight of a clock field
#'
#' @param hhmm Character vector such as "0005" or "2400". "2400" is midnight at
#'   the end of the day, and gives 1440.
parse_hhmm <- function(hhmm) {
  valid <- is.na(hhmm) | grepl("^([01][0-9]|2[0-3])[0-5][0-9]$|^2400$", hhmm)
  if (!all(valid)) {
    stop(
      "Invalid clock times: ", paste(utils::head(unique(hhmm[!valid])), collapse = ", "),
      call. = FALSE
    )
  }
  as.integer(substr(hhmm, 1, 2)) * 60L + as.integer(substr(hhmm, 3, 4))
}

#' UTC offset of a time zone at given instants
#'
#' @param utc Instants, in seconds since 1970-01-01 UTC.
#' @param time_zone IANA names, one per instant.
#' @return Offsets in seconds.
utc_offset <- function(utc, time_zone) {
  offset <- rep(NA_real_, length(utc))
  for (tz in unique(time_zone[!is.na(time_zone)])) {
    i <- which(time_zone == tz & !is.na(utc))
    offset[i] <- as.POSIXlt(.POSIXct(utc[i], tz = tz))$gmtoff
  }
  offset
}

#' Convert local times to UTC
#'
#' When clocks go back, an hour is repeated and a local time has two possible
#' instants. When they go forward, an hour is skipped and a local time in it
#' does not exist: it is read with the offset in force before the change.
#'
#' @param date Local date.
#' @param minutes Minutes since local midnight.
#' @param time_zone IANA names.
#' @return A data frame with the `first` and `second` possible instants, in
#'   seconds since 1970-01-01 UTC (`second` is `NA` unless the time is repeated),
#'   and `kind`: "normal", "ambiguous" or "nonexistent".
local_to_utc <- function(date, minutes, time_zone) {
  local <- as.numeric(date) * 86400 + minutes * 60
  # Offsets in force on the day before and the day after.
  before <- utc_offset(local - 86400, time_zone)
  after <- utc_offset(local + 86400, time_zone)
  with_before <- local - before
  with_after <- local - after
  before_fits <- utc_offset(with_before, time_zone) == before
  after_fits <- utc_offset(with_after, time_zone) == after

  ambiguous <- before_fits & after_fits & before != after
  nonexistent <- !before_fits & !after_fits
  kind <- ifelse(ambiguous, "ambiguous", ifelse(nonexistent, "nonexistent", "normal"))
  data.frame(
    first = ifelse(before_fits | nonexistent, with_before, with_after),
    second = ifelse(ambiguous, with_after, NA_real_),
    kind = kind
  )
}

#' Does an instant match a reported local clock time?
#'
#' @param utc Instants, in seconds since 1970-01-01 UTC.
#' @param time_zone IANA names.
#' @param hhmm Reported clock times.
#' @return `NA` if any of the values is missing.
matches_clock <- function(utc, time_zone, hhmm) {
  local <- utc + utc_offset(utc, time_zone)
  (local %/% 60) %% 1440 == parse_hhmm(hhmm) %% 1440
}

#' Add UTC timestamps and the flags about times
#'
#' Timestamps are anchored on the scheduled departure, to which durations and
#' delays are added. They are then converted back to local time and compared
#' with the clock times reported by BTS. Differences are flagged, not corrected.
#' See the decision log in `docs/02-data-cleaning.qmd`.
#'
#' @param flights Flights with clean names and types, and `status`.
#' @param airports Reference table of airports.
#' @return `flights` with `sched_dep_utc`, `sched_arr_utc`, `dep_utc`, `arr_utc`,
#'   `flag_day_shift`, `flag_dst`, `flag_schedule` and `flag_clock`.
add_utc_times <- function(flights, airports) {
  origin_tz <- airports$time_zone[match(flights$origin_airport_id, airports$airport_id)]
  dest_tz <- airports$time_zone[match(flights$dest_airport_id, airports$airport_id)]
  if (anyNA(origin_tz) || anyNA(dest_tz)) {
    unknown <- unique(c(
      flights$origin[is.na(origin_tz)], flights$dest[is.na(dest_tz)]
    ))
    stop("Airports without a time zone: ", paste(unknown, collapse = ", "), call. = FALSE)
  }

  # Scheduled times. A repeated local time takes the instant that agrees with
  # the scheduled arrival, if it is only the second one; otherwise the first.
  departure <- local_to_utc(
    flights$flight_date, parse_hhmm(flights$sched_dep_time), origin_tz
  )
  duration <- flights$sched_elapsed_time * 60
  agrees <- function(utc) {
    matches_clock(utc + duration, dest_tz, flights$sched_arr_time) %in% TRUE
  }
  use_second <- !is.na(departure$second) & agrees(departure$second) & !agrees(departure$first)
  sched_dep <- ifelse(use_second, departure$second, departure$first)
  sched_arr <- sched_dep + duration

  # Actual times. With a departure scheduled at 2400, BTS can count the delay
  # from the start of the day, which adds 1440 minutes to it.
  day_shift <- (flights$sched_dep_time == "2400" & flights$dep_delay >= 1440) %in% TRUE
  dep <- sched_dep + (flights$dep_delay - ifelse(day_shift, 1440, 0)) * 60
  elapsed <- ifelse(
    flights$status == "diverted",
    flights$div_actual_elapsed_time, flights$actual_elapsed_time
  )
  negative <- (elapsed < 0) %in% TRUE
  elapsed[negative] <- NA
  arr <- dep + elapsed * 60

  differs <- function(utc, time_zone, hhmm) {
    matches_clock(utc, time_zone, hhmm) %in% FALSE
  }
  as_utc <- function(x) .POSIXct(x, tz = "UTC")
  flights$sched_dep_utc <- as_utc(sched_dep)
  flights$sched_arr_utc <- as_utc(sched_arr)
  flights$dep_utc <- as_utc(dep)
  flights$arr_utc <- as_utc(arr)
  flights$flag_day_shift <- day_shift
  flights$flag_dst <- departure$kind != "normal"
  flights$flag_schedule <- is.na(flights$sched_elapsed_time) |
    (flights$sched_elapsed_time < 15) %in% TRUE |
    differs(sched_arr, dest_tz, flights$sched_arr_time)
  flights$flag_clock <- negative |
    differs(dep, origin_tz, flights$dep_time) |
    differs(arr, dest_tz, flights$arr_time)
  flights
}
