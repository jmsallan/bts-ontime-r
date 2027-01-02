# Cleaning rules, tested on real rows of the files of 2024 and 2025 (see fixtures/README.md).
for (file in c("read.R", "datetime.R", "clean.R")) {
  source(testthat::test_path("..", "..", "R", file), local = TRUE)
}
root <- testthat::test_path("..", "..")
schema <- read_schema(file.path(root, "metadata", "schema.csv"))
derived <- utils::read.csv(file.path(root, "metadata", "derived_columns.csv"))
airports <- utils::read.csv(file.path(root, "data", "reference", "airports.csv"))
raw <- do.call(rbind, lapply(
  c("on_time_2024_sample.csv", "on_time_2025_sample.csv"),
  \(name) read_raw_csv(
    function() file(testthat::test_path("fixtures", name), open = "rb"), schema
  )
))
clean <- clean_month(raw, schema, airports)

# The flight with the given date, carrier, number and origin.
flight <- function(date, carrier, number, origin) {
  row <- clean[
    clean$flight_date == as.Date(date) & clean$carrier == carrier &
      clean$flight_number == number & clean$origin == origin,
  ]
  stopifnot(nrow(row) == 1)
  row
}
utc <- function(x) as.POSIXct(x, tz = "UTC")

test_that("no row is lost and the columns are the documented ones", {
  expect_equal(nrow(clean), nrow(raw))
  expect_setequal(names(clean), c(schema$clean_name[schema$kept], derived$clean_name))
})

test_that("columns have the documented types", {
  documented <- rbind(schema[schema$kept, c("clean_name", "type")], derived[c("clean_name", "type")])
  classes <- c(
    character = "character", integer = "integer", logical = "logical",
    date = "Date", datetime = "POSIXct"
  )
  actual <- vapply(clean[documented$clean_name], \(x) class(x)[1], character(1))
  expect_equal(unname(actual), unname(classes[documented$type]))
})

test_that("reported values are not changed", {
  kept <- schema[schema$kept, ]
  for (i in seq_len(nrow(kept))) {
    value <- clean[[kept$clean_name[i]]]
    if (is.logical(value)) value <- as.numeric(value) # BTS writes 0 and 1
    expect_equal(
      value, raw[[kept$raw_name[i]]],
      ignore_attr = TRUE, label = kept$clean_name[i]
    )
  }
})

test_that("the status follows the BTS indicators", {
  expect_equal(clean$status == "cancelled", raw$Cancelled == 1)
  expect_equal(clean$status == "diverted", raw$Diverted == 1)
  expect_error(flight_status(TRUE, TRUE), "both cancelled and diverted")
  expect_error(flight_status(NA, FALSE), "without a cancelled or diverted")
})

test_that("values that do not fit the final type are an error", {
  expect_error(convert_type(c(1, 1.5), "integer", "X"), "Column X has values")
  expect_error(convert_type(c(0, 2), "logical", "X"), "Column X has values")
  expect_equal(convert_type(c(0, 1, NA), "logical", "X"), c(FALSE, TRUE, NA))
})

test_that("an ordinary flight has the right UTC times", {
  # JFK-LAX, in January: UTC-5 and UTC-8.
  x <- flight("2025-01-01", "AA", 1, "JFK")
  expect_equal(format(x$sched_dep_utc, "%H%M", tz = "America/New_York"), x$sched_dep_time)
  expect_equal(format(x$sched_arr_utc, "%H%M", tz = "America/Los_Angeles"), x$sched_arr_time)
  expect_equal(as.numeric(x$arr_utc - x$dep_utc, units = "mins"), x$actual_elapsed_time)
  expect_false(x$flag_schedule || x$flag_clock || x$flag_dst)
})

test_that("rule 1: a day too much in the delay of a departure at 2400 is removed", {
  x <- flight("2025-07-24", "OO", 6512, "DSM")
  expect_true(x$flag_day_shift)
  expect_equal(x$dep_delay, 1452L)
  expect_equal(x$sched_dep_utc, utc("2025-07-25 05:00"))
  expect_equal(x$dep_utc, utc("2025-07-25 05:12"))
  expect_equal(sum(clean$flag_day_shift), 1)
})

test_that("rule 2: landings elsewhere that are not diversions are flagged", {
  expect_true(flight("2025-01-29", "AA", 2897, "MIA")$flag_air_return)
  expect_true(flight("2025-09-06", "YX", 5859, "JFK")$flag_air_return)
  expect_false(any(clean$flag_air_return[clean$status == "diverted"]))
  # A diversion airport without a landing time: the flight did not land there.
  x <- flight("2024-07-10", "F9", 1665, "BWI")
  expect_equal(x$div1_airport, "BWI")
  expect_false(x$flag_air_return)
  expect_false(flight("2024-07-15", "F9", 3470, "IAH")$flag_air_return)
})

test_that("rule 3: delays without a cause are flagged", {
  x <- flight("2025-09-08", "WN", 1671, "FLL")
  expect_true(x$flag_no_cause)
  expect_equal(x$carrier_delay, 0L)
  expect_false(flight("2025-01-01", "AA", 1, "JFK")$flag_no_cause)
  # The causes can also be missing. They are not replaced with 0.
  x <- flight("2024-07-10", "F9", 1665, "BWI")
  expect_true(x$flag_no_cause)
  expect_true(is.na(x$carrier_delay))
  expect_true(flight("2024-07-15", "F9", 3470, "IAH")$flag_no_cause)
  expect_false(any(clean$flag_no_cause[!clean$arr_del15 %in% TRUE]))
})

test_that("rule 4: inconsistent schedules are flagged", {
  expect_true(flight("2025-01-15", "YX", 5660, "IND")$flag_schedule)
  expect_true(flight("2025-11-19", "OO", 3574, "DTW")$flag_schedule)
  x <- flight("2025-06-27", "HA", 89, "BOS")
  expect_true(x$flag_schedule)
  expect_true(is.na(x$sched_arr_utc))
})

test_that("rule 5: a repeated hour takes the instant that agrees with the arrival", {
  x <- flight("2025-11-02", "NK", 1150, "LAS")
  expect_true(x$flag_dst)
  expect_false(x$flag_schedule)
  expect_true(flight("2025-11-02", "DL", 2408, "FAI")$flag_dst)
})

test_that("rule 6: clock times that disagree with the delay are flagged", {
  expect_true(flight("2025-11-01", "F9", 1810, "MIA")$flag_clock)
})

test_that("rule 7: a negative elapsed time gives no arrival time", {
  x <- flight("2025-01-11", "AS", 755, "KOA")
  expect_true(x$flag_clock)
  expect_true(is.na(x$arr_utc))
  expect_equal(x$div_actual_elapsed_time, -175L)
})

test_that("rule 8: impossible speeds are flagged", {
  expect_true(flight("2025-11-10", "NK", 2447, "FLL")$flag_speed)
})

test_that("an airport without a time zone is an error", {
  expect_error(
    clean_month(raw, schema, airports[airports$latest_code != "JFK", ]),
    "Airports without a time zone: JFK"
  )
})
