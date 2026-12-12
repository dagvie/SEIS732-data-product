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