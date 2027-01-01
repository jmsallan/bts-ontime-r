# Build the reference tables: airports (with time zones), carriers and
# cancellation codes.
# Functions only: sourcing this file has no side effects.
# Uses fetch_file() and file_sha256() from R/download.R.

#' Value of an attribute of an HTML form field
#'
#' @param page HTML of the page, as one string.
#' @param id Identifier of a hidden field.
hidden_field <- function(page, id) {
  found <- regmatches(page, regexec(paste0('id="', id, '" value="([^"]*)"'), page))[[1]]
  if (length(found) != 2) {
    stop("The BTS download form has changed: ", id, " not found.", call. = FALSE)
  }
  found[2]
}

#' Download a BTS support table through its web form
#'
#' These tables have no direct URL. The form is the one on the page of the
#' table, and needs no registration.
#'
#' @param url Page of the table.
#' @param fields Names of the fields to request.
#' @param dest Path where the CSV is saved.
#' @param timeout_seconds Time limit of each request.
fetch_bts_table <- function(url, fields, dest, timeout_seconds) {
  cookies <- tempfile("cookies")
  zip_path <- tempfile(fileext = ".zip")
  dir <- tempfile("table")
  on.exit(unlink(c(cookies, zip_path, dir), recursive = TRUE))

  request <- httr2::request(url) |>
    httr2::req_user_agent("bts-ontime-r (academic research)") |>
    httr2::req_timeout(timeout_seconds) |>
    httr2::req_cookie_preserve(cookies)
  page <- request |>
    httr2::req_perform() |>
    httr2::resp_body_string()

  absent <- fields[!vapply(
    fields, \(x) grepl(paste0('<input id="', x, '"'), page, fixed = TRUE), logical(1)
  )]
  if (length(absent) > 0) {
    stop("BTS does not offer these fields: ", paste(absent, collapse = ", "), call. = FALSE)
  }
  state <- c("__VIEWSTATE", "__VIEWSTATEGENERATOR", "__EVENTVALIDATION")
  form <- c(
    stats::setNames(lapply(state, \(x) hidden_field(page, x)), state),
    list(cboGeography = "All", cboYear = "All", cboPeriod = "All", btnDownload = "Download"),
    stats::setNames(rep(list("on"), length(fields)), fields)
  )
  do.call(httr2::req_body_form, c(list(request), form)) |>
    httr2::req_perform(path = zip_path)

  signature <- readBin(zip_path, "raw", n = 4)
  if (!identical(signature, as.raw(c(0x50, 0x4b, 0x03, 0x04)))) {
    stop("BTS did not return a ZIP file for ", url, call. = FALSE)
  }
  csv_path <- utils::unzip(zip_path, exdir = dir)
  if (length(csv_path) != 1) stop("Expected one file in the ZIP of ", url, call. = FALSE)
  if (!file.copy(csv_path, dest, overwrite = TRUE)) stop("Could not save ", dest, call. = FALSE)
  invisible(dest)
}

#' Sources of the reference tables
#'
#' @param config Project configuration (see `config.yml`).
#' @return A named list. Each element has the `url`, the fields that must be in
#'   the file and, for the BTS tables with a web form, `form = TRUE`.
reference_sources <- function(config) {
  ref <- config$reference
  table_url <- function(table) gsub("{table}", table, ref$bts_table_url, fixed = TRUE)
  list(
    bts_master_coordinate = list(
      url = table_url("FLL"), form = TRUE,
      fields = c(
        "AIRPORT_SEQ_ID", "AIRPORT_ID", "AIRPORT", "DISPLAY_AIRPORT_NAME",
        "DISPLAY_AIRPORT_CITY_NAME_FULL", "AIRPORT_WAC", "AIRPORT_STATE_NAME",
        "AIRPORT_STATE_CODE", "AIRPORT_STATE_FIPS", "CITY_MARKET_ID", "LATITUDE",
        "LONGITUDE", "UTC_LOCAL_TIME_VARIATION", "AIRPORT_IS_LATEST"
      )
    ),
    bts_carrier_decode = list(
      url = table_url("GDH"), form = TRUE,
      fields = c("AIRLINE_ID", "UNIQUE_CARRIER", "UNIQUE_CARRIER_NAME")
    ),
    bts_cancellation = list(
      url = ref$cancellation_url, form = FALSE, fields = c("Code", "Description")
    ),
    airportsdata = list(
      url = gsub("{version}", ref$airportsdata_version, ref$airportsdata_url, fixed = TRUE),
      form = FALSE, fields = c("iata", "lat", "lon", "tz")
    )
  )
}

#' Read a source file with every column as text
#'
#' @param path Path to a CSV.
#' @param fields Columns to return. It is an error if one is missing.
read_source <- function(path, fields) {
  data <- suppressWarnings(readr::read_csv(
    path,
    col_types = readr::cols(.default = "c"), na = "", progress = FALSE
  ))
  absent <- setdiff(fields, names(data))
  if (length(absent) > 0) {
    stop("Columns missing in ", path, ": ", paste(absent, collapse = ", "), call. = FALSE)
  }
  as.data.frame(data[fields])
}

#' Get the source files, downloading those that are not on disk
#'
#' The manifest records the origin, date and checksum of each file. A file on
#' disk must match it. Each file is downloaded to a temporary name and checked
#' before it is saved.
#'
#' @param config Project configuration.
#' @param force Download again the files on disk?
#' @return A named list of data frames, one per source.
get_sources <- function(config, force = FALSE) {
  dir <- file.path(config$paths$raw, "reference")
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  manifest_path <- config$paths$reference_manifest
  manifest <- if (file.exists(manifest_path)) {
    utils::read.csv(manifest_path, colClasses = "character")
  }
  sources <- reference_sources(config)

  for (name in names(sources)) {
    source <- sources[[name]]
    path <- file.path(dir, paste0(name, ".csv"))
    known <- manifest[manifest$source == name, ]
    if (file.exists(path) && !force) {
      if (NROW(known) != 1 || known$sha256 != file_sha256(path) || known$url != source$url) {
        stop(path, " does not match the manifest. Use --force to download it again.", call. = FALSE)
      }
      next
    }
    part <- paste0(path, ".part")
    if (source$form) {
      fetch_bts_table(source$url, source$fields, part, config$download$timeout_seconds)
    } else {
      fetch_file(
        source$url, part,
        timeout_seconds = config$download$timeout_seconds,
        max_tries = config$download$max_tries
      )
    }
    n_rows <- nrow(read_source(part, source$fields))
    sha256 <- file_sha256(part)
    if (NROW(known) == 1 && known$sha256 != sha256) {
      warning(name, " has changed since ", known$downloaded_at, ".", call. = FALSE)
    }
    if (!file.rename(part, path)) stop("Could not save ", path, call. = FALSE)
    entry <- data.frame(
      source = name, url = source$url,
      downloaded_at = format(file.mtime(path), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
      bytes = as.character(file.size(path)), sha256 = sha256, n_rows = as.character(n_rows)
    )
    manifest <- rbind(manifest[manifest$source != name, ], entry)
    utils::write.csv(manifest, manifest_path, row.names = FALSE)
  }
  lapply(stats::setNames(nm = names(sources)), \(name) {
    read_source(file.path(dir, paste0(name, ".csv")), sources[[name]]$fields)
  })
}

#' Distance between two points, in kilometres
#'
#' @param lat1,lon1,lat2,lon2 Coordinates in degrees.
distance_km <- function(lat1, lon1, lat2, lon2) {
  rad <- pi / 180
  a <- sin((lat2 - lat1) * rad / 2)^2 +
    cos(lat1 * rad) * cos(lat2 * rad) * sin((lon2 - lon1) * rad / 2)^2
  2 * 6371 * asin(sqrt(a))
}

#' Standard UTC offset of a time zone, as BTS writes it ("-0500")
#'
#' @param time_zone IANA names.
standard_offset <- function(time_zone) {
  vapply(
    time_zone,
    \(tz) format(as.POSIXct("2025-01-15 12:00", tz = "UTC"), "%z", tz = tz),
    character(1),
    USE.NAMES = FALSE
  )
}

#' Build the airports table
#'
#' Airports are identified by `airport_id`. Attributes are the latest ones in
#' the BTS Master Coordinate table, so a code or a name can differ from those in
#' use on the date of a flight. The time zone comes from airportsdata, matched by
#' the latest code. The match is accepted only if both sources place the airport
#' within 5 km and BTS gives the same standard UTC offset.
#'
#' @param ids Airport IDs that the table must contain.
#' @param master Source `bts_master_coordinate`.
#' @param airportsdata Source `airportsdata`.
#' @return A data frame with one row per airport.
build_airports <- function(ids, master, airportsdata) {
  latest <- master[master$AIRPORT_IS_LATEST == "1", ]
  ids <- sort(unique(as.integer(ids)))
  stop_if_any(ids[!ids %in% latest$AIRPORT_ID], "Airports not in the BTS table")
  stop_if_any(
    intersect(ids, latest$AIRPORT_ID[duplicated(latest$AIRPORT_ID)]),
    "Airports with several latest rows in the BTS table"
  )
  latest <- latest[match(ids, latest$AIRPORT_ID), ]

  code <- latest$AIRPORT
  candidates <- airportsdata[airportsdata$iata %in% code, ]
  stop_if_any(setdiff(code, candidates$iata), "Airports without a time zone")
  stop_if_any(
    candidates$iata[duplicated(candidates$iata)], "Airports repeated in airportsdata"
  )
  zones <- candidates[match(code, candidates$iata), ]
  stop_if_any(code[!zones$tz %in% OlsonNames()], "Airports with an unknown time zone")

  latitude <- as.numeric(latest$LATITUDE)
  longitude <- as.numeric(latest$LONGITUDE)
  km <- distance_km(latitude, longitude, as.numeric(zones$lat), as.numeric(zones$lon))
  stop_if_any(code[is.na(km) | km > 5], "Airports placed elsewhere by airportsdata")
  offset <- latest$UTC_LOCAL_TIME_VARIATION
  stop_if_any(
    code[is.na(offset) | standard_offset(zones$tz) != offset],
    "Airports whose UTC offset differs from that of BTS"
  )

  data.frame(
    airport_id = ids,
    latest_code = code,
    name = latest$DISPLAY_AIRPORT_NAME,
    city_name = latest$DISPLAY_AIRPORT_CITY_NAME_FULL,
    state = latest$AIRPORT_STATE_CODE,
    state_fips = latest$AIRPORT_STATE_FIPS,
    state_name = latest$AIRPORT_STATE_NAME,
    wac = as.integer(latest$AIRPORT_WAC),
    city_market_id = as.integer(latest$CITY_MARKET_ID),
    latitude = latitude,
    longitude = longitude,
    time_zone = zones$tz
  )
}

#' Build the carriers table
#'
#' @param used Data frame with the `carrier` and `carrier_dot_id` that the table
#'   must contain.
#' @param decode Source `bts_carrier_decode`. It has several rows per carrier.
#' @return A data frame with one row per carrier.
build_carriers <- function(used, decode) {
  used <- unique(used[c("carrier", "carrier_dot_id")])
  used <- used[order(used$carrier), ]
  names <- unique(decode[c("UNIQUE_CARRIER", "AIRLINE_ID", "UNIQUE_CARRIER_NAME")])
  key <- paste(names$UNIQUE_CARRIER, names$AIRLINE_ID)
  used_key <- paste(used$carrier, used$carrier_dot_id)
  stop_if_any(setdiff(used_key, key), "Carriers not in the BTS table")
  stop_if_any(intersect(used_key, key[duplicated(key)]), "Carriers with several names")
  data.frame(
    carrier = used$carrier,
    carrier_dot_id = as.integer(used$carrier_dot_id),
    name = names$UNIQUE_CARRIER_NAME[match(used_key, key)]
  )
}

#' Build the table of cancellation codes
#'
#' @param lookup Source `bts_cancellation`.
build_cancellation_codes <- function(lookup) {
  data.frame(cancellation_code = lookup$Code, description = lookup$Description)
}

#' Stop if there is any value, and list the values
#'
#' @param values Vector of offending values.
#' @param message Description of the problem.
stop_if_any <- function(values, message) {
  if (length(values) > 0) {
    stop(message, ": ", paste(values, collapse = ", "), call. = FALSE)
  }
}
