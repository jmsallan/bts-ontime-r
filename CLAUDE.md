# CLAUDE.md

## Project

Reproducible R pipeline that downloads, cleans and documents the **Reporting Carrier On-Time Performance (1987-present)** table of the U.S. Bureau of Transportation Statistics (BTS), as a basis for air transport delay analysis.

- **Current scope:** the 24 months of 2024 and 2025.
- **Next:** other years. Never hard-code a year; years and months come from `config.yml`.
- **Out of scope:** delay modelling. This repository ends at a clean, documented dataset.

The repository is public and its purpose is to document the process, so an undocumented cleaning decision counts as unfinished work.

## Language

Everything in the repository is in English: code, comments, documentation, commit messages, issues. The maintainer may write to you in Spanish; reply in the language he uses.

## Structure

```
.
├── CLAUDE.md
├── README.md                  # purpose, quick start, outputs, data source and citation
├── LICENSE                    # MIT, code
├── LICENSE-docs.md            # CC BY 4.0, README.md and docs/
├── CITATION.cff               # update version and date-released in each release
├── NEWS.md                    # changes in each version; text of the GitHub release
├── config.yml                 # years, months, URL template, paths
├── renv.lock
├── R/                         # functions only, no side effects when sourced
│   ├── download.R             # build URLs, download, check ZIPs, write manifest
│   ├── read.R                 # read raw CSV with an explicit schema
│   ├── reference.R            # get the sources of the reference tables and build them
│   ├── clean.R                # select, rename, type, recode
│   ├── datetime.R             # hhmm parsing, UTC timestamps
│   ├── validate.R             # checks run on every cleaned month
│   └── store.R                # write and read the Parquet files
├── scripts/                   # thin entry points, run in order
│   ├── 01_download.R
│   ├── 02_build_reference.R
│   ├── 03_clean.R
│   ├── 04_validate.R
│   └── run_all.R              # the four steps, each in its own R process
├── metadata/                  # committed
│   ├── schema.csv             # raw name, clean name, clean type, unit, description, kept, drop reason
│   ├── derived_columns.csv    # columns added when cleaning: name, type, unit, description
│   ├── download_manifest.csv  # one row per month: origin, date, checksums, rows
│   ├── reference_manifest.csv # one row per source of the reference tables
│   ├── validation_results.csv # result of each check in each month
│   └── bts_published_totals.csv # monthly totals published by BTS, copied by hand
├── data/
│   ├── raw/                   # monthly ZIPs as downloaded; NOT committed
│   ├── processed/             # Parquet, partitioned by year and month; NOT committed
│   └── reference/             # small lookups (carriers, airports, time zones); committed
├── docs/                      # Quarto sources of the website
│   ├── index.qmd              # home page
│   ├── 01-data-acquisition.qmd
│   ├── 02-data-cleaning.qmd   # includes the decision log
│   ├── 03-data-dictionary.qmd # generated from schema.csv and derived_columns.csv
│   └── 04-data-quality.qmd    # comparison with BTS totals, missing values, flags
├── .github/workflows/tests.yml # run the tests on Linux, Windows and macOS
└── tests/testthat/
    └── fixtures/              # a few dozen real rows covering the edge cases
```

## Commands

```bash
Rscript -e 'renv::restore()'
Rscript scripts/run_all.R
Rscript scripts/01_download.R --year=2025 --month=1   # one month; add --force to download again
Rscript -e 'testthat::test_dir("tests/testthat")'
quarto render docs
quarto publish gh-pages docs   # publish the website; only when the maintainer asks
```

## Data source

- Table page and field definitions: https://www.transtats.bts.gov/DL_SelectFields.aspx?gnoyr_VQ=FGJ&QO_fu146_anzr=b0-gvzr
- Release history: https://www.transtats.bts.gov/releaseinfo.asp
- Prezipped monthly files (month without leading zero):

  ```
  https://transtats.bts.gov/PREZIP/On_Time_Reporting_Carrier_On_Time_Performance_1987_present_{year}_{month}.zip
  ```

- CSV expected inside: `On_Time_Reporting_Carrier_On_Time_Performance_(1987_present)_{year}_{month}.csv`

Do not confuse this table with *Marketing Carrier On-Time Performance* (from January 2018), which has a different schema and coverage. Do not mix them.

### Download rules

- Skip a month already on disk whose checksum matches the manifest; provide a `force` option. BTS can revise published months, so a change on re-download must be reported, never silently accepted. Compare `csv_sha256` (contents), because the ZIP checksum can change without the data changing. The replaced ZIP goes to `data/raw/superseded/`.
- Download sequentially with a pause and a few retries with backoff. Raise R's default 60 s timeout.
- Download to a temporary name and rename only after the ZIP opens, contains the expected CSV, and its size and CRC-32 are right. Base R does not check the CRC of a ZIP: see `zip_to_gzip()`. A server error can arrive as an HTML page saved as `.zip`.
- Never disable TLS certificate verification. If it fails, stop and report it.
- Files in `data/raw/` are immutable. All corrections happen in code.

## Domain rules

These are the easy mistakes. Read them before touching cleaning code.

### Times

- Clock fields are **local time at the airport concerned**, as `hhmm`. Read them as character to keep leading zeros. `2400` means midnight at the end of the day.
- `FlightDate` is the departure date. Arrivals, and heavily delayed departures, can fall on a later date.
- **Do not build timestamps by pasting `FlightDate` onto each clock field.** Anchor on scheduled departure and add durations:
  - `sched_dep_utc` = `FlightDate` + `CRSDepTime`, in the origin time zone, converted to UTC
  - `sched_arr_utc` = `sched_dep_utc` + `CRSElapsedTime`
  - `dep_utc` = `sched_dep_utc` + `DepDelay` (less 1440 minutes in the case of `flag_day_shift`)
  - `arr_utc` = `dep_utc` + `ActualElapsedTime`
- Convert the results back to local time and compare with the reported clock fields. Report the mismatch rate; do not correct mismatches silently.
- BTS does not supply time zones here. Use IANA names (`America/Phoenix`), never fixed offsets, because of daylight saving. Flag local times that are ambiguous or non-existent on changeover days.
- UTC timestamps are needed to order the flights of one aircraft (`Tail_Number`) and study delay propagation.

### Delays

- `DepDelay` and `ArrDelay` are signed minutes (negative = early). `DepDelayMinutes` and `ArrDelayMinutes` set early flights to 0. Keep the signed versions; the others can be derived.
- `DepDel15` and `ArrDel15` flag delays of 15 minutes or more, the BTS definition of "delayed".
- Cause fields (`CarrierDelay`, `WeatherDelay`, `NASDelay`, `SecurityDelay`, `LateAircraftDelay`) exist from June 2003. They are expected only for flights with `ArrDel15 == 1`, summing to `ArrDelay`. Elsewhere `NA` means "not applicable": **do not replace it with 0**.
- `WeatherDelay` covers extreme weather only; other weather is inside `NASDelay`.

### Cancelled and diverted flights

- Keep them in the dataset, with a `status` column: `completed`, `cancelled`, `diverted`.
- Their missing times are structural. Never drop rows with a blanket `na.omit()` or `drop_na()`, and never impute.
- `CancellationCode`: A = carrier, B = weather, C = NAS, D = security. Confirm against the BTS lookup table.
- A flight that is not diverted can have `Div1Airport` without `Div1WheelsOn`: there is no sign that it landed there (2 flights of 2024).
- `DivAirportLandings == 9` is a code, not a count: the flight landed elsewhere, nearly always back at its origin, and is not counted as diverted. If it was completed, `AirTime` includes time on the ground.
- Diverted flights have no `ActualElapsedTime`. If they reached their destination, use `DivActualElapsedTime` and `DivArrDelay`. Diversion fields exist from October 2008.

### Identifiers

- For comparisons across years, use `Reporting_Airline` or `DOT_ID_Reporting_Airline` for carriers and `OriginAirportID` / `DestAirportID` for airports. IATA codes can be reused.
- The set of reporting carriers changes between years, so changes in totals are not necessarily changes in traffic. Document the carriers present in each year.
- Reporting carriers operate the flight; they are not necessarily the brand that sold it.
- Candidate key: `FlightDate`, `Reporting_Airline`, `Flight_Number_Reporting_Airline`, `OriginAirportID`, `DestAirportID`, `CRSDepTime`. Test its uniqueness; do not assume it.

## Confirmed on the files of 2024 and 2025

Checked on the 24 monthly files (7,079,061 rows in 2024 and 7,001,619 in 2025). Other years may differ: the validation of each month must still test the last two points.

- The URL template and the CSV name are correct. The ZIP also contains a `readme.html`.
- The CSV has 109 named columns, plus an empty, unnamed last column created by a trailing comma. Drop that column when reading.
- The file contains only ASCII characters. Read it as UTF-8.
- `2400` appears in the actual times and, rarely, in the scheduled ones: `CRSDepTime` in 1 flight of each year and `CRSArrTime` in 2 of 2025. `0000` does not appear.
- `ArrDel15` is empty for every cancelled or diverted flight. Do not treat these flights as on time.
- Cause fields are filled only for flights with `ArrDel15 == 1`, and sum to `ArrDelay`. The exceptions are 14 flights of 2025 (September to November, all `WN`), where the five causes are 0, and 2 of 2024 (July, both `F9`), where they are missing. Flag these flights; do not correct them silently.
- The candidate key is unique within each month.

## Cleaning rules

The rules and their evidence are in the decision log of `docs/02-data-cleaning.qmd`. No row is removed and no reported value is changed: doubtful values are marked in `flag_*` columns, and corrections affect only derived columns.

## Validation

Every cleaned month must pass these checks before it is written:

- Rows in = rows out, unless a removal is documented and counted
- Columns match `metadata/schema.csv` and `metadata/derived_columns.csv`; an unknown or missing column is an error
- The candidate key is unique
- Causes are filled only for flights with `ArrDel15 == 1` and add up to `ArrDelay`, except for `flag_no_cause`
- `FlightDate` lies within the file's year and month, and every day is present
- `status` is consistent with `Cancelled` and `Diverted`, which are mutually exclusive
- `ArrDel15` is consistent with `ArrDelay`
- Every airport has a time zone, and no airport has schedules that suggest a wrong one

Extreme but possible values are flagged, not removed. Compare monthly totals with figures published by BTS, making sure they refer to reporting and not marketing carriers.

## R conventions

- Tidyverse style, native pipe `|>`, `snake_case`, explicit namespaces (`dplyr::filter()`) inside `R/`.
- Expected packages: `httr2`, `openssl`, `readr`, `dplyr`, `lubridate`, `arrow`, `config`, `testthat`, `renv`, and `knitr` and `rmarkdown` for `docs/`. Ask before adding others.
- Relative paths only; no `setwd()`.
- Process one month at a time. Never load a full year of raw CSV into memory; query the Parquet dataset lazily with `arrow`.
- Specify column types explicitly. Do not rely on type guessing.
- Document functions with roxygen2 comments.
- Each cleaning rule is a small function with a test.

## Git

- Never commit anything in `data/raw/` or `data/processed/`. The data are public, but the files are large and can be regenerated. The manifest records exactly which files were used.
- Small, single-purpose commits with imperative messages.
- When behaviour changes, update code, tests, `metadata/schema.csv` and `docs/` in the same commit.

## Working method

1. For a new cleaning rule, first show how many rows it affects, then propose the rule.
2. Record it in the decision log of `docs/02-data-cleaning.qmd`: issue, evidence, decision, rows affected.
3. Run tests and validation before saying that something works. If a download failed or a step was not run, say so.
4. Never fabricate or simulate BTS data to get past a failed download. Fixtures for cleaning are real rows; download tests may use placeholder files.
5. Numbers in the documentation are computed when it is rendered, not typed by hand.

## Extending to another year

1. Add the year to `config.yml` and run the pipeline.
2. Compare its columns with `metadata/schema.csv`, and record any difference there.
3. Update reference tables for new carriers and airports.
4. Review the start dates of the cause (June 2003) and diversion (October 2008) fields if going back that far.
5. Add the totals published by BTS for the year to `metadata/bts_published_totals.csv`, and render `docs/04-data-quality.qmd`.
