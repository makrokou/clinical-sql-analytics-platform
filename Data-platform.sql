-- ================================================================
-- Clinical Data Intelligence Platform
--   1. KPIs & EXECUTIVE SUMMARY
--   2. DATA QUALITY & DATA MANAGEMENT
--   3. EXPLORATORY / BASIC QUERIES
--   4. CLINICAL RISK ANALYSIS
--   5. BUSINESS INTELLIGENCE (Churn, Retention, Workload, Trends)
--   6. ADVANCED SQL TECHNIQUES (Window Functions, Statistics, CTEs)
-- ================================================================


-- ################################################################
-- 1. KPIs & EXECUTIVE SUMMARY
-- Τα νούμερα-κλειδιά που θα έβλεπες στην κορυφή ενός dashboard.
-- ################################################################

-- KPI-1: Βασικά στατιστικά συστήματος (Total Patients, Duplicates,
--        Missing Values, Avg CD4, Avg Age) -- ένα query, 5 KPIs
SELECT
    (SELECT COUNT(*) FROM patients)              AS total_patients,
    (SELECT COUNT(*) FROM v_duplicate_patients)   AS duplicate_patients,
    (SELECT COUNT(*) FROM v_missing_values)       AS missing_value_rows,
    (SELECT ROUND(AVG(cd4), 1) FROM laboratory)   AS avg_cd4,
    (SELECT ROUND(AVG(
        (julianday('now') - julianday(birth_date)) / 365.25
    ), 1) FROM patients)                          AS avg_age;

-- KPI-2: Ποσοστιαία κατανομή κλινικού κινδύνου (% Severe/Moderate/Normal)
WITH risk_categories AS (
    SELECT
        p.patient_id, vl.cd4,
        CASE
            WHEN vl.cd4 IS NULL THEN 'No Data'
            WHEN vl.cd4 < 200  THEN 'Severe Risk'
            WHEN vl.cd4 < 500  THEN 'Moderate Risk'
            ELSE 'Normal'
        END AS risk_level
    FROM patients p
    LEFT JOIN v_latest_lab vl ON p.patient_id = vl.patient_id
)
SELECT risk_level, COUNT(*) AS num_patients,
       ROUND(100.0 * COUNT(*) / (SELECT COUNT(*) FROM patients), 1) AS pct_of_total
FROM risk_categories
GROUP BY risk_level
ORDER BY num_patients DESC;

-- KPI-3: Median CD4 (πιο ανθεκτικό στατιστικό μέτρο από τον μέσο όρο)
WITH ordered AS (
    SELECT cd4,
           ROW_NUMBER() OVER (ORDER BY cd4) AS rn,
           COUNT(*) OVER () AS total
    FROM laboratory
)
SELECT ROUND(AVG(cd4), 1) AS median_cd4
FROM ordered
WHERE rn IN ((total + 1) / 2, (total + 2) / 2);


-- ################################################################
-- 2. DATA QUALITY & DATA MANAGEMENT
-- Ελεγχοι ποιότητας δεδομένων.
-- ################################################################

-- DQ-1: Πιθανά duplicate εγγραφές ασθενών
SELECT * FROM v_duplicate_patients;

-- DQ-2: Ασθενείς με ελλιπή στοιχεία (missing values)
SELECT * FROM v_missing_values;

-- DQ-3: Data Completeness Score ανά ασθενή -- πόσο "πλήρης" είναι ο φάκελος
SELECT
    p.patient_id, p.first_name, p.last_name,
    CASE WHEN p.city IS NOT NULL AND p.city != '' THEN 1 ELSE 0 END AS has_city,
    CASE WHEN EXISTS (SELECT 1 FROM visits v WHERE v.patient_id = p.patient_id) THEN 1 ELSE 0 END AS has_visit,
    CASE WHEN EXISTS (SELECT 1 FROM laboratory l WHERE l.patient_id = p.patient_id) THEN 1 ELSE 0 END AS has_lab,
    CASE WHEN EXISTS (SELECT 1 FROM medications m WHERE m.patient_id = p.patient_id) THEN 1 ELSE 0 END AS has_med,
    (
        CASE WHEN p.city IS NOT NULL AND p.city != '' THEN 1 ELSE 0 END +
        CASE WHEN EXISTS (SELECT 1 FROM visits v WHERE v.patient_id = p.patient_id) THEN 1 ELSE 0 END +
        CASE WHEN EXISTS (SELECT 1 FROM laboratory l WHERE l.patient_id = p.patient_id) THEN 1 ELSE 0 END +
        CASE WHEN EXISTS (SELECT 1 FROM medications m WHERE m.patient_id = p.patient_id) THEN 1 ELSE 0 END
    ) AS completeness_score
FROM patients p
ORDER BY completeness_score ASC
LIMIT 20;

-- DQ-4: Συσχέτιση ελλιπών δεδομένων με κλινικά αποτελέσματα
--       (μήπως η κακή καταγραφή κρύβει πρόβλημα παρακολούθησης;)
WITH patient_data_quality AS (
    SELECT
        patient_id,
        CASE WHEN city IS NULL OR city = '' THEN 'Missing Data' ELSE 'Complete Data' END AS data_status
    FROM patients
)
SELECT
    pdq.data_status,
    COUNT(DISTINCT pdq.patient_id) AS num_patients,
    ROUND(AVG(l.cd4), 1) AS avg_cd4,
    ROUND(AVG(l.viral_load), 1) AS avg_viral_load
FROM patient_data_quality pdq
LEFT JOIN laboratory l ON l.patient_id = pdq.patient_id
GROUP BY pdq.data_status;

-- DQ-5: Ασθενείς χωρίς καμία εργαστηριακή εξέταση (κενό στα δεδομένα)
SELECT p.patient_id, p.first_name, p.last_name
FROM patients p
LEFT JOIN laboratory l ON p.patient_id = l.patient_id
WHERE l.lab_id IS NULL;


-- ################################################################
-- 3. EXPLORATORY / BASIC QUERIES
-- Πρώτο επίπεδο εξερεύνησης δεδομένων -- filters, aggregations, joins.
-- ################################################################

-- EDA-1: Άνδρες ασθενείς από την Αθήνα
SELECT patient_id, first_name, last_name, birth_date
FROM patients
WHERE gender = 'M' AND city = 'Αθήνα';

-- EDA-2: Νεότεροι ασθενείς (γεννημένοι μετά το 1990)
SELECT patient_id, first_name, last_name, birth_date
FROM patients
WHERE birth_date > '1990-01-01'
ORDER BY birth_date DESC;

-- EDA-3: Μέσος όρος CD4 ανά φύλο
SELECT p.gender,
       ROUND(AVG(l.cd4), 1) AS avg_cd4,
       COUNT(*) AS num_tests
FROM patients p
JOIN laboratory l ON p.patient_id = l.patient_id
GROUP BY p.gender;

-- EDA-4: Πλήθος ασθενών ανά πόλη
SELECT city, COUNT(*) AS num_patients
FROM patients
WHERE city IS NOT NULL AND city != ''
GROUP BY city
ORDER BY num_patients DESC;

-- EDA-5: Γιατροί με περισσότερες από 20 επισκέψεις
SELECT doctor, COUNT(*) AS total_visits
FROM visits
GROUP BY doctor
HAVING COUNT(*) > 20
ORDER BY total_visits DESC;

-- EDA-6: Μέση δοσολογία ανά φάρμακο
SELECT medication_name,
       COUNT(*) AS prescriptions,
       ROUND(AVG(dosage_mg), 1) AS avg_dosage_mg
FROM medications
GROUP BY medication_name
ORDER BY prescriptions DESC;

-- EDA-7: Πλήρες ιστορικό ενός συγκεκριμένου ασθενή (multi-table JOIN)
SELECT p.first_name, p.last_name,
       v.visit_date, v.visit_type,
       l.test_date, l.cd4, l.viral_load,
       m.medication_name, m.start_date
FROM patients p
LEFT JOIN visits v      ON p.patient_id = v.patient_id
LEFT JOIN laboratory l  ON p.patient_id = l.patient_id
LEFT JOIN medications m ON p.patient_id = m.patient_id
WHERE p.patient_id = 1;

-- EDA-8: Top 5 ασθενείς με τις περισσότερες επισκέψεις
SELECT patient_id, first_name, last_name, visit_count
FROM (
    SELECT p.patient_id, p.first_name, p.last_name,
           COUNT(v.visit_id) AS visit_count
    FROM patients p
    JOIN visits v ON p.patient_id = v.patient_id
    GROUP BY p.patient_id
) sub
ORDER BY visit_count DESC
LIMIT 5;


-- ################################################################
-- 4. CLINICAL RISK ANALYSIS
-- Ερωτήματα που εντοπίζουν κλινικό κίνδυνο και κενά στη φροντίδα.
-- ################################################################

-- RISK-1: Ασθενείς με CD4 κάτω από τον γενικό μέσο όρο
SELECT DISTINCT p.patient_id, p.first_name, p.last_name, l.cd4
FROM patients p
JOIN laboratory l ON p.patient_id = l.patient_id
WHERE l.cd4 < (SELECT AVG(cd4) FROM laboratory)
ORDER BY l.cd4 ASC;

-- RISK-2: Πτώση CD4 > 20% μεταξύ διαδοχικών εξετάσεων (early-warning signal)
WITH cd4_with_prev AS (
    SELECT
        patient_id, test_date, cd4,
        LAG(cd4) OVER (PARTITION BY patient_id ORDER BY test_date) AS prev_cd4
    FROM laboratory
)
SELECT
    c.patient_id, p.first_name, p.last_name,
    c.prev_cd4, c.cd4 AS current_cd4,
    ROUND(100.0 * (c.cd4 - c.prev_cd4) / c.prev_cd4, 1) AS pct_change
FROM cd4_with_prev c
JOIN patients p ON p.patient_id = c.patient_id
WHERE c.prev_cd4 IS NOT NULL
  AND (c.cd4 - c.prev_cd4) < 0
  AND ABS(100.0 * (c.cd4 - c.prev_cd4) / c.prev_cd4) > 20
ORDER BY pct_change ASC;

-- RISK-3: High-risk ασθενείς (CD4 < 200) ΧΩΡΙΣ ενεργό φάρμακο -- το πιο
--         κρίσιμο εύρημα: κενό στη φροντίδα που χρειάζεται άμεση δράση
WITH high_risk AS (
    SELECT patient_id, cd4 FROM v_latest_lab WHERE cd4 < 200
),
active_meds AS (
    SELECT DISTINCT patient_id
    FROM medications
    WHERE end_date >= (SELECT MAX(test_date) FROM laboratory)
)
SELECT
    hr.patient_id, p.first_name, p.last_name, hr.cd4
FROM high_risk hr
JOIN patients p ON p.patient_id = hr.patient_id
LEFT JOIN active_meds am ON am.patient_id = hr.patient_id
WHERE am.patient_id IS NULL
ORDER BY hr.cd4 ASC;

-- RISK-4: Treatment Adherence Gaps -- κενά > 30 ημέρες ανάμεσα σε
--         διαδοχικές συνταγές (πιθανή διακοπή θεραπείας)
WITH med_ordered AS (
    SELECT
        patient_id, medication_name, start_date, end_date,
        LEAD(start_date) OVER (PARTITION BY patient_id ORDER BY start_date) AS next_start
    FROM medications
)
SELECT
    m.patient_id, p.first_name, p.last_name,
    m.medication_name, m.end_date AS treatment_ended,
    m.next_start AS next_treatment_started,
    CAST(julianday(m.next_start) - julianday(m.end_date) AS INTEGER) AS gap_days
FROM med_ordered m
JOIN patients p ON p.patient_id = m.patient_id
WHERE m.next_start IS NOT NULL
  AND julianday(m.next_start) - julianday(m.end_date) > 30
ORDER BY gap_days DESC;

-- RISK-5: Viral Suppression Rate ανά πόλη vs εθνικός μέσος όρος
WITH city_stats AS (
    SELECT
        p.city,
        COUNT(*) AS total_tests,
        SUM(CASE WHEN l.viral_load = 0 THEN 1 ELSE 0 END) AS suppressed_tests
    FROM patients p
    JOIN laboratory l ON p.patient_id = l.patient_id
    WHERE p.city IS NOT NULL AND p.city != ''
    GROUP BY p.city
),
national AS (
    SELECT ROUND(100.0 * SUM(CASE WHEN viral_load = 0 THEN 1 ELSE 0 END) / COUNT(*), 1) AS national_rate
    FROM laboratory
)
SELECT
    cs.city, cs.total_tests,
    ROUND(100.0 * cs.suppressed_tests / cs.total_tests, 1) AS city_suppression_rate,
    n.national_rate,
    ROUND(100.0 * cs.suppressed_tests / cs.total_tests - n.national_rate, 1) AS diff_from_national
FROM city_stats cs, national n
ORDER BY city_suppression_rate DESC;

-- RISK-6: Κατανομή & μέσος CD4 ανά ηλικιακή ομάδα
WITH patient_age AS (
    SELECT
        patient_id,
        CAST((julianday('now') - julianday(birth_date)) / 365.25 AS INTEGER) AS age
    FROM patients
),
age_band AS (
    SELECT
        patient_id,
        CASE
            WHEN age < 30 THEN '<30'
            WHEN age BETWEEN 30 AND 44 THEN '30-44'
            WHEN age BETWEEN 45 AND 59 THEN '45-59'
            ELSE '60+'
        END AS band
    FROM patient_age
)
SELECT
    ab.band,
    COUNT(DISTINCT ab.patient_id) AS num_patients,
    ROUND(AVG(l.cd4), 1) AS avg_cd4
FROM age_band ab
LEFT JOIN laboratory l ON l.patient_id = ab.patient_id
GROUP BY ab.band
ORDER BY ab.band;


-- ################################################################
-- 5. BUSINESS INTELLIGENCE
-- Ερωτήματα-management: ποιος φεύγει, πού χάνουμε πόρους, τάσεις.
-- ################################################################

-- BI-1: Churn / Dropout Detection -- ασθενείς χωρίς επίσκεψη > 180 ημέρες
WITH dataset_reference_date AS (
    SELECT MAX(visit_date) AS ref_date FROM visits
),
last_visit_per_patient AS (
    SELECT patient_id, MAX(visit_date) AS last_visit
    FROM visits
    GROUP BY patient_id
)
SELECT
    p.patient_id, p.first_name, p.last_name, lv.last_visit,
    CAST(julianday(r.ref_date) - julianday(lv.last_visit) AS INTEGER) AS days_since_last_visit
FROM patients p
JOIN last_visit_per_patient lv ON lv.patient_id = p.patient_id
CROSS JOIN dataset_reference_date r
WHERE julianday(r.ref_date) - julianday(lv.last_visit) > 180
ORDER BY days_since_last_visit DESC;

-- BI-2: Cohort Retention Analysis -- classic "retention curve"
WITH first_visit AS (
    SELECT patient_id, MIN(visit_date) AS first_visit_date
    FROM visits
    GROUP BY patient_id
),
cohorts AS (
    SELECT patient_id, strftime('%Y-%m', first_visit_date) AS cohort_month
    FROM first_visit
),
visits_with_cohort AS (
    SELECT
        v.patient_id, c.cohort_month,
        strftime('%Y-%m', v.visit_date) AS visit_month,
        (CAST(strftime('%Y', v.visit_date) AS INTEGER) - CAST(substr(c.cohort_month,1,4) AS INTEGER)) * 12
        + (CAST(strftime('%m', v.visit_date) AS INTEGER) - CAST(substr(c.cohort_month,6,2) AS INTEGER)) AS month_offset
    FROM visits v
    JOIN cohorts c ON c.patient_id = v.patient_id
)
SELECT cohort_month, month_offset, COUNT(DISTINCT patient_id) AS active_patients
FROM visits_with_cohort
WHERE month_offset >= 0
GROUP BY cohort_month, month_offset
ORDER BY cohort_month, month_offset;

-- BI-3: Doctor Workload Imbalance -- resource planning
WITH doctor_load AS (
    SELECT doctor, COUNT(*) AS total_visits,
           COUNT(DISTINCT patient_id) AS unique_patients
    FROM visits
    GROUP BY doctor
),
avg_load AS (
    SELECT AVG(total_visits) AS avg_visits FROM doctor_load
)
SELECT
    dl.doctor, dl.total_visits, dl.unique_patients,
    ROUND(al.avg_visits, 1) AS team_average,
    ROUND(100.0 * (dl.total_visits - al.avg_visits) / al.avg_visits, 1) AS pct_diff_from_average
FROM doctor_load dl
CROSS JOIN avg_load al
ORDER BY pct_diff_from_average DESC;

-- BI-4: Monthly Visit Trend -- time series για line chart
SELECT
    strftime('%Y-%m', visit_date) AS month,
    COUNT(*) AS total_visits,
    COUNT(DISTINCT patient_id) AS unique_patients
FROM visits
GROUP BY month
ORDER BY month;

-- BI-5: Cumulative Patient Growth -- classic "growth chart"
WITH first_visit AS (
    SELECT patient_id, MIN(visit_date) AS first_visit_date
    FROM visits
    GROUP BY patient_id
),
monthly_new AS (
    SELECT strftime('%Y-%m', first_visit_date) AS month, COUNT(*) AS new_patients
    FROM first_visit
    GROUP BY month
)
SELECT month, new_patients,
       SUM(new_patients) OVER (ORDER BY month) AS cumulative_patients
FROM monthly_new
ORDER BY month;

-- BI-6: Year-over-Year σύγκριση μέσου CD4
SELECT
    strftime('%Y', test_date) AS year,
    COUNT(*) AS num_tests,
    ROUND(AVG(cd4), 1) AS avg_cd4,
    ROUND(AVG(cd4), 1) - LAG(ROUND(AVG(cd4), 1)) OVER (ORDER BY strftime('%Y', test_date)) AS change_from_prev_year
FROM laboratory
GROUP BY year
ORDER BY year;

-- BI-7: Ασθενείς με επισκέψεις πάνω από τον μέσο όρο (engagement)
SELECT p.patient_id, p.first_name, p.last_name,
       (SELECT COUNT(*) FROM visits v WHERE v.patient_id = p.patient_id) AS visit_count
FROM patients p
WHERE (SELECT COUNT(*) FROM visits v WHERE v.patient_id = p.patient_id) >
      (SELECT AVG(cnt) FROM (SELECT COUNT(*) AS cnt FROM visits GROUP BY patient_id))
ORDER BY visit_count DESC;

-- BI-8: Κατάταξη ασθενών ανά πόλη βάσει πλήθους επισκέψεων (RANK)
SELECT p.city, p.patient_id, p.first_name, p.last_name,
       COUNT(v.visit_id) AS total_visits,
       RANK() OVER (PARTITION BY p.city ORDER BY COUNT(v.visit_id) DESC) AS rank_in_city
FROM patients p
JOIN visits v ON p.patient_id = v.patient_id
GROUP BY p.patient_id;


-- ################################################################
-- 6. ADVANCED SQL TECHNIQUES
-- Στατιστικές μέθοδοι & τεχνικές που ξεχωρίζουν σε παρουσίαση.
-- ################################################################

-- ADV-1: Statistical Outlier Detection (Z-score) -- SQLite δεν έχει
--        built-in STDEV, το υπολογίζουμε χειροκίνητα
WITH stats AS (
    SELECT
        AVG(cd4) AS mean_cd4,
        SQRT(AVG(cd4 * cd4) - AVG(cd4) * AVG(cd4)) AS stddev_cd4
    FROM laboratory
)
SELECT
    l.lab_id, l.patient_id, p.first_name, p.last_name, l.cd4,
    ROUND(s.mean_cd4, 1) AS population_mean,
    ROUND((l.cd4 - s.mean_cd4) / s.stddev_cd4, 2) AS z_score
FROM laboratory l
JOIN patients p ON p.patient_id = l.patient_id
CROSS JOIN stats s
WHERE ABS((l.cd4 - s.mean_cd4) / s.stddev_cd4) > 2
ORDER BY ABS((l.cd4 - s.mean_cd4) / s.stddev_cd4) DESC;

-- ADV-2: NTILE Quartiles -- ποιο 25% χρειάζεται προτεραιότητα
WITH latest_cd4 AS (
    SELECT patient_id, cd4 FROM v_latest_lab
)
SELECT patient_id, cd4, NTILE(4) OVER (ORDER BY cd4) AS quartile
FROM latest_cd4
ORDER BY quartile, cd4;