Everything passed with zero orphans, zero nulls, and a clear result on the Advanced investigation. One detail worth noting: my loaded BigQuery table (Diabetics_Data.diabetic_data) contains 101,710 rows rather than the 101,766 cited in the P1 plan. This is documented cleanly in Section 1 below. 

P2 Build Note: Hospital Readmission Drivers in Diabetic Patients 

1. Establish the input and run ingestion 

Audience: Hospital administrators, clinical directors, and healthcare QA teams. 

Primary Analytical Question: How does the length of a hospital stay (time_in_hospital) and the volume of administered treatments (num_medications) correlate with a patient's likelihood of being readmitted? 

P2 Scope: This build implements the full Source → Raw → Curated star-schema path (Diabetics_Data.diabetic_data → healthcare_raw.diabetic_data → healthcare_curated.dim_patient, healthcare_curated.dim_admission, healthcare_curated.fact_encounter) needed to answer the primary question. The Serving view (serving.vw_readmission_drivers) and ICD-9 diagnosis grouping dimension remain planned for P3. 

Changes from P1: 

Source Table Location: Instead of loading from Cloud Storage, ingestion reads from the pre-loaded BigQuery source table hinsoukpo-project1.Diabetics_Data.diabetic_data. 

Observed Row Count: The loaded source table contains 101,710 rows (56 fewer than the 101,766 noted in P1), with 100% unique encounter_id values and 0 nulls. 

Deterministic Keys: Surrogate keys (patient_key, admission_key). 

Source & Environment Details 

Source Table: hinsoukpo-project1.Diabetics_Data.diabetic_data (UCI Diabetes 130-US hospitals dataset, previously uploaded to BigQuery). 

GCP Project: hinsoukpo-project1 

BigQuery Datasets: healthcare_raw, healthcare_curated 

Processing Location: US 

Ingestion Code: sql/02_ingest.sql 

Ingestion Execution & Reproducibility 

Last Run / Verified: 2026-11-30 

Input Subset: Full static table (101,710 rows; 101,710 distinct encounter_ids; 0 null encounter_ids). 

Raw Row Meaning: One distinct hospital encounter for a diabetic patient (encounter_id). 

Preservation & Load Behavior: CREATE OR REPLACE TABLE copies Diabetics_Data.diabetic_data 1:1 into healthcare_raw.diabetic_data, preserving all original columns and values for auditability. 

Reproducibility Limit: Reproducibility depends on retaining the static hinsoukpo-project1.Diabetics_Data.diabetic_data table in its current state. 

 

2. Build Curated at the intended grain 

The Curated layer is implemented in sql/03_curate.sql and consists of three tables: 

healthcare_curated.fact_encounter: One row represents one hospital encounter, uniquely identified by encounter_id. 

healthcare_curated.dim_patient: One row represents one distinct patient demographic snapshot, uniquely identified by patient_key (MD5 hash of patient_nbr, race, gender, age_bracket, and weight_bracket). Restricts patient_nbr to the Curated layer. 

healthcare_curated.dim_admission: One row represents one unique combination of admission type, discharge disposition, and admission source, uniquely identified by admission_key. 

Transformation Rules 

Missing/Invalid Values: Source inspection showed missing demographic values (race, weight) are already stored as SQL NULL in BigQuery rather than '?'. Curation safely handles both NULL and '?' via COALESCE(NULLIF(TRIM(...), '?'), 'Unknown') in dim_patient. 'None' in lab fields (max_glu_serum, A1Cresult) is converted to SQL NULL. 

Types & Flags: Numeric measures (time_in_hospital, num_medications, num_lab_procedures, num_procedures) are explicitly cast to INT64. The change flag ('Ch'/'No') is mapped to a boolean medication_changed. 

Row Count Reconciliation: 

healthcare_raw.diabetic_data: 101,710 rows 

healthcare_curated.fact_encounter: 101,710 rows 

healthcare_curated.dim_patient: 73,399 rows (fewer than Raw because patients have multiple encounters) 

healthcare_curated.dim_admission: 474 rows (distinct admission/discharge/source combinations) 

Explanation: fact_encounter matches Raw 1:1 (101,710 rows) because encounter_id is unique in Raw and the LEFT JOINs to dim_patient and dim_admission match on distinct composite keys, preventing fan-out or dropped rows. 

Field Trace 

Source Field: time_in_hospital (hinsoukpo-project1.Diabetics_Data.diabetic_data) 

Raw Field: healthcare_raw.diabetic_data.time_in_hospital 

Curated Expression: CAST(r.time_in_hospital AS INT64) AS time_in_hospital_days in healthcare_curated.fact_encounter 

Observed Evidence: Min = 1 day, Max = 14 days, Overall Avg = 4.4 days, Nulls = 0 (verified in sql/04_acceptance.sql). 

Planned Audience Measure (P3): AVG(time_in_hospital_days) AS avg_stay_duration grouped by readmitted in serving.vw_readmission_drivers (planned). 

Additional Consequential Case Investigation (Expired & Hospice Discharges) 

Issue: In hospital readmission analytics, encounters ending in patient death or hospice discharge (discharge_disposition_id IN (11, 13, 14, 19, 20, 21)) cannot result in readmission. Including them in the denominator artificially depresses readmission rates. 

Observed Impact: Out of 101,710 total encounters, 2,423 (2.38%) are expired/hospice discharges. Excluding these ineligible encounters increases the <30-day readmission rate from 11.16% (all encounters) to 11.39% (eligible encounters only)—a +0.23 percentage point shift. 

Treatment: Added an is_eligible_for_readmission boolean flag to dim_admission and carried it into fact_encounter. This preserves the 1:1 encounter grain for total volume reporting while allowing the P3 Serving layer to filter to eligible encounters for accurate clinical readmission rates. 

 

3. Run and interpret two acceptance checks 

Executable checks are saved in sql/04_acceptance.sql. 

Risk and affected result 

Check code 

Expected result and why 

Observed result 

Interpretation or action 

Grain & Relationship Integrity: An encounter in fact_encounter fails to match a valid patient in dim_patient or duplicates during the join, skewing encounter counts. 

sql/04_acceptance.sql (Check 1) 

fact_row_count = 101,710, distinct_fact_encounters = 101,710, null_patient_keys = 0, orphan_fact_rows = 0. Confirms 1:1 encounter grain and full referential integrity. 

fact_row_count = 101,710, distinct_fact_encounters = 101,710, null_patient_keys = 0, orphan_fact_rows = 0 

Passed. Every encounter resolves to exactly one patient_key with zero orphans and zero join fan-out. 

Audience Result (Domain Constraint): Unexpected string values or nulls in readmitted would distort readmission rate calculations. 

sql/04_acceptance.sql (Check 2) 

invalid_readmitted_rows = 0 across all 101,710 rows. Ensures every row falls strictly into '<30', '>30', or 'NO'. 

total_rows = 101,710, invalid_readmitted_rows = 0 

Passed. All 101,710 encounters contain valid, standardized readmission categories. 

 

4. Make the run reproducible and record the next step 

Execution Order 

Prerequisite: Confirm hinsoukpo-project1.Diabetics_Data.diabetic_data exists in BigQuery (US location) and the user has BigQuery Data Editor / Job User permissions. 

Ingest Raw: Run sql/02_ingest.sql. Behavior: CREATE OR REPLACE TABLE rebuilds healthcare_raw.diabetic_data and verifies 101,710 rows with 0 null encounter_ids. 

Build Curated: Run sql/03_curate.sql. Behavior: CREATE OR REPLACE TABLE rebuilds dim_patient, dim_admission, and fact_encounter in dependency order. 

Run Acceptance Checks: Run sql/04_acceptance.sql. Behavior: Read-only queries; save or record check outputs before any subsequent table replacement. 

Limitations & Next Step (P3) 

Main Limitation: ICD-9 diagnosis codes (diag_1, diag_2, diag_3) are not yet mapped to clinical categories, and dim_patient currently reflects a single initial snapshot rather than an incremental Type 2 SCD merge. 

Next Concrete P3 Step: Build healthcare_serving.vw_readmission_drivers (incorporating is_eligible_for_readmission) to answer the primary and supporting questions, then execute the formal same-input rerun and changed-input demonstrations. 

Tool / AI Assistance 

Used Gemini to draft the BigQuery SQL scripts (02_ingest.sql, 03_curate.sql, 04_acceptance.sql) and structure docs/p2-build.md. Independently executed all SQL in BigQuery (hinsoukpo-project1), verified the actual source row count (101,710), and confirmed all acceptance checks, reconciliation counts, and expired/hospice impact metrics directly from query results. 
