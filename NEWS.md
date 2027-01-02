# News

## 1.1.0 (2027-01-02)

Adds 2024. The dataset now covers 24 months: 14,080,680 domestic flights of 15 airlines between 358 airports. The data of 2025 are the same as in version 1.0.0.

### New data

- 7,079,061 flights of 2024. The files have the same columns and format as those of 2025.
- One more airline, Endeavor Air, and six more airports in the reference tables.

### Changes in the cleaning rules

Both changes affect only 2 flights, of July 2024. Their published values are kept.

- `flag_no_cause` also marks the delays whose five causes are missing, and not only those with the five at 0.
- `flag_air_return` requires a landing time at the diversion airport.

### Changes in the checks

- The download now compares the CRC-32 checksum of each file, and not only its size. Version 1.0.0 could accept a damaged file in rare cases. The files of 2024 and 2025 have been checked and are not damaged.
- The validation has a new check: flights 15 minutes late or more must have the five causes, unless they are flagged.

### How it was checked

- Of 168 monthly figures compared with those published by BTS, 166 are equal. All those of 2024 are. The other two differ by one flight of December 2025, as in version 1.0.0.
- The 24 months pass the 15 checks of the validation.

### Limitations

- Only 2024 and 2025 have been processed. Earlier years may have differences that need changes in the code.
- The whole process has been run only on macOS. On Linux and Windows, only the tests are run.
- The dataset is not included in the release. `Rscript scripts/run_all.R` generates it. Downloading a year has taken between 8 and 27 minutes, and processing the 24 months takes about 6.

## 1.0.0 (2027-01-01)

First release. It covers the 12 months of 2025: 7,001,619 domestic flights of 14 airlines between 352 airports.

### What it does

- Downloads the monthly files of the *Reporting Carrier On-Time Performance* table published by BTS, and records the origin, date and checksums of each one.
- Cleans the data: 55 of the 109 columns published by BTS are kept, with clear names and types, and 12 are added. Among them are the departure and arrival times in UTC, which BTS does not provide.
- Keeps every flight and every value as published. Doubtful values are marked in `flag_*` columns: 1,033 flights have at least one.
- Validates each month before saving it as a Parquet file.
- Provides reference tables of airports, with their time zones, and carriers.
- Documents the process, every cleaning decision, the columns and the quality of the data on the [project website](https://jmsallan.github.io/bts-ontime-r/).

### How it was checked

- The monthly totals were compared with those published by BTS. Of 84 figures, 82 are equal. The other two differ by one flight: BTS counts one more delayed departure, and one fewer on time, in December.
- The whole process was repeated on macOS from a new copy of the repository, downloading everything again. The resulting data files were identical.
- The tests pass on Linux, Windows and macOS.

### Limitations

- Only 2025 has been processed. Other years may have differences that need changes in the code.
- The whole process has been run only on macOS. On Linux and Windows, only the tests have been run.
- The dataset is not included in the release. `Rscript scripts/run_all.R` generates it in about 11 minutes, most of them downloading. BTS can revise the months it has published, and the checksums in `metadata/download_manifest.csv` show whether it has.
