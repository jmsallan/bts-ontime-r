# These tests use small placeholder files, not BTS data, and no network.
source(testthat::test_path("..", "..", "R", "download.R"), local = TRUE)

make_zip <- function(path, lines, csv_name = "On_Time_2025_1.csv", flags = "-jq") {
  testthat::skip_if(Sys.which("zip") == "", "zip command not available")
  dir <- tempfile("zip")
  dir.create(dir)
  csv_path <- file.path(dir, csv_name)
  con <- file(csv_path, open = "wb") # the same line ends on every system
  writeLines(lines, con)
  close(con)
  utils::zip(path, csv_path, flags = flags, zip = Sys.which("zip"))
  path
}

# Project in a temporary folder whose "server" returns the file in `served`.
make_project <- function() {
  dir <- tempfile("project")
  dir.create(dir)
  list(
    source = list(url_template = "https://example.org/data_{year}_{month}.zip"),
    download = list(timeout_seconds = 10, max_tries = 1),
    paths = list(
      raw = file.path(dir, "raw"),
      manifest = file.path(dir, "metadata", "manifest.csv")
    )
  )
}

serve <- function(path) {
  fetch_file <<- function(url, dest, ...) file.copy(path, dest, overwrite = TRUE)
}

test_that("build_url fills in the year and the month without leading zero", {
  expect_equal(build_url("x_{year}_{month}.zip", 2025, 1), "x_2025_1.zip")
})

test_that("a month is downloaded, registered and then skipped", {
  cfg <- make_project()
  serve(make_zip(tempfile(fileext = ".zip"), c("a,b", "1,2", "3,4")))

  expect_equal(download_month(2025, 1, cfg), "downloaded")
  expect_true(file.exists(file.path(cfg$paths$raw, "data_2025_1.zip")))
  expect_equal(read_manifest(cfg$paths$manifest)$n_rows, 2)
  expect_equal(download_month(2025, 1, cfg), "skipped")
})

test_that("an HTML page is rejected and leaves no files behind", {
  cfg <- make_project()
  html <- tempfile()
  writeLines("<html>Service unavailable</html>", html)
  serve(html)

  expect_error(download_month(2025, 1, cfg), "did not return a ZIP")
  expect_length(list.files(cfg$paths$raw), 0)
})

test_that("a ZIP for another month is rejected", {
  path <- make_zip(tempfile(fileext = ".zip"), "a", "On_Time_2025_11.csv")
  expect_error(inspect_zip(path, 2025L, 1L), "Expected one CSV")
})

test_that("a truncated ZIP is rejected", {
  path <- make_zip(tempfile(fileext = ".zip"), as.character(sqrt(1:5000)))
  bytes <- readBin(path, "raw", n = file.size(path))
  writeBin(bytes[seq_len(length(bytes) %/% 2)], path)
  expect_error(inspect_zip(path, 2025L, 1L))
})

test_that("a ZIP damaged in the middle is rejected", {
  path <- make_zip(tempfile(fileext = ".zip"), as.character(sqrt(1:50000)))
  bytes <- readBin(path, "raw", n = file.size(path))
  middle <- length(bytes) %/% 2
  bytes[middle:(middle + 50)] <- as.raw(0)
  writeBin(bytes, path)
  expect_error(inspect_zip(path, 2025L, 1L), "Damaged ZIP")
})

test_that("damaged data of the right size are rejected", {
  # Without compression, changing a byte of the data does not change their size.
  lines <- as.character(1:20000)
  path <- make_zip(tempfile(fileext = ".zip"), lines, flags = "-jq0")
  expect_equal(inspect_zip(path, 2025L, 1L)$n_rows, length(lines) - 1L)
  bytes <- readBin(path, "raw", n = file.size(path))
  middle <- length(bytes) %/% 2
  bytes[middle] <- xor(bytes[middle], as.raw(1))
  writeBin(bytes, path)
  csv_name <- utils::unzip(path, list = TRUE)$Name
  expect_length(readLines(unz_con <- unz(path, csv_name)), length(lines)) # R reads it
  close(unz_con)
  expect_error(inspect_zip(path, 2025L, 1L), "Damaged ZIP")
})

test_that("the checksum is that of the CSV, compressed or not", {
  lines <- as.character(1:20000)
  expected <- paste0(openssl::sha256(charToRaw(paste0(lines, "\n", collapse = ""))))
  for (flags in c("-jq", "-jq0")) {
    path <- make_zip(tempfile(fileext = ".zip"), lines, flags = flags)
    expect_equal(inspect_zip(path, 2025L, 1L)$csv_sha256, expected)
  }
})

test_that("a revision by BTS is reported and the old file is kept", {
  cfg <- make_project()
  serve(make_zip(tempfile(fileext = ".zip"), c("a", "1")))
  download_month(2025, 1, cfg)
  serve(make_zip(tempfile(fileext = ".zip"), c("a", "1", "2")))

  expect_warning(
    status <- download_month(2025, 1, cfg, force = TRUE), "1 rows before, 2 now"
  )
  expect_equal(status, "revised")
  expect_length(list.files(file.path(cfg$paths$raw, "superseded")), 1)
  expect_equal(read_manifest(cfg$paths$manifest)$n_rows, 2)
})

test_that("a file altered on disk is not accepted", {
  cfg <- make_project()
  serve(make_zip(tempfile(fileext = ".zip"), c("a", "1")))
  download_month(2025, 1, cfg)
  make_zip(tempfile(fileext = ".zip"), c("a", "changed")) |>
    file.copy(file.path(cfg$paths$raw, "data_2025_1.zip"), overwrite = TRUE)

  expect_error(download_month(2025, 1, cfg), "does not match the manifest")
})

test_that("a file placed by hand is checked and registered", {
  cfg <- make_project()
  dir.create(cfg$paths$raw)
  make_zip(file.path(cfg$paths$raw, "data_2025_1.zip"), c("a", "1"))

  expect_equal(download_month(2025, 1, cfg), "registered")
})
