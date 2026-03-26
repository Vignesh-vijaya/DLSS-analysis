WITH categorized AS (
    SELECT
        Gender,
        CASE
            WHEN [Reason For Not Eligible] IS NULL OR LTRIM(RTRIM([Reason For Not Eligible])) = '' 
                THEN 'Eligible'
            WHEN LOWER([Reason For Not Eligible]) LIKE '%age less than 10%' 
                THEN 'Age less than 10 Years'
            WHEN LOWER([Reason For Not Eligible]) LIKE '%hospitalised%' 
                THEN 'Hospitalised'
            WHEN LOWER([Reason For Not Eligible]) LIKE '%sick bedridden%' 
                THEN 'Sick Bedridden'
            ELSE 'Other Ineligible'
        END AS Category
    FROM participant_noteligibleinfo
),
with_overall AS (
    SELECT Gender, Category FROM categorized
    UNION ALL
    SELECT 'Overall' AS Gender, Category FROM categorized
),
grouped AS (
    SELECT
        Gender,
        Category,
        COUNT(*) AS n
    FROM with_overall
    GROUP BY Gender, Category
),
totals AS (
    SELECT
        Gender,
        SUM(n) AS total_n
    FROM grouped
    GROUP BY Gender
)
SELECT 
    g.Gender,
    SUM(CASE WHEN Category = 'Age less than 10 Years' THEN n ELSE 0 END) AS [Age less than 10 Years],
    SUM(CASE WHEN Category = 'Hospitalised' THEN n ELSE 0 END) AS [Hospitalised],
    SUM(CASE WHEN Category = 'Sick Bedridden' THEN n ELSE 0 END) AS [Sick Bedridden],
    SUM(CASE WHEN Category = 'Eligible' THEN n ELSE 0 END) AS [Eligible],
    SUM(CASE WHEN Category = 'Other Ineligible' THEN n ELSE 0 END) AS [Other Ineligible],
    t.total_n AS [Total]
FROM grouped g
JOIN totals t ON g.Gender = t.Gender
GROUP BY g.Gender, t.total_n
ORDER BY g.Gender;
