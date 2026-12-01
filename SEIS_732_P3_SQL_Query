--Creates the Serving view answering your primary question from P1
CREATE SCHEMA IF NOT EXISTS `hinsoukpo-project1.healthcare_serving`;
CREATE OR REPLACE VIEW `hinsoukpo-project1.healthcare_serving.vw_readmission_drivers` AS
SELECT
  readmitted,
  COUNT(encounter_id) AS encounter_count,
  ROUND(AVG(time_in_hospital_days), 2) AS avg_stay_duration,
  ROUND(AVG(num_medications), 2) AS avg_medications
FROM `hinsoukpo-project1.healthcare_curated.fact_encounter`
WHERE readmitted IS NOT NULL
GROUP BY readmitted
ORDER BY readmitted;

-- Expected values directly from Raw
SELECT
  NULLIF(readmitted, '?') AS readmitted_flag,
  COUNT(encounter_id) AS expected_encounter_count,
  ROUND(AVG(CAST(time_in_hospital AS INT64)), 2) AS expected_avg_stay_duration
FROM `hinsoukpo-project1.healthcare_raw.diabetic_data`
WHERE NULLIF(readmitted, '?') = '<30'
GROUP BY 1;

-- Observed values from Serving
-- Observed values from Serving
SELECT
  readmitted,
  encounter_count AS observed_encounter_count,
  avg_stay_duration AS observed_avg_stay_duration
FROM `hinsoukpo-project1.healthcare_serving.vw_readmission_drivers`
WHERE readmitted = '<30';

-- Step A: Create a test copy of the Raw input table
CREATE OR REPLACE TABLE `hinsoukpo-project1.healthcare_raw.diabetic_data_test` AS
SELECT * FROM `hinsoukpo-project1.healthcare_raw.diabetic_data`;

-- Step B: Pick one '<30' encounter and note its encounter_id and time_in_hospital
SELECT encounter_id, time_in_hospital, readmitted
FROM `hinsoukpo-project1.healthcare_raw.diabetic_data_test`
WHERE readmitted = '<30'
LIMIT 1;

-- Step C: Update time_in_hospital for that single row (replace 123456 with your encounter_id)
UPDATE `hinsoukpo-project1.healthcare_raw.diabetic_data_test`
SET time_in_hospital = 500
WHERE encounter_id = 123456;

-- Step D: Point Curated at the test table and rerun
CREATE OR REPLACE TABLE `hinsoukpo-project1.healthcare_curated.fact_encounter` AS
SELECT
  encounter_id,
  patient_nbr,
  CAST(time_in_hospital AS INT64) AS time_in_hospital_days,
  CAST(num_medications AS INT64) AS num_medications,
  NULLIF(readmitted, '?') AS readmitted_flag
FROM `hinsoukpo-project1.healthcare_raw.diabetic_data_test`;

-- Step E: Check Curated and Serving AFTER update
SELECT encounter_id, time_in_hospital_days
FROM `hinsoukpo-project1.healthcare_curated.fact_encounter`
WHERE encounter_id = 123456;

CREATE OR REPLACE TABLE `hinsoukpo-project1.healthcare_curated.fact_encounter` AS
SELECT
  encounter_id,
  patient_nbr,
  CAST(time_in_hospital AS INT64) AS time_in_hospital_days,
  CAST(num_medications AS INT64) AS num_medications,
  NULLIF(readmitted, '?') AS readmitted
FROM `hinsoukpo-project1.healthcare_raw.diabetic_data_test`;

SELECT *
FROM `hinsoukpo-project1.healthcare_serving.vw_readmission_drivers`
WHERE readmitted = '<30';

-- Step F: Restore original value in the test table (replace 5 and 123456 with your values from Step B)
UPDATE `hinsoukpo-project1.healthcare_raw.diabetic_data_test`
SET time_in_hospital = 5
WHERE encounter_id = 123456;

-- Step G: Rerun Curated pointing back to your production Raw table and verify Serving matches original
CREATE OR REPLACE TABLE `hinsoukpo-project1.healthcare_curated.fact_encounter` AS
SELECT
  encounter_id,
  patient_nbr,
  CAST(time_in_hospital AS INT64) AS time_in_hospital_days,
  CAST(num_medications AS INT64) AS num_medications,
  NULLIF(readmitted, '?') AS readmitted
FROM `hinsoukpo-project1.healthcare_raw.diabetic_data`;

SELECT *
FROM `hinsoukpo-project1.healthcare_serving.vw_readmission_drivers`
WHERE readmitted = '<30';
