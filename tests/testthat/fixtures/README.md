# Test fixtures

`on_time_2024_sample.csv` and `on_time_2025_sample.csv` hold real lines of the monthly BTS files of each year, copied without changes below the original header. They were chosen to cover the cases in this table. A flight can also be an example of other cases.

| Case | Flights |
|---|---|
| completed, early arrival | 2025-01-01 AA 1 JFK-LAX; 2025-01-03 AA 1 JFK-LAX |
| completed, delayed 15 minutes or more, with causes | 2025-01-12 AA 1 JFK-LAX; 2025-01-10 AA 4 LAX-JFK |
| completed, arrival delay of exactly 15 minutes | 2025-01-06 AA 115 DFW-HNL |
| completed, arrival on the next day | 2025-01-05 AA 10 LAS-JFK |
| completed, departure delayed by more than 24 hours | 2025-01-09 AA 123 DFW-HNL |
| completed, returned to the gate before departure | 2025-01-17 AA 4 LAX-JFK |
| completed, `DivAirportLandings` is 9 | 2025-01-01 OO 4066 MSP-BIS |
| completed, `DivAirportLandings` is empty | 2025-09-06 YX 5859 JFK-MVY |
| delayed, but the five causes are 0 | 2025-09-08 WN 1671 FLL-BWI; 2025-10-30 WN 3884 LAS-SAN |
| delayed, but the five causes are empty; diversion airport without a landing time | 2024-07-10 F9 1665 BWI-MIA; 2024-07-15 F9 3470 IAH-MCO |
| `DepTime` is 2400 | 2025-01-10 AA 333 MIA-JAX |
| `ArrTime` is 2400 | 2025-01-26 AA 376 MIA-ORD |
| `CRSDepTime` is 2400 | 2025-07-24 OO 6512 DSM-ORD |
| `CRSArrTime` is 2400 | 2025-08-24 G4 2797 LCK-SAV |
| cancelled, code A | 2025-01-26 AA 3 JFK-LAX |
| cancelled, code B | 2025-01-05 AA 9 ABQ-DFW |
| cancelled, code C | 2025-01-23 AA 376 MIA-ORD |
| cancelled, code D | 2025-01-29 YX 5704 BOS-DCA |
| cancelled, without tail number | 2025-01-06 OH 5037 CLT-CVG |
| cancelled after departure | 2025-01-09 AA 115 DFW-HNL |
| cancelled, `DivAirportLandings` is 9 | 2025-01-29 AA 2897 MIA-DCA |
| diverted, reached its destination | 2025-01-23 AA 2 LAX-JFK; 2025-01-01 AA 5 ORD-MSY |
| diverted, did not reach its destination | 2025-01-29 AA 472 DFW-DCA |
| diverted to two airports | 2025-01-02 AA 1798 DFW-SAN |
| diverted to three airports | 2025-06-04 MQ 4017 CLT-SGF |
| diverted, negative elapsed time | 2025-01-11 AS 755 KOA-ANC |
| negative scheduled elapsed time | 2025-11-19 OO 3574 DTW-LEX; 2025-11-20 WN 32 HOU-DAL |
| scheduled elapsed time of 9 minutes | 2025-02-16 YX 5697 SAV-LGA |
| no scheduled elapsed time | 2025-06-27 HA 89 BOS-HNL |
| scheduled departure between 02:00 and 02:59 on the day clocks go forward (Puerto Rico, where they do not change) | 2025-03-09 UA 2219 SJU-EWR |
| scheduled departure between 01:00 and 01:59 on the day clocks go back (Puerto Rico, where they do not change) | 2025-11-02 UA 1162 BQN-EWR |
| from Phoenix, which has no daylight saving time | 2025-07-03 AA 980 PHX-BUR |
| from Honolulu to another time zone | 2025-01-01 AA 102 HNL-DFW |
| scheduled departure in the hour repeated when clocks go back | 2025-11-02 DL 2408 FAI-SEA; 2025-11-02 NK 1150 LAS-ORD |
| scheduled arrival time that disagrees with the scheduled elapsed time | 2025-01-15 YX 5660 IND-LGA |
| actual departure time that disagrees with the delay | 2025-11-01 F9 1810 MIA-JFK |
| average speed of 2905 mph | 2025-11-10 NK 2447 FLL-EWR |

The other files hold real lines of the sources of the reference tables, without changes:

| File | Source | Rows |
|---|---|---|
| `master_coordinate_sample.csv` | BTS Master Coordinate | All the rows of four airports: PHX, HNL, DFW and PBI, which is now DJT |
| `airportsdata_sample.csv` | airportsdata v20261229 | The same four airports |
| `carrier_decode_sample.csv` | BTS Carrier Decode | All the rows of American, Hawaiian and Southwest |
