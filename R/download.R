# Download the monthly BTS on-time performance files.
# Functions only: sourcing this file has no side effects.

#' Build the URL of one monthly file
#'
#' @param template URL with `{year}` and `{month}` placeholders.
#' @param year,month Integers. The month has no leading zero.
build_url <- function(template, year, month) {
  url <- gsub("{year}", year, template, fixed = TRUE)
  gsub("{month}", month, url, fixed = TRUE)
}

#' Read the download manifest
#'
#' @param path Path to the manifest CSV.
#' @return A data frame with one row per month; empty if there is no manifest.
read_manifest <- function(path) {
  if (!file.exists(path)) {
    return(data.frame(
      year = integer(), month = integer(), url = character(),
      downloaded_at = character(), bytes = numeric(), sha256 = character(),
      csv_name = character(), csv_sha256 = character(), n_rows = integer()
    ))
  }
  utils::read.csv(
    path,
    colClasses = c(
      year = "integer", month = "integer", url = "character",
      downloaded_at = "character", bytes = "numeric", sha256 = "character",
      csv_name = "character", csv_sha256 = "character", n_rows = "integer"
    )
  )
}

#' Add or replace the manifest row of one month, and save the manifest
#'
#' @param entry One-row data frame with the manifest columns.
#' @param path Path to the manifest CSV.
update_manifest <- function(entry, path) {
  manifest <- read_manifest(path)
  same_month <- manifest$year == entry$year & manifest$month == entry$month
  manifest <- rbind(manifest[!same_month, ], entry)
  manifest <- manifest[order(manifest$year, manifest$month), ]
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  utils::write.csv(manifest, path, row.names = FALSE)
}

#' SHA-256 of a file, as a hexadecimal string
#'
#' @param path Path to a file.
file_sha256 <- function(path) {
  paste0(openssl::sha256(file(path)))
}

#' Check a downloaded ZIP and describe its contents
#'
#' Fails if the file is not a readable ZIP (for example, an HTML error page)
#' or does not hold exactly one CSV for the expected month. The whole CSV is
#' read, and its size and CRC-32 checksum compared with those declared in the
#' ZIP, so an incomplete or damaged file is also detected.
#'
#' @param path Path to the ZIP file.
#' @param year,month Expected period.
#' @return A list with `csv_name`, `csv_sha256` and `n_rows` (without header).
inspect_zip <- function(path, year, month) {
  signature <- readBin(path, "raw", n = 4)
  if (!identical(signature, as.raw(c(0x50, 0x4b, 0x03, 0x04)))) {
    stop("The server did not return a ZIP file.", call. = FALSE)
  }

  gz_path <- tempfile(fileext = ".gz")
  on.exit(unlink(gz_path))

  # A damaged file produces warnings rather than errors in base R.
  withCallingHandlers(
    {
      listing <- utils::unzip(path, list = TRUE)
      contents <- listing$Name
      csv_name <- grep(
        sprintf("_%d_%d\\.csv$", year, month), contents,
        value = TRUE, ignore.case = TRUE
      )
      if (length(csv_name) != 1) {
        stop(
          "Expected one CSV for ", year, "-", month, " in the ZIP. Found: ",
          paste(contents, collapse = ", "),
          call. = FALSE
        )
      }
      # R does not check the checksum of the files inside a ZIP, but it does
      # with gzip files. It can also stop early without any warning.
      zip_to_gzip(path, csv_name, gz_path)
      size <- measure_csv(gz_path)
      if (size$bytes != listing$Length[contents == csv_name]) {
        stop("Damaged ZIP file: the CSV is incomplete.", call. = FALSE)
      }
      list(
        csv_name = csv_name,
        csv_sha256 = paste0(openssl::sha256(gzfile(gz_path))),
        n_rows = size$lines - 1L
      )
    },
    warning = function(w) {
      stop("Damaged ZIP file: ", conditionMessage(w), call. = FALSE)
    }
  )
}

#' Copy a file inside a ZIP to a gzip file, without decompressing it
#'
#' Both formats hold the same compressed data, followed in gzip by the CRC-32
#' checksum and the size. They are taken from the directory of the ZIP, so that
#' reading the gzip file checks the data against them.
#'
#' @param zip_path Path to the ZIP file.
#' @param name Name of the file inside it.
#' @param gz_path Path of the gzip file to write.
zip_to_gzip <- function(zip_path, name, gz_path) {
  bytes <- readBin(zip_path, "raw", n = file.size(zip_path))
  take <- function(start, n) {
    if (start < 0 || start + n > length(bytes)) {
      stop("Damaged ZIP file: its directory is not valid.", call. = FALSE)
    }
    bytes[start + seq_len(n)]
  }
  # Unsigned little-endian number of n bytes that starts after `start` bytes.
  number <- function(start, n) sum(as.numeric(take(start, n)) * 256^(seq_len(n) - 1))
  has_signature <- function(start, last) {
    identical(take(start, 4), as.raw(c(0x50, 0x4b, last)))
  }

  # The end record is in the last 22 bytes, or before if there is a comment.
  end <- length(bytes) - 22
  first <- max(0, end - 65535)
  while (end >= first && !has_signature(end, c(0x05, 0x06))) end <- end - 1
  if (end < first) stop("Damaged ZIP file: it has no directory.", call. = FALSE)

  entry <- number(end + 16, 4)
  repeat {
    if (!has_signature(entry, c(0x01, 0x02))) {
      stop("Damaged ZIP file: ", name, " is not in its directory.", call. = FALSE)
    }
    name_length <- number(entry + 28, 2)
    if (identical(take(entry + 46, name_length), charToRaw(name))) break
    entry <- entry + 46 + name_length + number(entry + 30, 2) + number(entry + 32, 2)
  }
  method <- number(entry + 10, 2)
  checksum_and_size <- c(take(entry + 16, 4), take(entry + 24, 4))
  header <- number(entry + 42, 4)
  data <- take(
    header + 30 + number(header + 26, 2) + number(header + 28, 2), number(entry + 20, 4)
  )

  con <- file(gz_path, open = "wb")
  on.exit(close(con))
  writeBin(as.raw(c(0x1f, 0x8b, 0x08, 0, 0, 0, 0, 0, 0, 0xff)), con)
  if (method == 8) {
    writeBin(data, con)
  } else if (method == 0) {
    # Data stored without compression, in blocks of up to 65535 bytes.
    for (start in seq(0, max(length(data) - 1, 0), by = 65535)) {
      n <- min(65535, length(data) - start)
      size <- as.raw(c(n %% 256, n %/% 256))
      writeBin(c(as.raw(start + n == length(data)), size, !size), con)
      writeBin(data[start + seq_len(n)], con)
    }
  } else {
    stop("The ZIP file uses an unknown compression method.", call. = FALSE)
  }
  writeBin(checksum_and_size, con)
}

#' Count the lines and bytes of a compressed CSV without loading it into memory
#'
#' @param gz_path Path to the gzip file.
#' @return A list with `lines` and `bytes`.
measure_csv <- function(gz_path) {
  con <- gzfile(gz_path, open = "rb")
  on.exit(close(con))
  n <- 0L
  bytes <- 0
  last_byte <- as.raw(0x0a)
  repeat {
    chunk <- readBin(con, "raw", n = 8 * 1024^2)
    if (length(chunk) == 0) break
    bytes <- bytes + length(chunk)
    n <- n + sum(chunk == as.raw(0x0a))
    last_byte <- chunk[length(chunk)]
  }
  # Count a final line that does not end in a newline.
  if (last_byte != as.raw(0x0a)) n <- n + 1L
  list(lines = n, bytes = bytes)
}

#' Download a URL to a file, retrying temporary failures
#'
#' TLS certificates are always verified.
#'
#' @param url URL to download.
#' @param dest Destination path.
#' @param timeout_seconds Time limit of each attempt.
#' @param max_tries Maximum number of attempts.
fetch_file <- function(url, dest, timeout_seconds, max_tries) {
  httr2::request(url) |>
    httr2::req_user_agent("bts-ontime-r (academic research)") |>
    httr2::req_timeout(timeout_seconds) |>
    httr2::req_retry(
      max_tries = max_tries,
      retry_on_failure = TRUE,
      is_transient = \(resp) {
        httr2::resp_status(resp) %in% c(429, 500, 502, 503, 504)
      }
    ) |>
    httr2::req_perform(path = dest)
  invisible(dest)
}

#' Download one month, unless a verified copy is already on disk
#'
#' - ZIP on disk and in the manifest: its checksum is verified, then skipped.
#' - ZIP on disk but not in the manifest: it is checked and registered.
#' - Otherwise, or with `force = TRUE`: it is downloaded and checked.
#'
#' If the CSV differs from the one recorded in the manifest, BTS has revised
#' the month: a warning is raised, and any previous ZIP is kept in
#' `superseded/` inside the raw data folder.
#'
#' @param year,month Period to download.
#' @param config Project configuration (see `config.yml`).
#' @param force Download again even if there is a copy on disk?
#' @return One of "downloaded", "skipped", "registered" or "revised".
download_month <- function(year, month, config, force = FALSE) {
  year <- as.integer(year)
  month <- as.integer(month)
  url <- build_url(config$source$url_template, year, month)
  raw_dir <- config$paths$raw
  manifest_path <- config$paths$manifest
  zip_path <- file.path(raw_dir, basename(url))
  dir.create(raw_dir, recursive = TRUE, showWarnings = FALSE)

  manifest <- read_manifest(manifest_path)
  known <- manifest[manifest$year == year & manifest$month == month, ]
  on_disk <- file.exists(zip_path)

  if (on_disk && !force) {
    if (nrow(known) == 0) {
      info <- inspect_zip(zip_path, year, month)
      register_zip(zip_path, year, month, url, info, manifest_path)
      return("registered")
    }
    if (file_sha256(zip_path) != known$sha256) {
      stop(
        "The file on disk does not match the manifest: ", zip_path,
        ". Use --force to download it again.",
        call. = FALSE
      )
    }
    return("skipped")
  }

  # Work on a temporary name, so that zip_path is always a verified file.
  part_path <- paste0(zip_path, ".part")
  on.exit(unlink(part_path), add = TRUE)
  fetch_file(
    url, part_path,
    timeout_seconds = config$download$timeout_seconds,
    max_tries = config$download$max_tries
  )
  info <- inspect_zip(part_path, year, month)

  revised <- nrow(known) == 1 && info$csv_sha256 != known$csv_sha256
  if (revised) {
    warning(
      sprintf(
        "BTS data for %d-%02d differ from the manifest (%d rows before, %d now).",
        year, month, known$n_rows, info$n_rows
      ),
      call. = FALSE
    )
    if (on_disk) archive_zip(zip_path)
  }

  if (!file.rename(part_path, zip_path)) {
    stop("Could not save ", zip_path, call. = FALSE)
  }
  register_zip(zip_path, year, month, url, info, manifest_path)
  if (revised) "revised" else "downloaded"
}

#' Record a verified ZIP in the manifest
#'
#' `downloaded_at` is the modification time of the file, in UTC.
#'
#' @param zip_path Path to the ZIP file.
#' @param year,month,url Period and origin of the file.
#' @param info Result of `inspect_zip()`.
#' @param manifest_path Path to the manifest CSV.
register_zip <- function(zip_path, year, month, url, info, manifest_path) {
  entry <- data.frame(
    year = year,
    month = month,
    url = url,
    downloaded_at = format(
      file.mtime(zip_path), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"
    ),
    bytes = file.size(zip_path),
    sha256 = file_sha256(zip_path),
    csv_name = info$csv_name,
    csv_sha256 = info$csv_sha256,
    n_rows = info$n_rows
  )
  update_manifest(entry, manifest_path)
}

#' Move a ZIP replaced by a BTS revision to `superseded/`
#'
#' @param zip_path Path to the ZIP file.
archive_zip <- function(zip_path) {
  dir <- file.path(dirname(zip_path), "superseded")
  dir.create(dir, showWarnings = FALSE)
  tag <- substr(file_sha256(zip_path), 1, 8)
  new_name <- sub("\\.zip$", paste0("_", tag, ".zip"), basename(zip_path))
  if (!file.rename(zip_path, file.path(dir, new_name))) {
    stop("Could not archive ", zip_path, call. = FALSE)
  }
}
