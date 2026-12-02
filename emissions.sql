USE uralchem_db;

CREATE TABLE IF NOT EXISTS emissions (
    raw_id INT AUTO_INCREMENT PRIMARY KEY,
    site_id VARCHAR(10),
    site_name VARCHAR(100),
    report_year VARCHAR(10),
    ghg_indicator_type_id VARCHAR(10),
    indicator_name VARCHAR(100),
    emissions_text VARCHAR(50),
    data_origin VARCHAR(40),
    report_date_text VARCHAR(20)
);

TRUNCATE TABLE emissions;

LOAD DATA LOCAL INFILE 'C:/Users/user/emissions.csv'
INTO TABLE emissions
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ','
OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\r\n'
IGNORE 1 LINES
(
    site_id,
    site_name,
    report_year,
    ghg_indicator_type_id,
    indicator_name,
    @emissions,
    data_origin,
    report_date_text
)
SET emissions_text = NULLIF(TRIM(@emissions), '');

USE uralchem_db;

SELECT
    COUNT(*) AS total_rows,
    SUM(ISNULL(emissions_text)) AS missing_values,
    COUNT(emissions_text) AS filled_values
FROM emissions;

SELECT
    site_id,
    report_year,
    ghg_indicator_type_id,
    COUNT(*) AS duplicate_count
FROM emissions
GROUP BY site_id, report_year, ghg_indicator_type_id
HAVING COUNT(*) > 1;

SELECT *
FROM emissions
WHERE (site_id, report_year, ghg_indicator_type_id) IN (
    SELECT site_id, report_year, ghg_indicator_type_id
    FROM emissions
    GROUP BY site_id, report_year, ghg_indicator_type_id
    HAVING COUNT(*) > 1
)
ORDER BY site_id, report_year, ghg_indicator_type_id, raw_id;

UPDATE emissions
SET site_name = CASE
    WHEN LOWER(site_name) = 'azot' THEN 'Azot'
    WHEN LOWER(site_name) = 'pmu' THEN 'PMU'
    WHEN LOWER(site_name) = 'kckk' THEN 'KCKK'
    WHEN LOWER(site_name) = 'vmu' THEN 'VMU'
    WHEN LOWER(site_name) = 'geo npk' THEN 'GEO NPK'
    ELSE site_name
END;

DELETE e1
FROM emissions e1
JOIN emissions e2
    ON e1.site_id = e2.site_id
    AND e1.report_year = e2.report_year
    AND e1.ghg_indicator_type_id = e2.ghg_indicator_type_id
    AND e1.raw_id > e2.raw_id;

SELECT
COUNT(*) AS total_rows,
SUM(ISNULL(emissions_text)) AS missing_values,
COUNT(emissions_text) AS filled_values
FROM emissions;

SELECT site_id, report_year, ghg_indicator_type_id,
       COUNT(*) AS duplicate_count
FROM emissions
GROUP BY site_id, report_year, ghg_indicator_type_id
HAVING COUNT(*) > 1;

SELECT
    site_name,
    report_year,
    indicator_name,
    emissions_text,
    COALESCE(emissions_text, 'Нет данных') AS emissions_checked
FROM emissions
WHERE emissions_text IS NULL;

SELECT
    site_name,
    report_year,
    emissions_text,
    CONVERT(REPLACE(emissions_text, ',', '.'), DECIMAL(15,2)) AS emissions_value,
    report_date_text,
    STR_TO_DATE(report_date_text, '%d.%m.%Y') AS report_date
FROM emissions;

WITH values_data AS (
    SELECT
        site_name,
        report_year,
        indicator_name,
        CONVERT(
            REPLACE(emissions_text, ',', '.'),
            DECIMAL(15,2)
        ) AS emissions_value
    FROM emissions
    WHERE emissions_text IS NOT NULL
)
SELECT
    site_name,
    report_year,
    indicator_name,
    emissions_value
FROM values_data
WHERE emissions_value > 500000
ORDER BY emissions_value DESC;

WITH ordered_data AS (
    SELECT
        site_name,
        report_year,
        indicator_name,
        CAST(emissions_text AS DECIMAL(15,2)) AS emissions_value,
        ROW_NUMBER() OVER (
            PARTITION BY indicator_name
            ORDER BY CAST(emissions_text AS DECIMAL(15,2))
        ) AS rn,
        COUNT(*) OVER (
            PARTITION BY indicator_name
        ) AS n
    FROM emissions
    WHERE emissions_text IS NOT NULL
),
quartiles AS (
    SELECT
        indicator_name,
        MAX(CASE WHEN rn = CEIL(n * 0.25)
            THEN emissions_value END) AS q1,
        MAX(CASE WHEN rn = CEIL(n * 0.75)
            THEN emissions_value END) AS q3
    FROM ordered_data
    GROUP BY indicator_name
)
SELECT
    d.site_name,
    d.report_year,
    d.indicator_name,
    d.emissions_value,
    q.q1,
    q.q3,
    q.q3 - q.q1 AS iqr
FROM ordered_data d
JOIN quartiles q
    ON d.indicator_name = q.indicator_name
WHERE d.emissions_value < q.q1 - 1.5 * (q.q3 - q.q1)
   OR d.emissions_value > q.q3 + 1.5 * (q.q3 - q.q1)
ORDER BY d.emissions_value DESC;


SELECT
    indicator_name,
    COUNT(*) AS observations,
    AVG(CAST(emissions_text AS DECIMAL(15,2))) AS average_emissions,
    STDDEV_SAMP(CAST(emissions_text AS DECIMAL(15,2))) AS std_deviation,
    MIN(CAST(emissions_text AS DECIMAL(15,2))) AS minimum_emissions,
    MAX(CAST(emissions_text AS DECIMAL(15,2))) AS maximum_emissions
FROM emissions
GROUP BY indicator_name;

WITH ordered_data AS (
    SELECT
        indicator_name,
        CAST(emissions_text AS DECIMAL(15,2)) AS emissions_value,
        ROW_NUMBER() OVER (
            PARTITION BY indicator_name
            ORDER BY CAST(emissions_text AS DECIMAL(15,2))
        ) AS rn,
        COUNT(*) OVER (
            PARTITION BY indicator_name
        ) AS n
    FROM emissions
    WHERE emissions_text IS NOT NULL
)
SELECT
    indicator_name,
    AVG(CASE
        WHEN rn IN (FLOOR((n + 1) / 2), FLOOR((n + 2) / 2))
        THEN emissions_value
    END) AS median_emissions,
    MAX(CASE
        WHEN rn = CEIL(n * 0.25)
        THEN emissions_value
    END) AS q1,
    MAX(CASE
        WHEN rn = CEIL(n * 0.75)
        THEN emissions_value
    END) AS q3
FROM ordered_data
GROUP BY indicator_name;

WITH value_counts AS (
    SELECT
        indicator_name,
        CAST(emissions_text AS DECIMAL(15,2)) AS emissions_value,
        COUNT(*) AS frequency
    FROM emissions
    WHERE emissions_text IS NOT NULL
    GROUP BY indicator_name, emissions_value
),
ranked_values AS (
    SELECT
        indicator_name,
        emissions_value,
        frequency,
        DENSE_RANK() OVER (
            PARTITION BY indicator_name
            ORDER BY frequency DESC
        ) AS frequency_rank
    FROM value_counts
)
SELECT
    indicator_name,
    emissions_value AS mode_value,
    frequency
FROM ranked_values
WHERE frequency_rank = 1
ORDER BY indicator_name, mode_value;

WITH value_counts AS (
    SELECT
        indicator_name,
        emissions_text,
        COUNT(*) AS frequency
    FROM emissions
    WHERE emissions_text IS NOT NULL
    GROUP BY indicator_name, emissions_text
)
SELECT
    indicator_name,
    MAX(frequency) AS max_frequency,
    CASE
        WHEN MAX(frequency) = 1 THEN 'Мода отсутствует'
        ELSE 'Мода существует'
    END AS mode_status
FROM value_counts
GROUP BY indicator_name;

SELECT
    site_name,
    report_year,
    indicator_name,
    CONVERT(emissions_text, DECIMAL(15,2)) AS emissions_value,
    DENSE_RANK() OVER (
        PARTITION BY indicator_name
        ORDER BY CONVERT(emissions_text, DECIMAL(15,2)) DESC
    ) AS emissions_rank
FROM emissions
WHERE emissions_text IS NOT NULL
ORDER BY indicator_name, emissions_rank;

SELECT
    site_name,
    report_year,
    indicator_name,
    CONVERT(emissions_text, DECIMAL(15,2)) AS emissions_value,
    NTILE(4) OVER (
        PARTITION BY indicator_name
        ORDER BY CONVERT(emissions_text, DECIMAL(15,2)) DESC
    ) AS emissions_group
FROM emissions
WHERE emissions_text IS NOT NULL
ORDER BY indicator_name, emissions_group, emissions_value DESC;

SELECT
    site_name,
    report_year,
    indicator_name,
    CONVERT(emissions_text, DECIMAL(15,2)) AS emissions_value,
    LAG(CONVERT(emissions_text, DECIMAL(15,2))) OVER (
        PARTITION BY site_id, ghg_indicator_type_id
        ORDER BY report_year
    ) AS previous_year_emissions
FROM emissions
ORDER BY site_id, ghg_indicator_type_id, report_year;

SELECT
    site_name,
    report_year,
    indicator_name,
    CONVERT(emissions_text, DECIMAL(15,2)) AS emissions_value,
    AVG(CONVERT(emissions_text, DECIMAL(15,2))) OVER (
        PARTITION BY site_id, ghg_indicator_type_id
        ORDER BY report_year
        ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
    ) AS moving_average
FROM emissions
ORDER BY site_id, ghg_indicator_type_id, report_year;