USE DLSS;

WITH Actual_Counts AS (
    SELECT 
        LTRIM(RTRIM([Household ID])) AS [Household ID],
        SUM(In_Eligible)   AS Count_Eligible,
        SUM(In_Ineligible) AS Count_Ineligible
    FROM (
        -- Eligible
        SELECT 
            LTRIM(RTRIM([Household ID])) AS [Household ID],
            1 AS In_Eligible,
            0 AS In_Ineligible
        FROM participant_info

        UNION ALL

        -- Ineligible
        SELECT 
            LTRIM(RTRIM([Household ID])) AS [Household ID],
            0 AS In_Eligible,
            1 AS In_Ineligible
        FROM participant_noteligibleinfo
    ) AS combined_data
    GROUP BY LTRIM(RTRIM([Household ID]))
)

SELECT 
    LTRIM(RTRIM(h.State)) AS State,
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

FROM 
    Households h
LEFT JOIN 
    Actual_Counts ac 
    ON LTRIM(RTRIM(h.[Household ID])) = ac.[Household ID]

WHERE 
    LTRIM(RTRIM(h.State)) = 'Madhya Pradesh-1'
    OR LTRIM(RTRIM(h.State)) LIKE 'JK%'

ORDER BY 
    LTRIM(RTRIM(h.State)),
    h.Cluster,
    h.[Household ID];
