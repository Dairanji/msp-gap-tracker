-- =====================================================================
-- MSP GAP TRACKER
-- Question: where and when do Indian mandi prices fall below the
--           government Minimum Support Price (MSP)?
-- Data    : Agmarknet daily mandi prices 2021-2025 (Kaggle), all states
-- Crops   : Paddy (Common), Wheat, Maize, Mustard
-- Tool    : MySQL 8
-- Note    : Run once, top to bottom, on a fresh database.
-- =====================================================================


-- =====================================================================
-- 1. LOAD THE RAW DATA
-- =====================================================================

-- Create the database.
CREATE DATABASE IF NOT EXISTS mandi_db;
USE mandi_db;

-- Allow loading files from my computer (the Workbench connection also needs OPT_LOCAL_INFILE=1).
SET GLOBAL local_infile = 1;

-- Staging table: every column is text, so nothing fails while loading.
CREATE TABLE stg_prices (
  state VARCHAR(100), district VARCHAR(100), market VARCHAR(150),
  commodity VARCHAR(150), variety VARCHAR(150), grade VARCHAR(50),
  arrival_date VARCHAR(20),
  min_price VARCHAR(20), max_price VARCHAR(20), modal_price VARCHAR(20),
  commodity_code VARCHAR(20)
);

-- Load one CSV per year into the same staging table (IGNORE 1 LINES skips the header row).
LOAD DATA LOCAL INFILE 'G:/Projects/Analysis Projects/Project_mandi_db/2021.csv'
INTO TABLE stg_prices
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES;

LOAD DATA LOCAL INFILE 'G:/Projects/Analysis Projects/Project_mandi_db/2022.csv'
INTO TABLE stg_prices
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES;

LOAD DATA LOCAL INFILE 'G:/Projects/Analysis Projects/Project_mandi_db/2023.csv'
INTO TABLE stg_prices
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES;

LOAD DATA LOCAL INFILE 'G:/Projects/Analysis Projects/Project_mandi_db/2024.csv'
INTO TABLE stg_prices
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES;

LOAD DATA LOCAL INFILE 'G:/Projects/Analysis Projects/Project_mandi_db/2025.csv'
INTO TABLE stg_prices
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES;


-- =====================================================================
-- 2. KEEP THE 4 CROPS AND MAKE A WORKING COPY
-- =====================================================================

-- raw_prices = only our 4 crops (all states). Never edited after this.
CREATE TABLE raw_prices LIKE stg_prices;

INSERT INTO raw_prices
SELECT * FROM stg_prices
WHERE commodity LIKE 'Paddy%'
   OR commodity IN ('Wheat','Maize','Mustard');

-- clean_prices = the copy where all cleaning happens.
CREATE TABLE clean_prices LIKE raw_prices;

INSERT INTO clean_prices
SELECT * FROM raw_prices;

-- Check: no rows lost between the tables (stg_four_crops = raw_rows = clean_rows).
SELECT
  (SELECT COUNT(*) FROM stg_prices) AS stg_all_rows,
  (SELECT COUNT(*) FROM stg_prices
    WHERE commodity LIKE 'Paddy%'
       OR commodity IN ('Wheat','Maize','Mustard')) AS stg_four_crops,
  (SELECT COUNT(*) FROM raw_prices) AS raw_rows,
  (SELECT COUNT(*) FROM clean_prices) AS clean_rows;


-- =====================================================================
-- 3. CLEANING (on clean_prices)
-- =====================================================================

-- 3.1 Check: are all dates in one format (YYYY-MM-DD)? Needed before converting to DATE.
SELECT
  SUM(arrival_date REGEXP '^[0-9]{4}-[0-9]{2}-[0-9]{2}$') AS ymd_format,
  SUM(arrival_date REGEXP '^[0-9]{2}-[0-9]{2}-[0-9]{4}$') AS dmy_dash,
  SUM(arrival_date REGEXP '^[0-9]{2}/[0-9]{2}/[0-9]{4}$') AS dmy_slash,
  COUNT(*) AS total_rows
FROM clean_prices;

-- 3.2 Check: the last column carries a hidden line-break character (\r) from the CSV files.
SELECT SUM(commodity_code LIKE '%\r') AS rows_with_cr
FROM clean_prices;

-- Fix: remove the hidden character.
SET SQL_SAFE_UPDATES = 0;

UPDATE clean_prices
SET commodity_code = TRIM(TRAILING '\r' FROM commodity_code);

SET SQL_SAFE_UPDATES = 1;

-- 3.3 Check: prices that are not plain numbers with up to 2 decimals (these get rounded in 3.4).
SELECT state, market, commodity, arrival_date, min_price, max_price, modal_price
FROM clean_prices
WHERE min_price   NOT REGEXP '^[0-9]+([.][0-9]{1,2})?$'
   OR max_price   NOT REGEXP '^[0-9]+([.][0-9]{1,2})?$'
   OR modal_price NOT REGEXP '^[0-9]+([.][0-9]{1,2})?$'
LIMIT 200;

-- 3.4 Convert text columns to proper data types (date and decimal).
ALTER TABLE clean_prices
  MODIFY arrival_date DATE,
  MODIFY min_price    DECIMAL(12,2),
  MODIFY max_price    DECIMAL(12,2),
  MODIFY modal_price  DECIMAL(12,2);

-- 3.5 Check: data should run only from 2021 to 2025.
SELECT MIN(arrival_date) AS first_date,
       MAX(arrival_date) AS last_date,
       COUNT(*)          AS total_rows
FROM clean_prices;

-- 3.6 Check: how many rows have suspicious prices?
SELECT
  SUM(min_price <= 0 OR max_price <= 0)               AS zero_prices,
  SUM(min_price > max_price)                          AS min_above_max,
  SUM(modal_price < min_price OR modal_price > max_price) AS modal_outside,
  SUM(modal_price < 500)                              AS very_low,
  SUM(modal_price > 10000)                            AS very_high,
  SUM(modal_price = 0)                                AS zero_modal
FROM clean_prices;

-- Label every row with a price-quality flag (rows are kept, only labelled).
ALTER TABLE clean_prices
ADD COLUMN price_flag VARCHAR(20);

SET SQL_SAFE_UPDATES = 0;

UPDATE clean_prices
SET price_flag = CASE
  WHEN modal_price = 0                               THEN 'Invalid_Modal'
  WHEN modal_price < 500                             THEN 'Suspect_Low'
  WHEN modal_price > 10000                           THEN 'Suspect_High'
  WHEN min_price <= 0 OR max_price <= 0              THEN 'Zero_Min_Max'
  WHEN min_price > max_price                         THEN 'Min_Above_Max'
  WHEN modal_price < min_price OR modal_price > max_price THEN 'Modal_Outside'
  ELSE 'Ok'
END;

SET SQL_SAFE_UPDATES = 1;

-- Check: share of each flag.
SELECT price_flag,
       COUNT(*) AS cnt,
       ROUND(COUNT(*) * 100.0 / SUM(COUNT(*)) OVER (), 2) AS pct
FROM clean_prices
GROUP BY price_flag
ORDER BY cnt DESC;

-- 3.7 Standardise crop names (Paddy has many commodity names, Basmati kept apart).
ALTER TABLE clean_prices
ADD COLUMN crop VARCHAR(30);

SET SQL_SAFE_UPDATES = 0;

UPDATE clean_prices
SET crop = CASE
  WHEN commodity LIKE 'Paddy%Basmati%' THEN 'Paddy Basmati'
  WHEN commodity LIKE 'Paddy%'         THEN 'Paddy Common'
  ELSE commodity
END;

SET SQL_SAFE_UPDATES = 1;

-- Check: every commodity name maps to the right crop.
SELECT crop, commodity, COUNT(*) AS cnt
FROM clean_prices
GROUP BY crop, commodity
ORDER BY crop, commodity;

-- 3.8 Check: state names (Uttarakhand appears with two spellings).
SELECT state, COUNT(*) AS cnt
FROM clean_prices
GROUP BY state
ORDER BY state;

-- Fix: merge the two spellings.
SET SQL_SAFE_UPDATES = 0;

UPDATE clean_prices
SET state = 'Uttarakhand'
WHERE state = 'Uttrakhand';

SET SQL_SAFE_UPDATES = 1;

-- 3.9 Check: duplicates = same mandi, crop, variety, grade and date appearing more than once.
SELECT
  COUNT(*)         AS duplicate_groups,
  SUM(cnt - 1)     AS extra_rows
FROM (
  SELECT COUNT(*) AS cnt
  FROM clean_prices
  GROUP BY state, district, market, crop, variety, grade, arrival_date
  HAVING COUNT(*) > 1
) AS duplicates;

-- Check: how many of those are exact copies (same prices too)?
SELECT
  COUNT(*)         AS exact_groups,
  SUM(cnt - 1)     AS exact_extra_rows
FROM (
  SELECT COUNT(*) AS cnt
  FROM clean_prices
  GROUP BY state, district, market, commodity, crop, variety, grade,
           arrival_date, min_price, max_price, modal_price
  HAVING COUNT(*) > 1
) AS d;

-- Fix: copy only unique rows into a new table, then swap names (old table kept as a backup).
CREATE TABLE clean_dedup LIKE clean_prices;

INSERT INTO clean_dedup
SELECT DISTINCT * FROM clean_prices;

SELECT COUNT(*) AS rows_after_dedup FROM clean_dedup;

RENAME TABLE clean_prices TO clean_prices_before_dedup,
             clean_dedup  TO clean_prices;

-- Check: the rows still sharing a key have different prices, so they are real separate quotes and are kept.
SELECT c.*
FROM clean_prices c
JOIN (
  SELECT state, district, market, crop, variety, grade, arrival_date
  FROM clean_prices
  GROUP BY state, district, market, crop, variety, grade, arrival_date
  HAVING COUNT(*) > 1
) d
  ON  c.state = d.state AND c.district = d.district
  AND c.market = d.market AND c.crop = d.crop
  AND c.variety = d.variety AND c.grade = d.grade
  AND c.arrival_date = d.arrival_date;


-- =====================================================================
-- 4. MSP REFERENCE TABLE (government prices, Rs per quintal)
-- =====================================================================
-- Source: Cabinet approvals published by PIB (Press Information Bureau), one announcement per season.
--   Kharif 2025-26 (Paddy, Maize): https://pib.gov.in/PressReleasePage.aspx?PRID=2131983
--   Rabi 2025-26 (Wheat, Mustard): https://pib.gov.in/PressReleasePage.aspx?PRID=2065309
--   Earlier seasons: the matching PIB Cabinet announcement of each year.
-- Wheat and Mustard season = Apr-Mar. Paddy and Maize season = Oct-Sep (simplified).
-- 2020-21 is included because Jan-Mar 2021 (Wheat, Mustard) and Jan-Sep 2021 (Paddy, Maize) belong to it.
-- Paddy MSP is for Common grade. Basmati has no MSP.
CREATE TABLE msp (
  crop       VARCHAR(30),
  season     VARCHAR(10),
  start_date DATE,
  end_date   DATE,
  msp_price  DECIMAL(12,2)
);

INSERT INTO msp VALUES
('Wheat','2020-21','2020-04-01','2021-03-31',1925),
('Wheat','2021-22','2021-04-01','2022-03-31',1975),
('Wheat','2022-23','2022-04-01','2023-03-31',2015),
('Wheat','2023-24','2023-04-01','2024-03-31',2125),
('Wheat','2024-25','2024-04-01','2025-03-31',2275),
('Wheat','2025-26','2025-04-01','2026-03-31',2425),
('Mustard','2020-21','2020-04-01','2021-03-31',4425),
('Mustard','2021-22','2021-04-01','2022-03-31',4650),
('Mustard','2022-23','2022-04-01','2023-03-31',5050),
('Mustard','2023-24','2023-04-01','2024-03-31',5450),
('Mustard','2024-25','2024-04-01','2025-03-31',5650),
('Mustard','2025-26','2025-04-01','2026-03-31',5950),
('Paddy Common','2020-21','2020-10-01','2021-09-30',1868),
('Paddy Common','2021-22','2021-10-01','2022-09-30',1940),
('Paddy Common','2022-23','2022-10-01','2023-09-30',2040),
('Paddy Common','2023-24','2023-10-01','2024-09-30',2183),
('Paddy Common','2024-25','2024-10-01','2025-09-30',2300),
('Paddy Common','2025-26','2025-10-01','2026-09-30',2369),
('Maize','2020-21','2020-10-01','2021-09-30',1850),
('Maize','2021-22','2021-10-01','2022-09-30',1870),
('Maize','2022-23','2022-10-01','2023-09-30',1962),
('Maize','2023-24','2023-10-01','2024-09-30',2090),
('Maize','2024-25','2024-10-01','2025-09-30',2225),
('Maize','2025-26','2025-10-01','2026-09-30',2400);

-- Check: does every price row find an MSP? Paddy Basmati shows as no_msp (it has none) and is left out below.
SELECT c.crop,
       COUNT(*)                  AS total_rows,
       SUM(m.msp_price IS NULL)  AS no_msp
FROM clean_prices c
LEFT JOIN msp m
  ON  c.crop = m.crop
  AND c.arrival_date BETWEEN m.start_date AND m.end_date
GROUP BY c.crop;


-- =====================================================================
-- 5. ANALYSIS VIEWS (what Power BI reads)
-- =====================================================================

-- Check: does grade change the answer? (MSP applies to FAQ = Fair Average Quality grade.)
SELECT c.grade,
       COUNT(*) AS records,
       ROUND(AVG(c.modal_price < m.msp_price) * 100, 1) AS below_msp_pct
FROM clean_prices c
JOIN msp m
  ON  c.crop = m.crop
  AND c.arrival_date BETWEEN m.start_date AND m.end_date
WHERE c.price_flag NOT IN ('Invalid_Modal','Suspect_Low','Suspect_High')
GROUP BY c.grade
ORDER BY records DESC;

-- View 1: every price record next to its MSP.
--   price_gap = mandi price minus MSP (negative = below MSP).
--   Only FAQ grade is kept, and impossible prices (zero, under Rs 500, over Rs 10,000) are dropped.
CREATE OR REPLACE VIEW v_price_msp AS
SELECT c.state, c.district, c.market, c.crop, c.variety, c.grade,
       c.arrival_date, c.modal_price, c.price_flag,
       m.season, m.msp_price,
       c.modal_price - m.msp_price AS price_gap,
       c.modal_price < m.msp_price AS below_msp
FROM clean_prices c
JOIN msp m
  ON  c.crop = m.crop
  AND c.arrival_date BETWEEN m.start_date AND m.end_date
WHERE c.price_flag NOT IN ('Invalid_Modal','Suspect_Low','Suspect_High')
  AND c.grade = 'FAQ';

-- View 2: one row per mandi and crop (2024-2025) with a Priority Score.
--   below_msp_pct  = how often the price is below MSP (frequency)
--   avg_depth_pct  = how far below MSP, as % of MSP, when it is below (depth)
--   priority_score = frequency x depth in one number (higher = needs attention first)
--   evidence_status = 'Current' if the mandi reported in Oct-Dec 2025 and has 30+ records in 2025, else 'Outdated'
--   Mandis with under 100 records are left out. 'Davgadbaria (Piplod)' is left out (see check 7.4).
CREATE OR REPLACE VIEW v_mandi_priority AS
SELECT state, district, market, crop,
  COUNT(*) AS total_records,
  ROUND(AVG(below_msp) * 100, 1) AS below_msp_pct,
  ROUND(AVG(CASE WHEN below_msp = 1 THEN -price_gap / msp_price END) * 100, 1) AS avg_depth_pct,
  ROUND(AVG(GREATEST(-price_gap, 0) / msp_price) * 100, 2) AS priority_score,
  MAX(arrival_date) AS last_record_date,
  SUM(YEAR(arrival_date) = 2025) AS records_2025,
  CASE WHEN MAX(arrival_date) >= '2025-10-01'
        AND SUM(YEAR(arrival_date) = 2025) >= 30
       THEN 'Current' ELSE 'Outdated' END AS evidence_status
FROM v_price_msp
WHERE arrival_date >= '2024-01-01'
  AND market <> 'Davgadbaria (Piplod)'
GROUP BY state, district, market, crop
HAVING COUNT(*) >= 100;


-- =====================================================================
-- 6. ANALYSIS
-- =====================================================================

-- Q1. Overall, how often is the mandi price below MSP?
SELECT COUNT(*) AS records,
       ROUND(AVG(below_msp) * 100, 1) AS below_msp_pct
FROM v_price_msp;

-- Q2. Which crops sell below MSP most often, and how deep is the shortfall?
--     Shortfall in Rs is not comparable across crops (prices differ), so % of MSP is also shown.
SELECT crop,
       COUNT(*)                                   AS total_records,
       SUM(below_msp)                             AS below_msp_records,
       ROUND(AVG(below_msp) * 100, 1)             AS below_msp_pct,
       ROUND(AVG(CASE WHEN below_msp = 1 THEN price_gap END), 0)              AS avg_shortfall_rs,
       ROUND(AVG(CASE WHEN below_msp = 1 THEN -price_gap / msp_price END) * 100, 1) AS avg_shortfall_pct_of_msp
FROM v_price_msp
GROUP BY crop
ORDER BY below_msp_pct DESC;

-- Q3. Is it getting better or worse? Below-MSP share by year and crop.
SELECT YEAR(arrival_date) AS yr,
       crop,
       COUNT(*)                                   AS total_records,
       ROUND(AVG(below_msp) * 100, 1)             AS below_msp_pct,
       ROUND(AVG(CASE WHEN below_msp = 1 THEN price_gap END), 0)              AS avg_shortfall_rs,
       ROUND(AVG(CASE WHEN below_msp = 1 THEN -price_gap / msp_price END) * 100, 1) AS avg_shortfall_pct_of_msp
FROM v_price_msp
GROUP BY YEAR(arrival_date), crop
ORDER BY crop, yr;

-- Q4. Which states are worst for each crop? Top 5 per crop (states with 1,000+ records only).
WITH state_stats AS (
  SELECT crop,
         state,
         COUNT(*)                         AS total_records,
         ROUND(AVG(below_msp) * 100, 1)   AS below_msp_pct,
         ROUND(AVG(CASE WHEN below_msp = 1 THEN price_gap END), 0) AS avg_shortfall_rs,
         RANK() OVER (PARTITION BY crop ORDER BY AVG(below_msp) DESC) AS state_rank
  FROM v_price_msp
  GROUP BY crop, state
  HAVING COUNT(*) >= 1000
)
SELECT *
FROM state_stats
WHERE state_rank <= 5
ORDER BY crop, state_rank;

-- Q5. Which months are riskiest? Below-MSP share by calendar month (1 = Jan) and crop.
SELECT MONTH(arrival_date) AS month_no,
       ROUND(AVG(CASE WHEN crop = 'Maize'        THEN below_msp END) * 100, 1) AS maize,
       ROUND(AVG(CASE WHEN crop = 'Paddy Common' THEN below_msp END) * 100, 1) AS paddy,
       ROUND(AVG(CASE WHEN crop = 'Mustard'      THEN below_msp END) * 100, 1) AS mustard,
       ROUND(AVG(CASE WHEN crop = 'Wheat'        THEN below_msp END) * 100, 1) AS wheat
FROM v_price_msp
GROUP BY MONTH(arrival_date)
ORDER BY month_no;

-- Q6. Which mandis need action first?
-- How many mandi-crop rows have current vs outdated data?
SELECT evidence_status, COUNT(*) AS rows_n
FROM v_mandi_priority
GROUP BY evidence_status;

-- Top 10 mandis with current data, highest priority score first.
SELECT state, market, crop, priority_score, below_msp_pct, avg_depth_pct,
       last_record_date, records_2025
FROM v_mandi_priority
WHERE evidence_status = 'Current'
ORDER BY priority_score DESC
LIMIT 10;


-- =====================================================================
-- 7. DATA LIMITATION CHECKS (why some choices were made)
-- =====================================================================

-- 7.1 Records, mandis and states per year (FAQ records). Coverage is not equal every year.
SELECT YEAR(arrival_date)          AS yr,
       COUNT(*)                    AS records,
       COUNT(DISTINCT market)      AS markets,
       COUNT(DISTINCT state)       AS states
FROM v_price_msp
GROUP BY YEAR(arrival_date)
ORDER BY yr;

-- 7.2 Which states reported far fewer FAQ records in 2025 than in 2024?
SELECT state,
       SUM(YEAR(arrival_date) = 2024) AS y2024,
       SUM(YEAR(arrival_date) = 2025) AS y2025,
       SUM(YEAR(arrival_date) = 2025) - SUM(YEAR(arrival_date) = 2024) AS change_value
FROM v_price_msp
GROUP BY state
ORDER BY change_value;

-- 7.3 Tamil Nadu: from mid-2024 its records are labelled 'Local' instead of 'FAQ',
--     so a FAQ-only analysis loses Tamil Nadu after June 2024.
SELECT YEAR(arrival_date) AS yr,
       grade,
       COUNT(*)           AS records,
       MAX(arrival_date)  AS last_date
FROM clean_prices
WHERE state = 'Tamil Nadu'
  AND YEAR(arrival_date) >= 2024
GROUP BY YEAR(arrival_date), grade
ORDER BY yr, records DESC;

-- 7.4 Double reporting: the same price, same day, same grade in two spellings of one Dahod mandi.
--     A high count means one mandi was reported twice, so 'Davgadbaria (Piplod)' is excluded in View 2.
SELECT COUNT(*) AS same_day_same_price
FROM v_price_msp a
JOIN v_price_msp b
  ON  a.arrival_date = b.arrival_date
  AND a.crop         = b.crop
  AND a.grade        = b.grade
  AND a.modal_price  = b.modal_price
WHERE a.market = 'Davgadbaria (Piplod)'
  AND b.market = 'Devgadhbaria';

-- 7.5 Why the dashboard shows only states with 10,000+ records:
--     small states have too few records for a fair share. Example: Pondicherry has only 2,987 records
--     from 3 mandis, Tripura 1,681 records, so their % would swing on a few mandis.
SELECT state,
       COUNT(*)                       AS records,
       COUNT(DISTINCT market)         AS mandis,
       ROUND(AVG(below_msp) * 100, 1) AS below_msp_pct
FROM v_price_msp
GROUP BY state
HAVING COUNT(*) >= 1000
ORDER BY below_msp_pct DESC
LIMIT 10;

-- 7.6 Why Wheat never appears in the Top 50 mandis:
--     the best Wheat priority score is far lower than the best Paddy score (about 9 vs 27).
SELECT crop,
       MAX(priority_score) AS best_priority_score
FROM v_mandi_priority
WHERE evidence_status = 'Current'
GROUP BY crop
ORDER BY best_priority_score DESC;
