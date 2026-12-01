-- P2 Ingestion: Source Table (Diabetics_Data) -> Raw Layer (healthcare_raw)
-- Processing Location: US
CREATE SCHEMA IF NOT EXISTS `hinsoukpo-project1.healthcare_raw`
OPTIONS (location = 'US');

CREATE OR REPLACE TABLE `hinsoukpo-project1.healthcare_raw.diabetic_data` AS
SELECT *
FROM `hinsoukpo-project1.Diabetics_Data.diabetic_data`;

-- Verification: Confirm Raw row count and encounter_id uniqueness
SELECT
  COUNT(*) AS raw_row_count,
  COUNT(DISTINCT encounter_id) AS distinct_encounters,
  COUNTIF(encounter_id IS NULL) AS null_encounter_ids
FROM `hinsoukpo-project1.healthcare_raw.diabetic_data`;

-- ============================================================================
-- P2 Curation: Raw -> Curated Star Schema
-- Project: hinsoukpo-project1 | Processing Location: US
-- ============================================================================

CREATE SCHEMA IF NOT EXISTS `hinsoukpo-project1.healthcare_curated`
OPTIONS (location = 'US');

-- 1. Build dim_patient (Type 2 SCD structure; sequesters restricted patient_nbr)
CREATE OR REPLACE TABLE `hinsoukpo-project1.healthcare_curated.dim_patient` AS
WITH patient_snapshots AS (
  SELECT
    CAST(patient_nbr AS INT64) AS patient_nbr,
    COALESCE(NULLIF(TRIM(CAST(race AS STRING)), '?'), 'Unknown') AS race,
    COALESCE(NULLIF(TRIM(CAST(gender AS STRING)), '?'), 'Unknown') AS gender,
    COALESCE(NULLIF(TRIM(CAST(age AS STRING)), '?'), 'Unknown') AS age_bracket,
    COALESCE(NULLIF(TRIM(CAST(weight AS STRING)), '?'), 'Unknown') AS weight_bracket,
    MIN(CAST(encounter_id AS INT64)) AS first_seen_encounter_id
  FROM `hinsoukpo-project1.healthcare_raw.diabetic_data`
  GROUP BY 1, 2, 3, 4, 5
)
SELECT
  TO_HEX(MD5(CONCAT(
    CAST(patient_nbr AS STRING), '|',
    race, '|',
    gender, '|',
    age_bracket, '|',
    weight_bracket
  ))) AS patient_key,
  patient_nbr,
  race,
  gender,
  age_bracket,
  weight_bracket,
  first_seen_encounter_id,
  CURRENT_TIMESTAMP() AS effective_from,
  CAST(NULL AS TIMESTAMP) AS effective_to,
  TRUE AS is_current
FROM patient_snapshots;

-- 2. Build dim_admission
CREATE OR REPLACE TABLE `hinsoukpo-project1.healthcare_curated.dim_admission` AS
WITH distinct_admissions AS (
  SELECT DISTINCT
    CAST(admission_type_id AS INT64) AS admission_type_id,
    CAST(discharge_disposition_id AS INT64) AS discharge_disposition_id,
    CAST(admission_source_id AS INT64) AS admission_source_id
  FROM `hinsoukpo-project1.healthcare_raw.diabetic_data`
)
SELECT
  TO_HEX(MD5(CONCAT(
    CAST(admission_type_id AS STRING), '|',
    CAST(discharge_disposition_id AS STRING), '|',
    CAST(admission_source_id AS STRING)
  ))) AS admission_key,
  admission_type_id,
  discharge_disposition_id,
  admission_source_id,
  -- Flag expired/hospice dispositions (cannot be readmitted)
  CASE
    WHEN discharge_disposition_id IN (11, 13, 14, 19, 20, 21) THEN FALSE
    ELSE TRUE
  END AS is_eligible_for_readmission
FROM distinct_admissions;

-- 3. Build fact_encounter (Grain: 1 row per encounter_id)
CREATE OR REPLACE TABLE `hinsoukpo-project1.healthcare_curated.fact_encounter` AS
SELECT
  CAST(r.encounter_id AS INT64) AS encounter_id,
  p.patient_key,
  a.admission_key,
  CAST(r.time_in_hospital AS INT64) AS time_in_hospital_days,
  CAST(r.num_medications AS INT64) AS num_medications,
  CAST(r.num_lab_procedures AS INT64) AS num_lab_procedures,
  CAST(r.num_procedures AS INT64) AS num_procedures,
  NULLIF(TRIM(CAST(r.max_glu_serum AS STRING)), 'None') AS max_glu_serum,
  NULLIF(TRIM(CAST(r.A1Cresult AS STRING)), 'None') AS a1c_result,
  CASE
    WHEN TRIM(CAST(r.change AS STRING)) = 'Ch' THEN TRUE
    WHEN TRIM(CAST(r.change AS STRING)) = 'No' THEN FALSE
    ELSE NULL
  END AS medication_changed,
  TRIM(CAST(r.readmitted AS STRING)) AS readmitted,
  a.is_eligible_for_readmission
FROM `hinsoukpo-project1.healthcare_raw.diabetic_data` r
LEFT JOIN `hinsoukpo-project1.healthcare_curated.dim_patient` p
  ON CAST(r.patient_nbr AS INT64) = p.patient_nbr
  AND COALESCE(NULLIF(TRIM(CAST(r.race AS STRING)), '?'), 'Unknown') = p.race
  AND COALESCE(NULLIF(TRIM(CAST(r.gender AS STRING)), '?'), 'Unknown') = p.gender
  AND COALESCE(NULLIF(TRIM(CAST(r.age AS STRING)), '?'), 'Unknown') = p.age_bracket
  AND COALESCE(NULLIF(TRIM(CAST(r.weight AS STRING)), '?'), 'Unknown') = p.weight_bracket
LEFT JOIN `hinsoukpo-project1.healthcare_curated.dim_admission` a
  ON CAST(r.admission_type_id AS INT64) = a.admission_type_id
  AND CAST(r.discharge_disposition_id AS INT64) = a.discharge_disposition_id
  AND CAST(r.admission_source_id AS INT64) = a.admission_source_id;

-- ============================================================================
-- P2 Acceptance Checks, Reconciliation, Field Trace & Advanced Investigation
-- ============================================================================

-- CHECK 1 (Grain & Referential Integrity):
-- Expected: fact_row_count = distinct_fact_encounters = Raw count;
--null_patient_keys = 0; orphan_fact_rows = 0.
SELECT
  COUNT(*) AS fact_row_count,
  COUNT(DISTINCT f.encounter_id) AS distinct_fact_encounters,
  COUNTIF(f.patient_key IS NULL) AS null_patient_keys,
  COUNTIF(p.patient_key IS NULL) AS orphan_fact_rows
FROM `hinsoukpo-project1.healthcare_curated.fact_encounter` f
LEFT JOIN `hinsoukpo-project1.healthcare_curated.dim_patient` p
  ON f.patient_key = p.patient_key;

-- CHECK 2 (Audience Result / Domain Constraint):
-- Expected: invalid_readmitted_rows = 0.
SELECT
  COUNT(*) AS total_rows,
  COUNTIF(readmitted NOT IN ('<30', '>30', 'NO') OR readmitted IS NULL) AS invalid_readmitted_rows
FROM `hinsoukpo-project1.healthcare_curated.fact_encounter`;

-- ROW COUNT RECONCILIATION (For Section 2 of p2-build.md):
SELECT 'raw.diabetic_data' AS table_name, COUNT(*) AS row_count FROM `hinsoukpo-project1.healthcare_raw.diabetic_data`
UNION ALL
SELECT 'curated.fact_encounter', COUNT(*) FROM `hinsoukpo-project1.healthcare_curated.fact_encounter`
UNION ALL
SELECT 'curated.dim_patient', COUNT(*) FROM `hinsoukpo-project1.healthcare_curated.dim_patient`
UNION ALL
SELECT 'curated.dim_admission', COUNT(*) FROM `hinsoukpo-project1.healthcare_curated.dim_admission`;

-- FIELD TRACE EVIDENCE (time_in_hospital -> time_in_hospital_days):
SELECT
  MIN(time_in_hospital_days) AS min_stay_days,
  MAX(time_in_hospital_days) AS max_stay_days,
  ROUND(AVG(time_in_hospital_days), 2) AS overall_avg_stay_days,
  COUNTIF(time_in_hospital_days IS NULL) AS null_stay_days
FROM `hinsoukpo-project1.healthcare_curated.fact_encounter`;

-- ADVANCED CASE INVESTIGATION (Expired/Hospice Discharges Impact):
-- Shows how many encounters are ineligible for readmission and how excluding them
-- changes the <30-day readmission rate.
SELECT
  COUNT(*) AS total_encounters,
  COUNTIF(NOT is_eligible_for_readmission) AS ineligible_expired_or_hospice,
  ROUND(100.0 * COUNTIF(readmitted = '<30') / COUNT(*), 2) AS pct_readmitted_under_30_all,
  ROUND(100.0 * COUNTIF(readmitted = '<30' AND is_eligible_for_readmission) /
    COUNTIF(is_eligible_for_readmission), 2) AS pct_readmitted_under_30_eligible_only
FROM `hinsoukpo-project1.healthcare_curated.fact_encounter`;
