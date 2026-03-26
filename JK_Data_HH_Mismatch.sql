USE DLSS;

WITH JK_Households AS (
    -- Get Household IDs that belong to JK (from participant tables)
    SELECT DISTINCT [Household ID]
    FROM participant_info
    WHERE LTRIM(RTRIM(state)) LIKE 'JK%'

    UNION

    SELECT DISTINCT [Household ID]
    FROM participant_noteligibleinfo
    WHERE LTRIM(RTRIM(state)) LIKE 'JK%'
),

Actual_Counts AS (
    SELECT 
        [Household ID],
        SUM(In_Eligible)   AS Count_Eligible,
        SUM(In_Ineligible) AS Count_Ineligible
    FROM (
        SELECT [Household ID], 1 AS In_Eligible, 0 AS In_Ineligible
        FROM participant_info

        UNION ALL

        SELECT [Household ID], 0 AS In_Eligible, 1 AS In_Ineligible
        FROM participant_noteligibleinfo
    ) x
    GROUP BY [Household ID]
)

SELECT 
    'JK' AS State,
    h.[Household ID],
    h.Cluster,

    h.[No of Family Members] AS [Expected Total (Household Sheet)],

    COALESCE(ac.Count_Eligible, 0) 
      + COALESCE(ac.Count_Ineligible, 0) AS [Actual Total Found],

    COALESCE(ac.Count_Eligible, 0)   AS [Found in Eligible],
    COALESCE(ac.Count_Ineligible, 0) AS [Found in Ineligible],

    CASE 
        WHEN h.[No of Family Members] 
             = (COALESCE(ac.Count_Eligible, 0) + COALESCE(ac.Count_Ineligible, 0))
            THEN 'Match'
        WHEN h.[No of Family Members] 
             > (COALESCE(ac.Count_Eligible, 0) + COALESCE(ac.Count_Ineligible, 0))
            THEN 'Missing Members'
        ELSE 'Extra Members Found'
    END AS [Status],

    h.[No of Family Members] 
      - (COALESCE(ac.Count_Eligible, 0) + COALESCE(ac.Count_Ineligible, 0)) 
      AS [Missing Count]

FROM Households h
JOIN JK_Households jk
  ON h.[Household ID] = jk.[Household ID]
LEFT JOIN Actual_Counts ac
  ON h.[Household ID] = ac.[Household ID]

ORDER BY 
    h.Cluster,
    h.[Household ID];
