# Run the whole pipeline, for all the months listed in config.yml.
#
# Run from the root of the repository:
#   Rscript scripts/run_all.R
#
# Each step runs in its own R process, as if it were run by hand. If one fails,
# the following ones are not run. To process a single month, or to download
# files again, run the steps separately: see the options in each script.

if (!file.exists("config.yml")) {
  stop("Run this script from the root of the repository.", call. = FALSE)
}
args <- commandArgs(trailingOnly = TRUE)
if (length(args) > 0) {
  stop("This script has no options: ", paste(args, collapse = " "), call. = FALSE)
}

steps <- file.path("scripts", c(
  "01_download.R",
  "02_build_reference.R",
  "03_clean.R",
  "04_validate.R"
))
rscript <- file.path(R.home("bin"), "Rscript")
start <- Sys.time()

for (step in steps) {
  message("\n== ", step)
  exit_code <- system2(rscript, step)
  if (exit_code != 0) {
    stop(step, " failed. The following steps were not run.", call. = FALSE)
  }
}

minutes <- as.numeric(difftime(Sys.time(), start, units = "mins"))
message(sprintf("\nAll the steps finished in %.1f minutes.", minutes))
