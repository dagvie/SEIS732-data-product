# SEIS 732 Data Warehousing
**Assignment:** P2 & P3 Build Note (Serving, Reliability, Quality & Lineage)  
**Student:** Hinsoukpo Dagan  
**Repository:** https://github.com/dagvie/SEIS732-data-product-

---

> **Submission Overview**  
> This build note documents the end-to-end BigQuery pipeline (`healthcare_raw` → `healthcare_curated` → `healthcare_serving`) evaluating how hospital stay durations and medication volumes correlate with hospital readmission rates for diabetic patients. The primary fact grain of one row per hospital encounter is preserved through Curated and aggregated into a Serving view for clinical stakeholders.

> **Clarifying Assumption**  
> Missing values in clinical test columns (e.g., categorical `"?"` strings for unmeasured HbA1c tests) are mapped to standard SQL `NULL`s or specific clinical exclusion categories during the Curated phase to prevent type-casting errors in downstream aggregation.

---

## 1. Stakeholder Question and Business Process
* **Stakeholders:** Hospital administrators, clinical directors, and healthcare QA teams.
* **Requested Measures:** Average stay duration (`avg_stay_duration`) and average medication volume (`avg_medications`), grouped by readmission status (`<30`, `>30`, `NO`).
* **Business Process:** The hospital admission, clinical treatment, and discharge cycle for a patient with a diabetes diagnosis.

---

## 2. Source Context, Run Order, and Row Meaning

| Layer / Object | BigQuery Path / SQL Link | One row represents | Identifier / Grain |
| :--- | :--- | :--- | :--- |
| **Raw:** `diabetic_data` | `hinsoukpo-project1.healthcare_raw.diabetic_data` | One distinct hospital encounter for a diabetic patient. | `encounter_id` |
| **Curated:** `fact_encounter` | `hinsoukpo-project1.healthcare_curated.fact_encounter` ([`sql/02_curated_fact_encounter.sql`](sql/02_curated_fact_encounter.sql)) | One cleansed, typed hospital encounter. | `encounter_id` |
| **Serving:** `vw_readmission_drivers` | `hinsoukpo-project1.healthcare_serving.vw_readmission_drivers` ([`sql/03_serving_readmission_drivers.sql`](sql/03_serving_readmission_drivers.sql)) | One readmission outcome category (`<30`, `>30`, or `NO`) with aggregated clinical metrics. | `readmitted` |

### Updated Pipeline Run Order
1. **Raw ingestion:** `hinsoukpo-project1.healthcare_raw.diabetic_data`
2. **Curated Dimensions & Fact:** `hinsoukpo-project1.healthcare_curated.dim_patient`, `dim_admission`, `fact_encounter`
3. **Serving View:** `hinsoukpo-project1.healthcare_serving.vw_readmission_drivers`

* **Source-grain evidence:** Initial profiling ([`sql/01_source_profile.sql`](sql/01_source_profile.sql)) confirmed 101,766 total source rows with 0 duplicate `encounter_id` groupings (101,710 non-null readmission encounters in the active BigQuery Serving view).

---

## 3. P3 Part 1: Serving Output
* **Serving Object:** `hinsoukpo-project1.healthcare_serving.vw_readmission_drivers` ([`sql/03_serving_readmission_drivers.sql`](sql/03_serving_readmission_drivers.sql))
* **Audience:** Hospital administrators, clinical directors, and healthcare QA teams.
* **Row Meaning:** One row represents one standardized readmission status category (`<30`, `>30`, or `NO`), summarizing total encounters (`encounter_count`), average hospital stay duration in days (`avg_stay_duration`), and average number of medications administered (`avg_medications`).

### Observed Serving Output (`vw_readmission_drivers`)

| `readmitted` | `encounter_count` | `avg_stay_duration` (days) | `avg_medications` |
| :--- | ---: | ---: | ---: |
| `<30` | 11,352 | 4.77 | 16.90 |
| `>30` | 35,516 | 4.50 | 16.28 |
| `NO` | 54,842 | 4.25 | 15.67 |

---

## 4. P3 Part 2: Quality Check & Lineage Explanation

### Reconciliation Check ([`sql/04_p3_reconciliation_check.sql`](sql/04_p3_reconciliation_check.sql))
* **Metric Checked:** `avg_stay_duration` and `encounter_count` for patients readmitted within 30 days (`readmitted = '<30'`).
* **What this checks:** Verifies that no encounters were dropped, duplicated, or distorted by type-casting or aggregation between `healthcare_raw.diabetic_data` and `healthcare_serving.vw_readmission_drivers`.
* **Expected (from Raw):** `encounter_count = 11,352`, `avg_stay_duration = 4.77` days.
* **Observed (from Serving):** `encounter_count = 11,352`, `avg_stay_duration = 4.77` days (with `avg_medications = 16.90`).
* **Result:** **Exact Match.** Expected and observed values are identical across both encounter count and average stay duration, confirming zero data loss or distortion.

### Extended Field Explanation (Raw → Curated → Serving)
The Serving column `avg_stay_duration` in `healthcare_serving.vw_readmission_drivers` calculates `ROUND(AVG(time_in_hospital_days), 2)` from `healthcare_curated.fact_encounter` (where Raw `time_in_hospital` was cast to `INT64`), grouped by `readmitted` (cleansed via `NULLIF(readmitted, '?')`).

---

## 5. P3 Part 3: Reliability & Change Trace

### Full Pipeline Rerun (Idempotency Check)
Rerunning the full pipeline (`healthcare_curated` → `healthcare_serving`) with the unchanged Raw input produced identical row counts and metric values across all three cohorts in `vw_readmission_drivers` (**100% match**: `<30` = 11,352 / 4.77 days / 16.90 meds; `>30` = 35,516 / 4.50 days / 16.28 meds; `NO` = 54,842 / 4.25 days / 15.67 meds).

### Single-Value Change & Trace ([`sql/05_p3_change_trace.sql`](sql/05_p3_change_trace.sql))
* **Test Setup:** Created a test copy (`hinsoukpo-project1.healthcare_raw.diabetic_data_test`) and pointed `healthcare_curated.fact_encounter` to it.
* **Target Row:** `encounter_id = 28434240` (where `readmitted = '<30'` and original `time_in_hospital = 7`).
* **Change Applied:** Updated `time_in_hospital` from `7` to `500` in the test copy and rebuilt `healthcare_curated.fact_encounter` (verified `time_in_hospital_days = 500` in Curated; +493 days across 11,352 `<30` encounters shifts the cohort mean by +0.04 days to `4.81`).

| Layer / Table | Field | Before Update | After Update | After Restore |
| :--- | :--- | ---: | ---: | ---: |
| **Curated:** `healthcare_curated.fact_encounter` | `time_in_hospital_days` (`encounter_id = 28434240`) | 7 | 500 | 7 |
| **Serving:** `healthcare_serving.vw_readmission_drivers` | `avg_stay_duration` (for `<30`) | 4.77 | 4.81 | 4.77 |

* **Restoration:** Restored `time_in_hospital` to `7` for `encounter_id = 28434240` inside `healthcare_raw.diabetic_data_test` via `UPDATE`, rebuilt `healthcare_curated.fact_encounter` from the restored test copy, and verified that both Curated (`time_in_hospital_days = 7`) and `vw_readmission_drivers` (`<30`: 11,352 encounters, 4.77 avg stay days, 16.90 avg medications; `>30`: 35,516 / 4.50 / 16.28; `NO`: 54,842 / 4.25 / 15.67) returned to their exact baseline values. Only after confirming restoration from the test copy was `fact_encounter` repointed back to production `healthcare_raw.diabetic_data` and the temporary test table dropped.

---

## 6. P3 Part 4: History Check (Optional)
* **C2 Rating Status:** `N/A` *(Complete only if your C2 rating is "Developing".)*

---

## 7. Results Interpretation and Limits
* **Direct Answer:** The Serving layer (`vw_readmission_drivers`) directly answers the administrators' primary question across all three readmission cohorts: patients readmitted within 30 days (`<30`) had the longest average hospital stays (`4.77` days) and highest medication volume (`16.90` medications across 11,352 encounters), followed by patients readmitted after 30 days (`>30`: `4.50` days, `16.28` medications, 35,516 encounters), while non-readmitted patients (`NO`) had the shortest stays (`4.25` days) and fewest medications (`15.67` medications, 54,842 encounters). This indicates a clear positive association between stay duration, treatment intensity, and readmission urgency.
* **Limitation:** Grouping hundreds of specific ICD-9 diagnosis codes into broader clinical categories limits the dashboard's ability to identify specific, rare comorbidities that might serve as extreme outliers for readmission risk.