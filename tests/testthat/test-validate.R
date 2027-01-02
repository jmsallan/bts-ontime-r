# Validation and storage, tested on real rows (see fixtures/README.md).
for (file in c("read.R", "datetime.R", "clean.R", "validate.R", "store.R")) {
  source(testthat::test_path("..", "..", "R", file), local = TRUE)
}
root <- testthat::test_path("..", "..")
schema <- read_schema(file.path(root, "metadata", "schema.csv"))
expected <- expected_columns(
  schema, utils::read.csv(file.path(root, "metadata", "derived_columns.csv"))
)
raw <- read_raw_csv(
  function() file(testthat::test_path("fixtures", "on_time_2025_sample.csv"), open = "rb"),
  schema
)
raw <- raw[raw$Month == 1, ]
clean <- clean_month(
  raw, schema, utils::read.csv(file.path(root, "data", "reference", "airports.csv"))
)

# Names of the checks that fail. The sample does not have every day of the
# month, so that check always fails and is left out here.
failed <- function(flights, n_rows = nrow(clean), month = 1, raw = NULL) {
  results <- validate_month(flights, 2025, month, n_rows, expected, raw)
  setdiff(results$check[!results$passed], "every day of the month is present")
}

test_that("real flights pass the checks", {
  expect_equal(failed(clean, raw = raw), character())
})

test_that("missing days are counted", {
  results <- validate_month(clean, 2025, 1, nrow(clean), expected)
  days <- results$failures[results$check == "every day of the month is present"]
  expect_equal(days, 31 - length(unique(clean$flight_date)))
})

test_that("a lost row and a repeated flight are detected", {
  expect_equal(failed(clean[-1, ]), "rows are those of the raw file")
  expect_equal(
    failed(rbind(clean, clean[1, ]), n_rows = nrow(clean) + 1),
    "the key of each flight is unique"
  )
})

test_that("a missing, unknown or badly typed column is detected", {
  problem <- "columns and types are the documented ones"
  expect_equal(failed(clean[names(clean) != "taxi_in"]), problem)
  expect_equal(failed(cbind(clean, extra = 1)), problem)
  expect_equal(failed(transform(clean, taxi_in = as.numeric(taxi_in))), problem)
})

test_that("flights of another month are detected", {
  expect_equal(failed(clean, month = 2), "dates are in the month of the file")
})

test_that("inconsistent values are detected", {
  change <- function(column, rows, value) {
    clean[[column]][rows] <- value
    clean
  }
  on_time <- which(clean$arr_del15 %in% FALSE)[1]
  late <- which(clean$arr_del15 %in% TRUE & !clean$flag_no_cause)[1]
  expect_equal(
    failed(change("cancellation_code", on_time, "A")),
    "only cancelled flights have a cancellation code"
  )
  expect_equal(
    failed(change("carrier_delay", on_time, 0L)),
    "causes are given only for flights 15 minutes late or more"
  )
  expect_equal(
    failed(change("carrier_delay", late, 9999L)),
    "causes add up to the arrival delay, unless flagged"
  )
  missing <- "flights 15 minutes late or more have the five causes, unless flagged"
  expect_equal(failed(change("carrier_delay", late, NA)), missing)
  without_causes <- clean
  without_causes[late, grep("^(carrier|weather|nas|security|late_aircraft)_delay$", names(clean))] <- NA
  expect_equal(failed(without_causes), missing)
  without_causes$flag_no_cause[late] <- TRUE
  expect_equal(failed(without_causes), character())
  expect_equal(
    failed(change("dep_del15", on_time, NA)), "delay indicators agree with the delays"
  )
  expect_equal(failed(change("flag_speed", 1, NA)), "flags are never missing")
  expect_true("status is a known value" %in% failed(change("status", 1, "late")))
  other <- raw
  other$Diverted[on_time] <- 1
  expect_equal(failed(clean, raw = other), "status agrees with the BTS indicators")
})

test_that("an airport with a wrong time zone is detected", {
  flights <- data.frame(
    origin_airport_id = rep(c(1, 2), each = 30), dest_airport_id = 3,
    flag_schedule = rep(c(TRUE, FALSE), c(2, 58))
  )
  expect_length(suspicious_airports(flights), 0)
  flights$flag_schedule[1:30] <- TRUE
  expect_true("1" %in% suspicious_airports(flights))
  expect_false("2" %in% suspicious_airports(flights))
})

test_that("a failed check stops the process", {
  expect_error(
    stop_if_failed(check_result(c(a = 0, b = 3)), "2025-01"),
    "2025-01 does not pass the validation: b \\(3 failures\\)"
  )
})

test_that("results of a month replace the earlier ones", {
  path <- tempfile(fileext = ".csv")
  save_results(check_result(c(a = 1)), 2025, 2, path)
  save_results(check_result(c(a = 0)), 2025, 1, path)
  save_results(check_result(c(a = 0)), 2025, 2, path)
  saved <- utils::read.csv(path)
  expect_equal(saved$month, 1:2)
  expect_true(all(saved$passed))
})

test_that("a month is the same after writing and reading it", {
  dir <- tempfile("flights")
  write_month(clean, dir, 2025, 1)
  stored <- read_clean_month(dir, 2025, 1)
  expect_equal(stored[names(clean)], clean, ignore_attr = TRUE)
  expect_equal(attr(stored$dep_utc, "tzone"), "UTC")
  expect_equal(list.files(dir, recursive = TRUE, all.files = TRUE), "year=2025/month=1/part-0.parquet")
  expect_setequal(names(arrow::open_dataset(dir)), names(clean))
})

test_that("periods come from the configuration or the command line", {
  cfg <- list(years = 2024:2025, months = 1:12)
  expect_equal(nrow(chosen_periods(character(), cfg)), 24)
  expect_equal(nrow(chosen_periods(c("--year=2025", "--month=3"), cfg)), 1)
  expect_error(chosen_periods("--month=13", cfg), "Unknown option")
})
