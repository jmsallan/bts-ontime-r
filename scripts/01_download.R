# Step 1: download the monthly BTS files listed in config.yml.
#
# Run from the root of the repository:
#   Rscript scripts/01_download.R                        # everything in config.yml
#   Rscript scripts/01_download.R --year=2025 --month=1  # a single month
#   Rscript scripts/01_download.R --force                # download again
#
# Output: ZIP files in data/raw/ and metadata/download_manifest.csv

if (!file.exists("config.yml")) {
  stop("Run this script from the root of the repository.", call. = FALSE)
}

packages <- c("config", "httr2", "openssl")
missing <- packages[!vapply(packages, requireNamespace, logical(1), quietly = TRUE)]
if (length(missing) > 0) {
  stop("Install these packages first: ", paste(missing, collapse = ", "), call. = FALSE)
}

source("R/download.R")

# Options ---------------------------------------------------------------------

args <- commandArgs(trailingOnly = TRUE)
unknown <- args[!grepl("^(--force|--year=[0-9]{4}|--month=[0-9]{1,2})$", args)]
if (length(unknown) > 0) {
  stop("Unknown option: ", paste(unknown, collapse = " "), call. = FALSE)
}
option_value <- function(name, default) {
  prefix <- paste0("--", name, "=")
  value <- args[startsWith(args, prefix)]
  if (length(value) == 0) default else as.integer(sub(prefix, "", value, fixed = TRUE))
}

cfg <- config::get(file = "config.yml")
force <- "--force" %in% args
periods <- expand.grid(
  month = option_value("month", cfg$months),
  year = option_value("year", cfg$years)
)
if (!all(periods$month %in% 1:12)) {
  stop("Months must be between 1 and 12.", call. = FALSE)
}

# Download --------------------------------------------------------------------

options(warn = 1) # show warnings as they happen
status <- character(nrow(periods))

for (i in seq_len(nrow(periods))) {
  year <- periods$year[i]
  month <- periods$month[i]
  message(sprintf("%d-%02d ... ", year, month), appendLF = FALSE)

  # One failed month does not prevent the others from being downloaded.
  status[i] <- tryCatch(
    download_month(year, month, cfg, force = force),
    error = function(e) {
      message("ERROR: ", conditionMessage(e))
      # httr2 keeps the underlying cause (DNS, TLS, timeout) in the parent.
      if (!is.null(e$parent)) message("  Cause: ", conditionMessage(e$parent))
      "failed"
    }
  )
  if (status[i] != "failed") message(status[i])

  used_network <- !status[i] %in% c("skipped", "registered")
  if (used_network && i < nrow(periods)) Sys.sleep(cfg$download$pause_seconds)
}

# Summary ---------------------------------------------------------------------

counts <- table(status)
message("\nSummary: ", paste(counts, names(counts), collapse = ", "))
if (any(status == "failed")) {
  stop("Some months could not be downloaded. Run the script again to retry them.", call. = FALSE)
}
