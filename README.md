# bts-ontime-r

A reproducible R pipeline that downloads, cleans and documents the **Reporting Carrier On-Time Performance (1987-present)** table of the U.S. Bureau of Transportation Statistics (BTS). Its goal is a clean, documented dataset on which air transport delays can be analysed. Modelling those delays is outside its scope.

The current scope is the 12 months of 2025. Years and months are set in [`config.yml`](config.yml).

## Status

This project is under development. Only the download step is available.

| Step | Status |
|---|---|
| Download and verify the monthly files | Available |
| Build reference tables (carriers, airports, time zones) | Planned |
| Clean the data and write Parquet files | Planned |
| Validate each month | Planned |
| Documentation of cleaning decisions, data dictionary and data quality | Planned |

## Quick start

You need [R](https://www.r-project.org/) and an internet connection. [`renv.lock`](renv.lock) records the R version and the package versions used.

```bash
git clone https://github.com/jmsallan/bts-ontime-r.git
cd bts-ontime-r
Rscript -e 'renv::restore()'
Rscript scripts/01_download.R
```

The last command downloads every month listed in `config.yml`, one at a time. A monthly ZIP file takes about 30 MB, and the CSV inside it about 250 MB. The files are not extracted to disk.

To download a single month:

```bash
Rscript scripts/01_download.R --year=2025 --month=1
```

Add `--force` to download again a file that is already on disk.

To run the tests, which need neither BTS data nor a network connection:

```bash
Rscript -e 'testthat::test_dir("tests/testthat")'
```

## Outputs

| Path | Contents | In the repository |
|---|---|---|
| `data/raw/` | Monthly ZIP files, exactly as published by BTS | No |
| [`metadata/download_manifest.csv`](metadata/download_manifest.csv) | For each month: URL, download date, size, SHA-256 checksums and number of rows | Yes |

The data files are large and can be downloaded again, so they are not stored here. The manifest identifies exactly which files were used.

BTS can revise months it has already published. If a file downloaded again has different contents from those recorded in the manifest, the script gives a warning and moves the previous ZIP file, if there is one, to `data/raw/superseded/`.

## Data source

Bureau of Transportation Statistics, U.S. Department of Transportation. *Airline On-Time Performance Data: Reporting Carrier On-Time Performance (1987-present)*.

- [Table page and field definitions](https://www.transtats.bts.gov/DL_SelectFields.aspx?gnoyr_VQ=FGJ&QO_fu146_anzr=b0-gvzr)
- [Release history](https://www.transtats.bts.gov/releaseinfo.asp)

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

These licenses do not cover the BTS data.
