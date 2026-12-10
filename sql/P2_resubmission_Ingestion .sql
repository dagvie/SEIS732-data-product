SELECT 'raw' AS layer, COUNT(*) AS row_count FROM m10_raw.observations
UNION ALL
SELECT 'curated' AS layer, COUNT(*) AS row_count FROM m10_curated.postings
UNION ALL
SELECT 'serving' AS layer, COUNT(*) AS row_count FROM m10_serving.postings_for_review;

CREATE OR REPLACE TABLE m10_curated.postings AS
SELECT * EXCEPT(row_num)
FROM (
    SELECT *,
           ROW_NUMBER() OVER (
               PARTITION BY posting_id
               ORDER BY capture_date DESC, load_timestamp DESC
           ) AS row_num
    FROM m10_raw.observations
)
WHERE row_num = 1;