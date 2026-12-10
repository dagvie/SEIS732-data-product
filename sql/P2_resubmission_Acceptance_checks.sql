-- ============================================================================
-- P2 Acceptance Checks, Reconciliation, Field Trace & Advanced Investigation
-- ============================================================================

-- CHECK 1 (Grain & Referential Integrity):
-- Expected: fact_row_count = distinct_fact_encounters = Raw count;
--           null_patient_keys = 0; orphan_fact_rows = 0.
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