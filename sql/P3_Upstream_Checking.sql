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