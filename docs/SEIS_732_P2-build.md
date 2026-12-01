# P2 Build Note: Hospital Readmission Drivers in Diabetic Patients

**SEIS 732 – Data Warehousing**

> **Summary:** Everything passed with zero orphans, zero nulls, and a clear result on the advanced investigation. One detail worth noting: the loaded BigQuery table (`Diabetics_Data.diabetic_data`) contains **101,710 rows** rather than the 101,766 cited in the P1 plan. This is documented in [Section 1](#1-establish-the-input-and-run-ingestion).

---

## Contents

1. [Establish the input and run ingestion](#1-establish-the-input-and-run-ingestion)
2. [Build Curated at the intended grain](#2-build-curated-at-the-intended-grain)
3. [Run and interpret two acceptance checks](#3-run-and-interpret-two-acceptance-checks)
4. [Make the run reproducible and record the next step](#4-make-the-run-reproducible-and-record-the-next-step)
5. [Tool / AI assistance](#tool--ai-assistance)

---

## 1. Establish the input and run ingestion

**Audience:** Hospital administrators, clinical directors, and healthcare QA teams.

**Primary analytical question:** How does the length of a hospital stay (`time_in_hospital`) and the volume of administered treatments (`num_medications`) correlate with a patient's likelihood of being readmitted?

### P2 scope

This build implements the full **Source → Raw → Curated** star-schema path needed to answer the primary question:

```
Diabetics_Data.diabetic_data
        └─► healthcare_raw.diabetic_data
                ├─► healthcare_curated.dim_patient
                ├─► healthcare_curated.dim_admission
                └─► healthcare_curated.fact_encounter
```

The Serving view (`healthcare_serving.vw_readmission_drivers`) and the ICD-9 diagnosis grouping dimension remain planned for P3.

### Changes from P1

| Item | Change |
|---|---|
| **Source table location** | Ingestion reads from the pre-loaded BigQuery table `hinsoukpo-project1.Diabetics_Data.diabetic_data` instead of loading from Cloud Storage. |
| **Observed row count** | The loaded table has **101,710 rows**, 56 fewer than the 101,766 noted in P1. `encounter_id` is 100% unique with 0 nulls. |
| **Deterministic keys** | Surrogate keys `patient_key` and `admission_key`. |

### Source & environment details

| | |
|---|---|
| **Source table** | `hinsoukpo-project1.Diabetics_Data.diabetic_data` (UCI Diabetes 130-US Hospitals dataset, previously uploaded to BigQuery) |
| **GCP project** | `hinsoukpo-project1` |
| **BigQuery datasets** | `healthcare_raw`, `healthcare_curated` |
| **Processing location** | US |
| **Ingestion code** | `sql/02_ingest.sql` |

### Ingestion execution & reproducibility

| | |
|---|---|
| **Last run / verified** | 2026-11-30 |
| **Input subset** | Full static table: 101,710 rows, 101,710 distinct `encounter_id`s, 0 null `encounter_id`s |
| **Raw row meaning** | One distinct hospital encounter for a diabetic patient (`encounter_id`) |
| **Load behavior** | `CREATE OR REPLACE TABLE` copies `Diabetics_Data.diabetic_data` 1:1 into `healthcare_raw.diabetic_data`, preserving all original columns and values for auditability |
| **Reproducibility limit** | Depends on retaining the static source table in its current state |

---

## 2. Build Curated at the intended grain

The Curated layer is implemented in `sql/03_curate.sql` and consists of three tables.

| Table | One row represents | Key |
|---|---|---|
| `healthcare_curated.fact_encounter` | One hospital encounter | `encounter_id` |
| `healthcare_curated.dim_patient` | One distinct patient demographic snapshot. Restricts `patient_nbr` to the Curated layer. | `patient_key` (MD5 hash of `patient_nbr`, `race`, `gender`, `age_bracket`, `weight_bracket`) |
| `healthcare_curated.dim_admission` | One unique combination of admission type, discharge disposition, and admission source | `admission_key` |

### Transformation rules

- **Missing / invalid values.** Missing demographic values (`race`, `weight`) are already stored as SQL `NULL` in BigQuery rather than `'?'`. Curation handles both via `COALESCE(NULLIF(TRIM(...), '?'), 'Unknown')` in `dim_patient`. `'None'` in the lab fields (`max_glu_serum`, `A1Cresult`) is converted to SQL `NULL`.
- **Types & flags.** The numeric measures (`time_in_hospital`, `num_medications`, `num_lab_procedures`, `num_procedures`) are explicitly cast to `INT64`. The `change` flag (`'Ch'` / `'No'`) is mapped to the boolean `medication_changed`.

### Row-count reconciliation

| Table | Rows | Note |
|---|---:|---|
| `healthcare_raw.diabetic_data` | 101,710 | |
| `healthcare_curated.fact_encounter` | 101,710 | Matches Raw 1:1 |
| `healthcare_curated.dim_patient` | 73,399 | Fewer than Raw because patients have multiple encounters |
| `healthcare_curated.dim_admission` | 474 | Distinct admission / discharge / source combinations |

**Why the fact table matches Raw 1:1:** `encounter_id` is unique in Raw, and the `LEFT JOIN`s to `dim_patient` and `dim_admission` match on distinct composite keys, which prevents fan-out or dropped rows.

### Field trace: `time_in_hospital`

| Stage | Field / expression |
|---|---|
| **Source** | `hinsoukpo-project1.Diabetics_Data.diabetic_data.time_in_hospital` |
| **Raw** | `healthcare_raw.diabetic_data.time_in_hospital` |
| **Curated** | `CAST(r.time_in_hospital AS INT64) AS time_in_hospital_days` in `healthcare_curated.fact_encounter` |
| **Planned serving measure (P3)** | `AVG(time_in_hospital_days) AS avg_stay_duration`, grouped by `readmitted` in `healthcare_serving.vw_readmission_drivers` |

**Observed evidence** (verified in `sql/04_acceptance.sql`): min = 1 day, max = 14 days, overall average = 4.4 days, nulls = 0.

### Additional case investigation: expired & hospice discharges

**Issue.** Encounters ending in patient death or hospice discharge (`discharge_disposition_id IN (11, 13, 14, 19, 20, 21)`) cannot result in readmission. Including them in the denominator artificially depresses readmission rates.

**Observed impact.** Of 101,710 total encounters, **2,423 (2.38%)** are expired/hospice discharges. Excluding them raises the <30-day readmission rate:

| Population | <30-day readmission rate |
|---|---:|
| All encounters | 11.16% |
| Eligible encounters only | 11.39% |
| **Shift** | **+0.23 percentage points** |

**Treatment.** An `is_eligible_for_readmission` boolean flag was added to `dim_admission` and carried into `fact_encounter`. This preserves the 1:1 encounter grain for total-volume reporting while letting the P3 Serving layer filter to eligible encounters for accurate clinical readmission rates.

---

## 3. Run and interpret two acceptance checks

Executable checks are saved in `sql/04_acceptance.sql`. Both **passed**.

### Check 1: Grain & relationship integrity

| | |
|---|---|
| **Risk** | An encounter in `fact_encounter` fails to match a valid patient in `dim_patient`, or duplicates during the join, skewing encounter counts. |
| **Check code** | `sql/04_acceptance.sql` (Check 1) |
| **Expected** | `fact_row_count` = 101,710, `distinct_fact_encounters` = 101,710, `null_patient_keys` = 0, `orphan_fact_rows` = 0. Confirms the 1:1 encounter grain and full referential integrity. |
| **Observed** | `fact_row_count` = 101,710, `distinct_fact_encounters` = 101,710, `null_patient_keys` = 0, `orphan_fact_rows` = 0 |
| **Result** | ✅ **Passed.** Every encounter resolves to exactly one `patient_key`, with zero orphans and zero join fan-out. |

### Check 2: Audience result (domain constraint)

| | |
|---|---|
| **Risk** | Unexpected string values or nulls in `readmitted` would distort readmission-rate calculations. |
| **Check code** | `sql/04_acceptance.sql` (Check 2) |
| **Expected** | `invalid_readmitted_rows` = 0 across all 101,710 rows. Every row falls strictly into `'<30'`, `'>30'`, or `'NO'`. |
| **Observed** | `total_rows` = 101,710, `invalid_readmitted_rows` = 0 |
| **Result** | ✅ **Passed.** All 101,710 encounters contain valid, standardized readmission categories. |

---

## 4. Make the run reproducible and record the next step

### Execution order

| Step | Action | Script | Behavior |
|:---:|---|---|---|
| 0 | **Prerequisite** | n/a | Confirm `hinsoukpo-project1.Diabetics_Data.diabetic_data` exists in BigQuery (US location) and that you have BigQuery Data Editor / Job User permissions. |
| 1 | **Ingest Raw** | `sql/02_ingest.sql` | `CREATE OR REPLACE TABLE` rebuilds `healthcare_raw.diabetic_data` and verifies 101,710 rows with 0 null `encounter_id`s. |
| 2 | **Build Curated** | `sql/03_curate.sql` | `CREATE OR REPLACE TABLE` rebuilds `dim_patient`, `dim_admission`, and `fact_encounter` in dependency order. |
| 3 | **Run acceptance checks** | `sql/04_acceptance.sql` | Read-only queries. Save or record the check outputs before any subsequent table replacement. |

### Limitations & next step (P3)

**Main limitations**

- ICD-9 diagnosis codes (`diag_1`, `diag_2`, `diag_3`) are not yet mapped to clinical categories.
- `dim_patient` currently reflects a single initial snapshot rather than an incremental Type 2 SCD merge.

**Next concrete P3 step:** Build `healthcare_serving.vw_readmission_drivers` (incorporating `is_eligible_for_readmission`) to answer the primary and supporting questions, then execute the formal same-input rerun and changed-input demonstrations.

---

## Tool / AI assistance

Gemini was used to draft the BigQuery SQL scripts (`02_ingest.sql`, `03_curate.sql`, `04_acceptance.sql`) and to structure this build note. All SQL was executed independently in BigQuery (`hinsoukpo-project1`). The actual source row count (101,710), all acceptance checks, the reconciliation counts, and the expired/hospice impact metrics were confirmed directly from query results.