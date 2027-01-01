# Step 3: clean, validate and save each month.
#
# Run from the root of the repository, after scripts/02_build_reference.R:
#   Rscript scripts/03_clean.R                        # everything in config.yml
#   Rscript scripts/03_clean.R --year=2025 --month=1  # a single month
#
# Output: Parquet files in data/processed/flights/, one per month, and
# metadata/validation_results.csv. A month that fails a check is not saved.

if (!file.exists("config.yml")) {
  stop("Run this script from the root of the repository.", call. = FALSE)
}
for (file in c("download.R", "read.R", "datetime.R", "clean.R", "validate.R", "store.R")) {
  source(file.path("R", file))
}

cfg <- config::get(file = "config.yml")
periods <- chosen_periods(commandArgs(trailingOnly = TRUE), cfg)
options(warn = 1) # show warnings as they happen

schema <- read_schema(cfg$paths$schema)
expected <- expected_columns(schema, utils::read.csv(cfg$paths$derived_columns))
airports <- utils::read.csv(file.path(cfg$paths$reference, "airports.csv"))
manifest <- read_manifest(cfg$paths$manifest)

for (i in seq_len(nrow(periods))) {
  year <- periods$year[i]
  month <- periods$month[i]
  period <- sprintf("%d-%02d", year, month)
  message(period, " ... ", appendLF = FALSE)

  raw <- read_month(year, month, cfg)
  flights <- clean_month(raw, schema, airports)
  n_rows <- manifest$n_rows[manifest$year == year & manifest$month == month]
  results <- validate_month(flights, year, month, n_rows, expected, raw)
  save_results(results, year, month, cfg$paths$validation)
  stop_if_failed(results, period)

  path <- write_month(flights, cfg$paths$processed, year, month)
  message(sprintf(
    "%d flights, %d checks passed, %.1f MB",
    nrow(flights), nrow(results), file.size(path) / 1e6
  ))
}
