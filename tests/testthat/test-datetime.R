# Conversion of clock times to UTC.
source(testthat::test_path("..", "..", "R", "datetime.R"), local = TRUE)

to_seconds <- function(x) as.numeric(as.POSIXct(x, tz = "UTC"))

test_that("clock times become minutes, and 2400 is the end of the day", {
  expect_equal(parse_hhmm(c("0000", "0005", "1230", "2400", NA)), c(0, 5, 750, 1440, NA))
  expect_error(parse_hhmm("2460"), "Invalid clock times: 2460")
  expect_error(parse_hhmm("905"), "Invalid clock times: 905")
})

test_that("daylight saving time is applied only where it is used", {
  utc <- local_to_utc(
    as.Date(c("2025-01-15", "2025-07-15", "2025-07-15")), 720,
    c("America/New_York", "America/New_York", "America/Phoenix")
  )
  expect_equal(
    utc$first,
    to_seconds(c("2025-01-15 17:00", "2025-07-15 16:00", "2025-07-15 19:00"))
  )
  expect_equal(utc$kind, rep("normal", 3))
})

test_that("a repeated local time has two instants", {
  utc <- local_to_utc(as.Date("2025-11-02"), 90, "America/New_York")
  expect_equal(utc$kind, "ambiguous")
  expect_equal(utc$first, to_seconds("2025-11-02 05:30"))
  expect_equal(utc$second, to_seconds("2025-11-02 06:30"))
})

test_that("a skipped local time is reported and read with the previous offset", {
  utc <- local_to_utc(as.Date("2025-03-09"), 150, "America/New_York")
  expect_equal(utc$kind, "nonexistent")
  expect_equal(utc$first, to_seconds("2025-03-09 07:30"))
})

test_that("times around a change of clocks are right", {
  utc <- local_to_utc(
    as.Date(c("2025-03-09", "2025-03-09", "2025-11-02", "2025-11-02")),
    c(119, 180, 59, 120), "America/New_York" |> rep(4)
  )
  expect_equal(utc$kind, rep("normal", 4))
  expect_equal(utc$first, to_seconds(c(
    "2025-03-09 06:59", "2025-03-09 07:00", "2025-11-02 04:59", "2025-11-02 07:00"
  )))
})

test_that("the instant is compared with the reported clock time", {
  utc <- to_seconds("2025-01-15 05:00")
  expect_true(matches_clock(utc, "America/New_York", "2400"))
  expect_false(matches_clock(utc, "America/Chicago", "2400"))
  expect_true(is.na(matches_clock(NA_real_, "America/Chicago", "2400")))
})
