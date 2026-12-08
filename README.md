# MSP Gap Tracker: Where Do Mandi Prices Fall Below MSP?

**Problem:** The government sets a Minimum Support Price (MSP) for crops, but farmers often sell in mandis (wholesale markets) at lower prices. Which crops, states, months and mandis are affected most, and where should attention go first?

**Solution:** I cleaned 5 years of raw Agmarknet mandi prices in MySQL, compared every price with the MSP of its season, and built a 3-page Power BI dashboard that ranks crops, states and mandis.

**Tools:** MySQL 8 (cleaning, views, window functions) · Power BI (DAX, what-if parameter)

## Data

| Item | Detail |
|---|---|
| Prices | Agmarknet daily mandi prices, 2021-2025, all states ([Kaggle dataset link](https://www.kaggle.com/datasets/khandelwalmanas/daily-commodity-prices-india)) |
| Crops | Paddy (Common), Wheat, Maize, Mustard |
| MSP | Cabinet announcements via PIB: [Kharif 2025-26](https://pib.gov.in/PressReleasePage.aspx?PRID=2131983) (Paddy, Maize), [Rabi 2025-26](https://pib.gov.in/PressReleasePage.aspx?PRID=2065309) (Wheat, Mustard); earlier seasons from each year's PIB announcement |
| Used | 1,942,867 FAQ-grade price records after cleaning |

## Key Findings

- **33.5%** of all records sold below MSP.
- **Maize (47.9%) and Paddy (45.0%)** fall below MSP most often. Paddy is the deepest: on average 16.1% of MSP (about ₹324/quintal). Mustard 30.0%, Wheat 22.8%.
- **Timing:** Maize is worst in Oct-Nov (65%, 56%), Paddy in Mar-Jun (about 52%), Mustard in Apr-May (about 42%). Wheat has no clear peak. (5-year calendar-month averages; the data shows when, not why.)
- **States (10,000+ records):** Chhattisgarh 75.8% and Tamil Nadu 62.9% are highest, then Madhya Pradesh 37.3% and Gujarat 33.2%.
- **Priority mandis (current data only):** Zalod (Gujarat) ranks first, Balaghat (MP) second; 7 of the top 10 are in Madhya Pradesh.
- **What-if:** a 5% price lift would cut below-MSP records from 33.5% to 24.4% (about 178K records). This is a simulation, not a forecast.

## Dashboard

**1. Overview: where are crops selling below MSP?**
![Overview](images/01_msp_gap_overview.png)

**2. States and mandis: who needs action first?**
![States and mandis](images/02_states_and_markets.png)

**3. Action plan: what should be done first?**
![Action plan](images/03_action_plan.png)

Full PDF: [dashboard/MSP_Gap_Tracker_Dashboard.pdf](dashboard/MSP_Gap_Tracker_Dashboard.pdf)

## How It Was Built

1. **Load:** 5 yearly CSVs into a text-only staging table, then only the 4 crops into `raw_prices` (never edited).
2. **Clean (`clean_prices`):** fixed hidden line-break characters, converted text to DATE/DECIMAL, merged Uttarakhand spellings, standardised crop names, flagged impossible prices, removed exact duplicate rows.
3. **MSP table:** season-wise MSP joined to each record by crop and date.
4. **Views:** `v_price_msp` (price vs MSP per record) and `v_mandi_priority` (one row per mandi and crop).
5. **Priority Score:** average of (shortfall / MSP) x 100, so it combines how often and how deep a mandi falls below MSP.
6. **Power BI:** Import mode from MySQL; DAX measures, a Rank column, and a what-if parameter for the price lift.

## Key Decisions

- **FAQ grade only**, because MSP applies to Fair Average Quality produce.
- **Impossible prices removed** (zero, under ₹500, over ₹10,000).
- **Priority ranking uses 2024-2025 data**, mandis with 100+ records, and only mandis still reporting in Oct-Dec 2025 (30+ records in 2025) are marked "Current".
- **Davgadbaria (Piplod) excluded** from the ranking: it repeats prices of Devgadhbaria on the same days (likely double reporting).

## Limitations

- Coverage differs by year, so year-to-year trends should be read with care.
- Tamil Nadu records after June 2024 are labelled "Local" instead of FAQ, so the Tamil Nadu share rests mostly on data up to mid-2024.
- Chhattisgarh's FAQ records dropped sharply in 2025; the cause is not verified.
- The data has no arrival quantities, so no rupee totals are calculated.
- Season windows are simplified (Wheat, Mustard: Apr-Mar; Paddy, Maize: Oct-Sep).
- Paddy Basmati is excluded (it has no MSP).
- Below-MSP prices are shown, not their causes.

## Files

```
msp-gap-tracker/
  README.md
  sql/mandi_msp_analysis.sql
  dashboard/MSP_Gap_Tracker_Dashboard.pdf
  images/01_msp_gap_overview.png
  images/02_states_and_markets.png
  images/03_action_plan.png
```

## Author

Shayantan Mitra · [LinkedIn](https://www.linkedin.com/in/shayantanmitra96) · [GitHub](https://github.com/Dairanji)
