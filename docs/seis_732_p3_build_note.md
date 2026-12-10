# P2 & P3 Build Note: Serving, Reliability, Quality & Lineage

**SEIS 732 – Data Warehousing**  
**Student:** Hinsoukpo Dagan | **Repository:** [github.com/dagvie/SEIS732-data-product-](https://github.com/dagvie/SEIS732-data-product-)

> **Submission overview:** This build note documents the end-to-end BigQuery pipeline (`healthcare_raw` → `healthcare_curated` → `healthcare_serving`) evaluating how hospital stay durations and medication volumes correlate with hospital readmission rates for diabetic patients. The primary fact grain of one row per hospital encounter is preserved through Curated and aggregated into a Serving view for clinical stakeholders.
>
> **Clarifying assumption:** Missing values in clinical test columns (e.g., categorical `"?"` strings for unmeasured HbA1c tests) are mapped to standard SQL `NULL`s or specific clinical exclusion categories during the Curated phase to prevent type-casting errors in downstream aggregation.

---

## Contents

1. [Stakeholder question and business process](#1-stakeholder-question-and-business-process)
2. [Source context, run order, and row meaning](#2-source-context-run-order-and-row-meaning)
3. [P3 Part 1: Serving Output](#3-p3-part-1-serving-output)
4. [P3 Part 2: Quality Check & Lineage Explanation](#4-p3-part-2-quality-check--lineage-explanation)
5. [P3 Part 3: Reliability & Change Trace](#5-p3-part-3-reliability--change-trace)
6. [P3 Part 4: History Check (Optional)](#6-p3-part-4-history-check-optional)
7. [Results interpretation and limits](#7-results-interpretation-and-limits)

---

## 1. Stakeholder question and business process

**Stakeholders:** Hospital administrators, clinical directors, and healthcare QA teams.

**Requested measures:** Average stay duration (`avg_stay_duration`) and average medication volume (`avg_medications`), grouped by readmission status (`<30`, `>30`, `NO`).

**Business process:** The hospital admission, clinical treatment, and discharge cycle for a patient with a diabetes diagnosis.

---

## 2. Source context, run order, and row meaning

### Pipeline layers & grain

| Layer / Object | BigQuery Path / SQL Link | One row represents | Identifier / Grain |
|---|---|---|---|
| **Raw:** `diabetic_data` | `hinsoukpo-project1.healthcare_raw.diabetic_data` | One distinct hospital encounter for a diabetic patient. | `encounter_id` |
| **Curated:** `fact_encounter` | `hinsoukpo-project1.healthcare_curated.fact_encounter` (`sql/02_curated_fact_encounter.sql`) | One cleansed, typed hospital encounter. | `encounter_id` |
| **Serving:** `vw_readmission_drivers` | `hinsoukpo-project1.healthcare_serving.vw_readmission_drivers` (`sql/03_serving_readmission_drivers.sql`) | One readmission outcome category (`<30`, `>30`, or `NO`) with aggregated clinical metrics. | `readmitted` |

### Updated pipeline run order

```
hinsoukpo-project1.healthcare_raw.diabetic_data
        └─► hinsoukpo-project1.healthcare_curated (dim_patient, dim_admission, fact_encounter)
                └─► hinsoukpo-project1.healthcare_serving.vw_readmission_drivers
```

| Step | Layer | BigQuery Objects |
|:---:|---|---|
| 1 | **Raw ingestion** | `hinsoukpo-project1.healthcare_raw.diabetic_data` |
| 2 | **Curated Dimensions & Fact** | `hinsoukpo-project1.healthcare_curated.dim_patient`, `dim_admission`, `fact_encounter` |
| 3 | **Serving View** | `hinsoukpo-project1.healthcare_serving.vw_readmission_drivers` |

**Source-grain evidence:** Initial profiling (`sql/01_source_profile.sql`) confirmed **101,766 total source rows** with **0 duplicate `encounter_id` groupings**.

---

## 3. P3 Part 1: Serving Output

| | |
|---|---|
| **Serving Object** | `hinsoukpo-project1.healthcare_serving.vw_readmission_drivers` (`sql/03_serving_readmission_drivers.sql`) |
| **Audience** | Hospital administrators, clinical directors, and healthcare QA teams. |
| **Row Meaning** | One row represents one standardized readmission status category (`<30`, `>30`, or `NO`), summarizing total encounters (`encounter_count`), average hospital stay duration in days (`avg_stay_duration`), and average number of medications administered (`avg_medications`). |

---

## 4. P3 Part 2: Quality Check & Lineage Explanation

### Reconciliation Check

| | |
|---|---|
| **Check code** | `sql/04_p3_reconciliation_check.sql` |
| **Metric checked** | `avg_stay_duration` and `encounter_count` for patients readmitted within 30 days (`readmitted = '<30'`). |
| **What this checks** | Verifies that no encounters were dropped, duplicated, or distorted by type-casting or aggregation between `healthcare_raw.diabetic_data` and `healthcare_serving.vw_readmission_drivers`. |
| **Expected (from Raw)** | `encounter_count` = 11,352, `avg_stay_duration` = 4.77 days |
| **Observed (from Serving)** | `encounter_count` = 11,352, `avg_stay_duration` = 4.77 days (with `avg_medications` = 16.9) |
| **Result** | ✅ **Exact Match.** Expected and observed values are identical across both encounter count and average stay duration, confirming zero data loss or distortion. |

### Extended Field Explanation (Raw → Curated → Serving)

| Stage | Field / expression |
|---|---|
| **Raw** | `healthcare_raw.diabetic_data.time_in_hospital` and `readmitted` |
| **Curated** | `time_in_hospital` cast to `INT64` as `time_in_hospital_days`; `readmitted` cleansed via `NULLIF(readmitted, '?')` in `healthcare_curated.fact_encounter` |
| **Serving** | `ROUND(AVG(time_in_hospital_days), 2) AS avg_stay_duration`, grouped by `readmitted` in `healthcare_serving.vw_readmission_drivers` |

The Serving column `avg_stay_duration` in `healthcare_serving.vw_readmission_drivers` calculates `ROUND(AVG(time_in_hospital_days), 2)` from `healthcare_curated.fact_encounter` (where Raw `time_in_hospital` was cast to `INT64`), grouped by `readmitted` (cleansed via `NULLIF(readmitted, '?')`).

---

## 5. P3 Part 3: Reliability & Change Trace

### Full Pipeline Rerun (Idempotency Check)

Rerunning the full pipeline (`healthcare_curated` → `healthcare_serving`) with the unchanged Raw input produced identical row counts and metric values in `vw_readmission_drivers` (**100% match:** `<30` cohort remained 11,352 encounters, 4.77 avg stay days, and 16.9 avg medications).

### Single-Value Change & Trace (`sql/05_p3_change_trace.sql`)

| | |
|---|---|
| **Test Setup** | Created a test copy (`hinsoukpo-project1.healthcare_raw.diabetic_data_test`) and pointed `healthcare_curated.fact_encounter` to it. |
| **Target Row** | `encounter_id = 28434240` (where `readmitted = '<30'` and original `time_in_hospital = 7`). |
| **Change Applied** | Updated `time_in_hospital` from `7` to `500` (+493 days across 11,352 `<30` encounters, shifting the cohort mean by +0.04 days). |

| Layer / Table | Field | Before Update | After Update | After Restore |
|---|---|---:|---:|---:|
| **Curated:** `healthcare_curated.fact_encounter` | `time_in_hospital_days` (`encounter_id = 28434240`) | 7 | 500 | 7 |
| **Serving:** `healthcare_serving.vw_readmission_drivers` | `avg_stay_duration` (for `<30`) | 4.77 | 4.81 | 4.77 |

**Restoration:** Restored `time_in_hospital` to `7` for `encounter_id = 28434240` inside `healthcare_raw.diabetic_data_test` via `UPDATE`, rebuilt `healthcare_curated.fact_encounter` from the restored test copy, and verified that both Curated (`time_in_hospital_days = 7`) and `vw_readmission_drivers` (11,352 encounters, 4.77 avg stay days, 16.9 avg medications) returned to their exact baseline values. Only after confirming restoration from the test copy was `fact_encounter` repointed back to production `healthcare_raw.diabetic_data` and the temporary test table dropped.

---

## 6. P3 Part 4: History Check (Optional)

**C2 Rating Status:** N/A *(Complete only if your C2 rating is "Developing".)*

---

## 7. Results interpretation and limits

- **Direct answer:** The Serving layer (`vw_readmission_drivers`) now directly answers the administrators' primary question by comparing `avg_stay_duration` and `avg_medications` across `<30`, `>30`, and `NO` readmission cohorts (with `<30` readmissions averaging **4.77 hospital days** and **16.9 medications** across **11,352 encounters**).
- **Limitation:** Grouping hundreds of specific ICD-9 diagnosis codes into broader clinical categories limits the dashboard's ability to identify specific, rare comorbidities that might serve as extreme outliers for readmission risk.