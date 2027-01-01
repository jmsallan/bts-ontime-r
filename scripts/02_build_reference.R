# Step 2: build the reference tables of airports, carriers and cancellation codes.
#
# Run from the root of the repository, after scripts/01_download.R:
#   Rscript scripts/02_build_reference.R          # use the source files on disk
#   Rscript scripts/02_build_reference.R --force  # download the sources again
#
# Output: CSV files in data/reference/ and metadata/reference_manifest.csv
# The tables hold the airports and carriers found in the months of config.yml.

if (!file.exists("config.yml")) {
  stop("Run this script from the root of the repository.", call. = FALSE)
}
source("R/download.R")
source("R/read.R")
source("R/reference.R")

args <- commandArgs(trailingOnly = TRUE)
unknown <- setdiff(args, "--force")
if (length(unknown) > 0) {
  stop("Unknown option: ", paste(unknown, collapse = " "), call. = FALSE)
}
options(warn = 1) # show warnings as they happen
cfg <- config::get(file = "config.yml")
sources <- get_sources(cfg, force = "--force" %in% args)

# Airports and carriers in use ------------------------------------------------

airport_ids <- integer()
carriers <- data.frame()
for (year in cfg$years) {
  for (month in cfg$months) {
    message(sprintf("Reading %d-%02d", year, month))
    flights <- read_month(year, month, cfg)
    airport_ids <- union(
      airport_ids, c(flights$OriginAirportID, flights$DestAirportID)
    )
    carriers <- unique(rbind(carriers, data.frame(
      carrier = flights$Reporting_Airline,
      carrier_dot_id = flights$DOT_ID_Reporting_Airline
    )))
  }
}

# Tables ----------------------------------------------------------------------

tables <- list(
  airports = build_airports(
    airport_ids, sources$bts_master_coordinate, sources$airportsdata
  ),
  carriers = build_carriers(carriers, sources$bts_carrier_decode),
  cancellation_codes = build_cancellation_codes(sources$bts_cancellation)
)
dir.create(cfg$paths$reference, recursive = TRUE, showWarnings = FALSE)
for (name in names(tables)) {
  path <- file.path(cfg$paths$reference, paste0(name, ".csv"))
  utils::write.csv(tables[[name]], path, row.names = FALSE, na = "")
  message(path, ": ", nrow(tables[[name]]), " rows")
}
