# Step 4: check the clean dataset as it is on disk.
#
# Run from the root of the repository, after scripts/03_clean.R:
#   Rscript scripts/04_validate.R
#   Rscript scripts/04_validate.R --year=2025 --month=1
#
# It repeats the checks of step 3 that do not need the raw files, now on the
# saved Parquet files. It writes nothing.

if (!file.exists("config.yml")) {
  stop("Run this script from the root of the repository.", call. = FALSE)
}
for (file in c("download.R", "read.R", "validate.R", "store.R")) {
  source(file.path("R", file))
}

cfg <- config::get(file = "config.yml")
periods <- chosen_periods(commandArgs(trailingOnly = TRUE), cfg)
expected <- expected_columns(
  read_schema(cfg$paths$schema), utils::read.csv(cfg$paths$derived_columns)
)
manifest <- read_manifest(cfg$paths$manifest)

for (i in seq_len(nrow(periods))) {
  year <- periods$year[i]
  month <- periods$month[i]
  period <- sprintf("%d-%02d", year, month)
  n_rows <- manifest$n_rows[manifest$year == year & manifest$month == month]
  if (length(n_rows) != 1) stop(period, " is not in the manifest.", call. = FALSE)
  flights <- read_clean_month(cfg$paths$processed, year, month)
  results <- validate_month(flights, year, month, n_rows, expected)
  stop_if_failed(results, period)
  message(period, ": ", nrow(flights), " flights, ", nrow(results), " checks passed")
}
