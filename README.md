# bts-ontime-r

[![tests](https://github.com/jmsallan/bts-ontime-r/actions/workflows/tests.yml/badge.svg)](https://github.com/jmsallan/bts-ontime-r/actions/workflows/tests.yml)

A reproducible R pipeline that downloads, cleans and documents the **Reporting Carrier On-Time Performance (1987-present)** table of the U.S. Bureau of Transportation Statistics (BTS). Its goal is a clean, documented dataset on which air transport delays can be analysed. Modelling those delays is outside its scope.

The current scope is the 12 months of 2025. Years and months are set in [`config.yml`](config.yml).

The documentation is on the [project website](https://jmsallan.github.io/bts-ontime-r/).

## Status

This project is under development. The clean dataset can already be generated.

| Step | Status |
|---|---|
| Download and verify the monthly files | Available |
| Build reference tables (carriers, airports, time zones) | Available |
| Clean the data and write Parquet files | Available |
| Validate each month | Available |
| Documentation of the [acquisition and reading](docs/01-data-acquisition.qmd) and [cleaning](docs/02-data-cleaning.qmd) of the data | Available |
| [Data quality report](docs/04-data-quality.qmd), with a comparison with the totals published by BTS | Available |
| [Data dictionary](docs/03-data-dictionary.qmd) | Available |

## Quick start

You need [R](https://www.r-project.org/) and an internet connection. [`renv.lock`](renv.lock) records the R version and the package versions used.

```bash
git clone https://github.com/jmsallan/bts-ontime-r.git
cd bts-ontime-r
Rscript -e 'renv::restore()'
Rscript scripts/run_all.R
```

The last command runs these four scripts in order, and stops if one fails. They can also be run separately:

```bash
Rscript scripts/01_download.R
Rscript scripts/02_build_reference.R
Rscript scripts/03_clean.R
Rscript scripts/04_validate.R
```

The first script downloads every month listed in `config.yml`, one at a time. A monthly ZIP file takes about 30 MB, and the CSV inside it about 250 MB. The files are not extracted to disk. The second script builds the tables of airports and carriers. The third cleans and validates each month and saves it, and the fourth checks the saved files.

For the 12 months of 2025, the whole process took 11 minutes on a Mac, of which 3 were processing and the rest downloading. It needs about 550 MB of disk space, besides the R packages. If it is interrupted, run it again: months already downloaded are skipped.

After downloading, git shows `metadata/download_manifest.csv` and `metadata/reference_manifest.csv` as modified, because they record the date of each download. If only the `downloaded_at` column changes, the data are the same as those used here. If `csv_sha256` changes, BTS has revised that month.

To process a single month, which also works with the third and fourth scripts:

```bash
Rscript scripts/01_download.R --year=2025 --month=1
```

Add `--force` to the first script to download again a file that is already on disk.

To run the tests, which need neither BTS data nor a network connection:

```bash
Rscript -e 'testthat::test_dir("tests/testthat")'
```

GitHub Actions runs them on Linux, Windows and macOS after each push to `main` and in each pull request.

## Outputs

| Path | Contents | In the repository |
|---|---|---|
| `data/raw/` | Monthly ZIP files, exactly as published by BTS | No |
| [`metadata/download_manifest.csv`](metadata/download_manifest.csv) | For each month: URL, download date, size, SHA-256 checksums and number of rows | Yes |
| `data/processed/flights/` | The clean dataset: one Parquet file per month, in folders by year and month | No |
| [`data/reference/`](data/reference/README.md) | Airports with their time zones, carriers and cancellation codes | Yes |
| [`metadata/schema.csv`](metadata/schema.csv) and [`metadata/derived_columns.csv`](metadata/derived_columns.csv) | Description of the columns published by BTS, and of those added here | Yes |
| [`metadata/validation_results.csv`](metadata/validation_results.csv) | Result of each check in each month | Yes |
| [`metadata/bts_published_totals.csv`](metadata/bts_published_totals.csv) | Monthly totals published by BTS, to compare with the dataset | Yes |
| [`metadata/reference_manifest.csv`](metadata/reference_manifest.csv) | Origin, date and checksum of the sources of the reference tables | Yes |

The data files are large and can be generated again, so they are not stored here. The manifest identifies exactly which files were used.

BTS can revise months it has already published. If a file downloaded again has different contents from those recorded in the manifest, the script gives a warning and moves the previous ZIP file, if there is one, to `data/raw/superseded/`.

### Using the clean dataset

```r
flights <- arrow::open_dataset("data/processed/flights")
january <- arrow::read_parquet("data/processed/flights/year=2025/month=1/part-0.parquet")
```

The first line does not load the data into memory: it opens the whole dataset so that it can be queried, for example with `dplyr`. Before using the data, read about the `flag_*` columns and the missing values in [Data cleaning](docs/02-data-cleaning.qmd).

## Data source

Bureau of Transportation Statistics, U.S. Department of Transportation. *Airline On-Time Performance Data: Reporting Carrier On-Time Performance (1987-present)*.

- [Table page and field definitions](https://www.transtats.bts.gov/DL_SelectFields.aspx?gnoyr_VQ=FGJ&QO_fu146_anzr=b0-gvzr)
- [Release history](https://www.transtats.bts.gov/releaseinfo.asp)

The names and attributes of airports and carriers come from other BTS tables, and the time zones from [airportsdata](https://github.com/mborsetti/airportsdata). See the [notes on the reference tables](data/reference/README.md).

Three points to bear in mind when using the data:

- Reporting carriers are the airlines that operate the flights, which are not always the brands that sold them. BTS publishes a separate *Marketing Carrier On-Time Performance* table, which this project does not use.
- The set of reporting carriers changes over the years, so a change in the number of flights is not necessarily a change in traffic.
- Clock times are local to each airport.

This project is not affiliated with or endorsed by BTS.

## Citation

To cite this repository, use the information in [`CITATION.cff`](CITATION.cff), or the "Cite this repository" option on GitHub. Please cite BTS as the source of the data as well, with the download dates given in the manifest.

## License

- Code: [MIT](LICENSE)
- This README and the documentation in `docs/`: [CC BY 4.0](LICENSE-docs.md)

These licenses do not cover the BTS data or the time zones taken from airportsdata, which has its own MIT license.
