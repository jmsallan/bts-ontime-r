# These tests read real rows of the 2025 files (see fixtures/README.md).
source(testthat::test_path("..", "..", "R", "download.R"), local = TRUE)
source(testthat::test_path("..", "..", "R", "read.R"), local = TRUE)

schema_path <- testthat::test_path("..", "..", "metadata", "schema.csv")
sample_path <- testthat::test_path("fixtures", "on_time_2025_sample.csv")
schema <- read_schema(schema_path)
sample_lines <- readLines(sample_path)

read_lines_as_csv <- function(lines) {
  path <- tempfile(fileext = ".csv")
  writeLines(lines, path)
  read_raw_csv(function() file(path, open = "rb"), schema)
}

test_that("all rows and named columns are read, without the unnamed one", {
  flights <- read_lines_as_csv(sample_lines)
  expect_equal(nrow(flights), length(sample_lines) - 1)
  expect_named(flights, schema$raw_name)
})

test_that("types are those of the schema", {
  flights <- read_lines_as_csv(sample_lines)
  expected <- c(
    character = "character", date = "Date", integer = "numeric", logical = "numeric"
  )
  actual <- vapply(flights, \(x) class(x)[1], character(1))
  expect_equal(unname(actual), unname(expected[schema$type]))
})

test_that("clock fields keep leading zeros and 2400", {
  flights <- read_lines_as_csv(sample_lines)
  expect_match(flights$CRSDepTime, "^[0-9]{4}$")
  expect_true(any(startsWith(flights$CRSDepTime, "0")))
  expect_true("2400" %in% flights$CRSDepTime)
})

test_that("empty fields are NA and zeros are kept", {
  flights <- read_lines_as_csv(sample_lines)
  cancelled <- flights$Cancelled == 1
  expect_true(all(is.na(flights$ArrDelay[cancelled])))
  expect_true(all(is.na(flights$CarrierDelay[cancelled])))
  no_cause <- flights$Reporting_Airline == "WN" & flights$FlightDate == as.Date("2025-09-08")
  expect_equal(flights$CarrierDelay[no_cause], 0)
})

test_that("an unknown or a missing column is an error", {
  renamed <- sample_lines
  renamed[1] <- sub("TaxiOut", "TaxiOutTime", renamed[1], fixed = TRUE)
  expect_error(read_lines_as_csv(renamed), "unknown: TaxiOutTime; missing: TaxiOut")
})

test_that("a repeated column is an error", {
  repeated <- sample_lines
  repeated[1] <- sub("TaxiIn", "TaxiOut", repeated[1], fixed = TRUE)
  expect_error(read_lines_as_csv(repeated), "repeated: TaxiOut")
})

test_that("a value that does not fit its type is an error", {
  damaged <- sample_lines
  damaged[2] <- sub("2025-01-01", "not a date", damaged[2], fixed = TRUE)
  expect_error(read_lines_as_csv(damaged), "1 values could not be read.*data row 1, column 6")
})

test_that("an incomplete line is an error", {
  damaged <- sample_lines
  damaged[3] <- substr(damaged[3], 1, 100)
  expect_error(read_lines_as_csv(damaged), "could not be read.*data row 2")
})

test_that("a line with too many fields is an error", {
  damaged <- sample_lines
  damaged[3] <- paste0(damaged[3], "1,2,")
  expect_error(read_lines_as_csv(damaged), "could not be read")
})

test_that("a month is read from its ZIP and its rows are counted", {
  skip_if(Sys.which("zip") == "", "zip command not available")
  dir <- tempfile("project")
  dir.create(dir)
  csv_path <- file.path(dir, "sample_2025_1.csv")
  file.copy(sample_path, csv_path)
  utils::zip(
    file.path(dir, "data_2025_1.zip"), csv_path,
    flags = "-jq", zip = Sys.which("zip")
  )
  cfg <- list(
    source = list(url_template = "https://example.org/data_{year}_{month}.zip"),
    paths = list(
      raw = dir, manifest = file.path(dir, "manifest.csv"), schema = schema_path
    )
  )
  entry <- data.frame(
    year = 2025L, month = 1L, url = "", downloaded_at = "", bytes = 0, sha256 = "",
    csv_name = "sample_2025_1.csv", csv_sha256 = "", n_rows = length(sample_lines) - 1L
  )
  update_manifest(entry, cfg$paths$manifest)
  expect_equal(nrow(read_month(2025, 1, cfg)), entry$n_rows)
  expect_error(read_month(2025, 2, cfg), "2025-02 is not in the manifest")

  entry$n_rows <- entry$n_rows + 1L
  update_manifest(entry, cfg$paths$manifest)
  expect_error(read_month(2025, 1, cfg), "but the manifest records")
})
