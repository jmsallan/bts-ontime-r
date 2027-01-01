# These tests use real rows of the source files (see fixtures/README.md) and no
# network.
source(testthat::test_path("..", "..", "R", "download.R"), local = TRUE)
source(testthat::test_path("..", "..", "R", "reference.R"), local = TRUE)

read_fixture <- function(name) {
  utils::read.csv(
    testthat::test_path("fixtures", name),
    colClasses = "character", na.strings = ""
  )
}
master <- read_fixture("master_coordinate_sample.csv")
airportsdata <- read_fixture("airportsdata_sample.csv")
decode <- read_fixture("carrier_decode_sample.csv")
ids <- c(14107, 14027, 12173, 11298) # PHX, PBI (now DJT), HNL, DFW

test_that("each airport has one row, its latest code and its time zone", {
  airports <- build_airports(ids, master, airportsdata)
  expect_equal(airports$airport_id, sort(ids))
  expect_equal(airports$latest_code, c("DFW", "HNL", "DJT", "PHX"))
  expect_equal(
    airports$time_zone,
    c("America/Chicago", "Pacific/Honolulu", "America/New_York", "America/Phoenix")
  )
})

test_that("state FIPS codes keep the leading zero", {
  airports <- build_airports(ids, master, airportsdata)
  expect_equal(airports$state_fips[airports$latest_code == "PHX"], "04")
})

test_that("an airport missing from a source is an error", {
  expect_error(build_airports(c(ids, 1), master, airportsdata), "not in the BTS table: 1")
  expect_error(
    build_airports(ids, master, airportsdata[airportsdata$iata != "PHX", ]),
    "without a time zone: PHX"
  )
})

test_that("a different airport with the same code is an error", {
  moved <- airportsdata
  moved$lat[moved$iata == "PHX"] <- "40"
  expect_error(build_airports(ids, master, moved), "placed elsewhere.*PHX")
})

test_that("a time zone that disagrees with BTS, or is unknown, is an error", {
  wrong <- airportsdata
  wrong$tz[wrong$iata == "PHX"] <- "America/Chicago"
  expect_error(build_airports(ids, master, wrong), "UTC offset differs.*PHX")
  wrong$tz[wrong$iata == "PHX"] <- "America/Nowhere"
  expect_error(build_airports(ids, master, wrong), "unknown time zone: PHX")
})

test_that("each carrier has one row, also if it no longer reports", {
  used <- data.frame(carrier = c("WN", "HA", "WN"), carrier_dot_id = c(19393, 19690, 19393))
  carriers <- build_carriers(used, decode)
  expect_equal(carriers$carrier, c("HA", "WN"))
  expect_equal(carriers$name, c("Hawaiian Airlines Inc.", "Southwest Airlines Co."))
  used$carrier_dot_id[1] <- 1
  expect_error(build_carriers(used, decode), "not in the BTS table: WN 1")
})

test_that("a source file altered on disk is not accepted", {
  dir <- tempfile("project")
  dir.create(file.path(dir, "reference"), recursive = TRUE)
  cfg <- list(
    reference = list(
      bts_table_url = "https://example.org/{table}", cancellation_url = "https://example.org/c",
      airportsdata_url = "https://example.org/{version}", airportsdata_version = "v1"
    ),
    paths = list(raw = dir, reference_manifest = file.path(dir, "manifest.csv"))
  )
  writeLines("altered", file.path(dir, "reference", "bts_master_coordinate.csv"))
  expect_error(get_sources(cfg), "does not match the manifest")
})
