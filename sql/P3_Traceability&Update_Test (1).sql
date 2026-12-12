-- ============================================================================
-- File: sql/05_p3_change_trace.sql
-- Purpose: Reproducible single-value change trace and restoration test
-- Target Row: encounter_id = 28434240 (readmitted = '<30', original time_in_hospital = 7)
-- ============================================================================

-- ----------------------------------------------------------------------------
-- STEP 1: Create an isolated test copy of Raw
-- ----------------------------------------------------------------------------
CREATE OR REPLACE TABLE `hinsoukpo-project1.healthcare_raw.diabetic_data_test` AS
SELECT *
FROM `hinsoukpo-project1.healthcare_raw.diabetic_data`;

-- Verify the exact starting value in the test copy (Expected: time_in_hospital = 7, readmitted = '<30')
SELECT
  encounter_id,
  time_in_hospital,
  readmitted
FROM `hinsoukpo-project1.healthcare_raw.diabetic_data_test`
WHERE encounter_id = 28434240;


-- ----------------------------------------------------------------------------
-- STEP 2: Point Curated to the test copy and record BEFORE baseline
-- ----------------------------------------------------------------------------
CREATE OR REPLACE TABLE `hinsoukpo-project1.healthcare_curated.fact_encounter` AS
SELECT
  encounter_id,
  patient_nbr,
  CAST(time_in_hospital AS INT64) AS time_in_hospital_days,
  CAST(num_medications AS INT64) AS num_medications,
  NULLIF(readmitted, '?') AS readmitted
FROM `hinsoukpo-project1.healthcare_raw.diabetic_data_test`;

-- Check Curated BEFORE update (Expected: time_in_hospital_days = 7)
SELECT
  encounter_id,
  time_in_hospital_days,
  readmitted
FROM `hinsoukpo-project1.healthcare_curated.fact_encounter`
WHERE encounter_id = 28434240;

-- Check Serving BEFORE update (Expected for '<30': encounter_count = 11352, avg_stay_duration = 4.77, avg_medications = 16.9)
SELECT *
FROM `hinsoukpo-project1.healthcare_serving.vw_readmission_drivers`
ORDER BY readmitted;


-- ----------------------------------------------------------------------------
-- STEP 3: Apply the single-value change in the test copy (7 -> 500)
-- ----------------------------------------------------------------------------
UPDATE `hinsoukpo-project1.healthcare_raw.diabetic_data_test`
SET time_in_hospital = 500
WHERE encounter_id = 28434240;


-- ----------------------------------------------------------------------------
-- STEP 4: Rebuild Curated from the modified test copy and verify AFTER change
-- ----------------------------------------------------------------------------
CREATE OR REPLACE TABLE `hinsoukpo-project1.healthcare_curated.fact_encounter` AS
SELECT
  encounter_id,
  patient_nbr,
  CAST(time_in_hospital AS INT64) AS time_in_hospital_days,
  CAST(num_medications AS INT64) AS num_medications,
  NULLIF(readmitted, '?') AS readmitted
FROM `hinsoukpo-project1.healthcare_raw.diabetic_data_test`;

-- Check Curated AFTER update (Expected: time_in_hospital_days = 500)
SELECT
  encounter_id,
  time_in_hospital_days,
  readmitted
FROM `hinsoukpo-project1.healthcare_curated.fact_encounter`
WHERE encounter_id = 28434240;

-- Check Serving AFTER update (Expected for '<30': avg_stay_duration shifts from 4.77 to 4.81)
SELECT *
FROM `hinsoukpo-project1.healthcare_serving.vw_readmission_drivers`
ORDER BY readmitted;


-- ----------------------------------------------------------------------------
-- STEP 5: Restore the original value in the test copy (500 -> 7)
-- ----------------------------------------------------------------------------
UPDATE `hinsoukpo-project1.healthcare_raw.diabetic_data_test`
SET time_in_hospital = 7
WHERE encounter_id = 28434240;


-- ----------------------------------------------------------------------------
-- STEP 6: Rebuild Curated from the RESTORED test copy and verify restoration
-- (Proves diabetic_data_test itself was restored, independent of production Raw)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE TABLE `hinsoukpo-project1.healthcare_curated.fact_encounter` AS
SELECT
  encounter_id,
  patient_nbr,
  CAST(time_in_hospital AS INT64) AS time_in_hospital_days,
  CAST(num_medications AS INT64) AS num_medications,
  NULLIF(readmitted, '?') AS readmitted
FROM `hinsoukpo-project1.healthcare_raw.diabetic_data_test`;

-- Check Curated AFTER restore (Expected: time_in_hospital_days = 7)
SELECT
  encounter_id,
  time_in_hospital_days,
  readmitted
FROM `hinsoukpo-project1.healthcare_curated.fact_encounter`
WHERE encounter_id = 28434240;

-- Check Serving AFTER restore (Expected for '<30': encounter_count = 11352, avg_stay_duration = 4.77, avg_medications = 16.9)
SELECT *
FROM `hinsoukpo-project1.healthcare_serving.vw_readmission_drivers`
ORDER BY readmitted;


-- ----------------------------------------------------------------------------
-- STEP 7: Cleanup — Repoint Curated back to production Raw and drop test table
-- ----------------------------------------------------------------------------
CREATE OR REPLACE TABLE `hinsoukpo-project1.healthcare_curated.fact_encounter` AS
SELECT
  encounter_id,
  patient_nbr,
  CAST(time_in_hospital AS INT64) AS time_in_hospital_days,
  CAST(num_medications AS INT64) AS num_medications,
  NULLIF(readmitted, '?') AS readmitted
FROM `hinsoukpo-project1.healthcare_raw.diabetic_data`;

DROP TABLE IF EXISTS `hinsoukpo-project1.healthcare_raw.diabetic_data_test`;