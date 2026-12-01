# Hospital Readmission Drivers in Diabetic Patients

**SEIS 732 – Data Warehousing | University of St. Thomas**

A BigQuery data product that helps hospital administrators see how **length of stay** and **medication volume** relate to **readmission** for diabetic patients. The pipeline moves raw encounter data through a cleaned star schema into a serving view built for analysis and dashboards.

---

## Table of Contents

- [Business Context](#business-context)
- [Data Source](#data-source)
- [Architecture](#architecture)
- [Data Model](#data-model)
- [Repository Structure](#repository-structure)
- [Getting Started](#getting-started)
- [Data Quality & Validation](#data-quality--validation)
- [Key Findings](#key-findings)
- [Limitations & Future Work](#limitations--future-work)
- [Documentation](#documentation)
- [Author & Acknowledgments](#author--acknowledgments)

---

## Business Context

**Audience:** Hospital administrators, clinical directors, and healthcare quality assurance teams.

**Need:** Understand how patient demographics, hospital stay duration, medications, and lab procedures relate to readmission, so that costly readmissions can be reduced through better discharge planning and intervention.

**Questions the product answers:**

1. How do length of stay (`time_in_hospital`) and treatment volume (`num_medications`, `num_procedures`) correlate with the likelihood of readmission?
2. Do patients whose diabetic medications changed during the stay have higher or lower readmission rates than those on a steady regimen?
3. How do primary diagnoses (`diag_1`) and HbA1c results (`A1Cresult`) affect readmission urgency (<30 days vs. >30 days)?

> The current build (P2–P3) fully implements **Question 1**. Questions 2 and 3 are supported by fields already carried in the curated layer (`medication_changed`, `a1c_result`) and are planned for future work.

## Data Source

| | |
|---|---|
| **Dataset** | Diabetes 130-US Hospitals for Years 1999–2008 (UCI Machine Learning Repository) |
| **File** | `diabetic_data.csv` |
| **Size** | ~101,766 rows × 50 columns in the original file (one row per hospital encounter) |
| **Loaded rows** | 101,710 rows in the BigQuery source table (see [Data Quality](#data-quality--validation)) |
| **Grain** | One row = one hospital encounter (`encounter_id`) |

The CSV is excluded from version control (`.gitignore`). Download the dataset from UCI and place it at `data/diabetic_data.csv` if you need a local copy.

## Architecture

```
 Source table                Raw                    Curated                      Serving
┌───────────────┐    ┌─────────────────┐    ┌─────────────────────┐    ┌──────────────────────────┐
│ Diabetics_Data│    │ healthcare_raw  │    │ healthcare_curated  │    │ healthcare_serving       │
│ .diabetic_data│ ─► │ .diabetic_data  │ ─► │  • dim_patient      │ ─► │ .vw_readmission_drivers  │
│ (BigQuery)    │    │ (1:1 copy)      │    │  • dim_admission    │    │ (aggregated view)        │
└───────────────┘    └─────────────────┘    │  • fact_encounter   │    └──────────────────────────┘
                                            └─────────────────────┘
```

- **Platform:** Google BigQuery (GCP project `hinsoukpo-project1`, location `US`)
- **Language:** SQL
- **Layers:** Source → Raw → Curated (star schema) → Serving

## Data Model

### Curated layer (`healthcare_curated`)

| Table | Grain | Notes |
|---|---|---|
| `fact_encounter` | One row per hospital encounter | Measures: `time_in_hospital_days`, `num_medications`, `num_lab_procedures`, `num_procedures`. Also carries `max_glu_serum`, `a1c_result`, `medication_changed`, `readmitted`, and `is_eligible_for_readmission`. |
| `dim_patient` | One row per patient demographic snapshot | Surrogate `patient_key` (MD5 of `patient_nbr`, race, gender, age bracket, weight bracket). Includes SCD-style columns (`effective_from`, `effective_to`, `is_current`). Keeps `patient_nbr` out of the fact table. |
| `dim_admission` | One row per admission type / discharge disposition / admission source combination | Surrogate `admission_key`. Includes the `is_eligible_for_readmission` flag. |

### Key transformation rules

- `'?'` and NULL in demographics become `'Unknown'`.
- `'None'` in `max_glu_serum` and `A1Cresult` becomes SQL `NULL`. An untested lab is treated as meaningful rather than as bad data.
- The `change` column (`'Ch'` / `'No'`) becomes the boolean `medication_changed`.
- Numeric measures are explicitly cast to `INT64`.
- Expired and hospice discharges (`discharge_disposition_id` in 11, 13, 14, 19, 20, 21) are flagged as **ineligible for readmission**. This keeps the 1:1 encounter grain while allowing accurate readmission rates.

### Serving layer (`healthcare_serving`)

**`vw_readmission_drivers`** has one row per readmission category (`<30`, `>30`, `NO`) with:

| Column | Description |
|---|---|
| `readmitted` | Readmission category |
| `encounter_count` | Number of encounters |
| `avg_stay_duration` | Average hospital stay in days |
| `avg_medications` | Average number of medications administered |

## Repository Structure

```
project/
├── README.md
├── .gitignore
├── data/
│   └── diabetic_data.csv                  # source data (git-ignored)
├── sql/
│   ├── SEIS_732_P2_SQL_Query.sql          # Raw ingest, Curated build, acceptance checks
│   ├── SEIS_732_P3_SQL_Query.sql          # Serving view, reconciliation, change-trace test
│   └── test-query.sql                     # scratch query (not part of the pipeline)
└── docs/
    ├── P0_Diabetic_data.odt               # P0: proposal
    ├── P1_Diabetic_Data.odt               # P1: source profile
    ├── SEIS_732_P2-build.md               # P2 build note
    ├── SEIS 732 P2 Build Note.docx
    ├── SEIS_732_P3_Build_Note.docx
    └── SEIS_732_P3_Build_Note_Final.docx  # final P2 and P3 build note
```

## Getting Started

### Prerequisites

- A Google Cloud project with BigQuery enabled
- BigQuery **Data Editor** and **Job User** permissions
- The UCI diabetes dataset loaded into BigQuery as `Diabetics_Data.diabetic_data` (US location). For example, upload the CSV to Cloud Storage and load it with `bq load --autodetect`.

### Run order

1. **Update project and dataset names.** The scripts reference `hinsoukpo-project1`. Replace it with your own project ID.
2. **Build Raw and Curated layers:** run `sql/SEIS_732_P2_SQL_Query.sql`.
   - Copies the source table into `healthcare_raw.diabetic_data`.
   - Builds `dim_patient`, `dim_admission`, and `fact_encounter`.
   - Runs acceptance checks, row-count reconciliation, and the expired/hospice investigation.
3. **Build the Serving layer:** run `sql/SEIS_732_P3_SQL_Query.sql`.
   - Creates `healthcare_serving.vw_readmission_drivers`.
   - Runs the reconciliation check and the single-value change-trace test.

All build statements use `CREATE OR REPLACE`, so the pipeline can be rerun safely.

> ⚠️ **Heads-up:** the change-trace section of the P3 script (Steps D and G) rebuilds `fact_encounter` with a reduced column set. Rerun the Curated section of the P2 script afterward to restore the full fact table. Also replace the placeholder `encounter_id` (`123456`) with a real `<30` encounter before running the test. The build note used `28434240`.

## Data Quality & Validation

| Check | Expected | Result |
|---|---|---|
| Fact row count vs. Raw | 101,710 = 101,710 | ✅ Pass |
| Distinct `encounter_id` in fact | = row count | ✅ Pass |
| Null `patient_key` / orphan fact rows | 0 | ✅ Pass |
| Invalid `readmitted` values | 0 (only `<30`, `>30`, `NO`) | ✅ Pass |
| Raw → Serving reconciliation (`<30` cohort) | 11,352 encounters, 4.77 avg days | ✅ Exact match |
| Idempotency (full rerun, unchanged input) | Identical metrics | ✅ Pass |
| Change trace (stay 7 → 500 → 7 for one encounter) | Serving avg moves 4.77 → 4.81 → 4.77 | ✅ Pass |

**Row counts:** Raw 101,710 · `fact_encounter` 101,710 · `dim_patient` 73,399 · `dim_admission` 474.

**Row-count note:** the loaded table has 101,710 rows, 56 fewer than the 101,766 in the original dataset. `encounter_id` is 100% unique with zero nulls in the loaded table. Reproducibility depends on keeping the source table in its current state.

## Key Findings

- **Expired/hospice discharges matter.** 2,423 of 101,710 encounters (2.38%) ended in death or hospice and cannot result in a readmission. Excluding them moves the **<30-day readmission rate from 11.16% to 11.39%** (+0.23 percentage points).
- **Stay length range:** 1 to 14 days, averaging 4.4 days.
- **<30-day readmission cohort:** 11,352 encounters, averaging **4.77 hospital days** and **16.9 medications**.

## Limitations & Future Work

- ICD-9 diagnosis codes (`diag_1`–`diag_3`) are not yet grouped into clinical categories (circulatory, respiratory, and so on), which limits Question 3.
- `dim_patient` reflects a single snapshot, not an incremental Type 2 SCD merge.
- Planned: a diagnosis-grouping dimension, serving views for the medication-change and HbA1c questions, and an interactive dashboard.

## Documentation

- [`docs/SEIS_732_P2-build.md`](docs/SEIS_732_P2-build.md): P2 build note covering ingestion, curation, acceptance checks, and reproducibility
- [`docs/SEIS_732_P3_Build_Note_Final.docx`](docs/SEIS_732_P3_Build_Note_Final.docx): final build note covering the serving layer, quality check, lineage, and change trace

## Author & Acknowledgments

**Hinsoukpo Dagan**: SEIS 732 Data Warehousing
Repository: <https://github.com/dagvie/SEIS732-data-product->

**Data:** Strack, B., et al. (2014). *Impact of HbA1c Measurement on Hospital Readmission Rates: Analysis of 70,000 Clinical Database Patient Records.* BioMed Research International. Dataset available from the UCI Machine Learning Repository.

**AI/tool accountability:** Gemini assisted with drafting the proposal structure and the BigQuery SQL scripts. All SQL was executed and verified independently in BigQuery.