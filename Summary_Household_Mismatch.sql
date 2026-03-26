USE DLSS;

WITH Actual_Counts AS (
    -- Actual people found per Household
    SELECT 
        [Household ID],
        COUNT(*) AS Actual_Found
    FROM (
        SELECT [Household ID] FROM participant_info
        UNION ALL
        SELECT [Household ID] FROM participant_noteligibleinfo
    ) t
    GROUP BY [Household ID]
)

SELECT 
    h.State,
    h.Cluster,

    -- Household count
    COUNT(DISTINCT h.[Household ID]) AS [Total Households],

    -- Expected population (Household sheet)
    SUM(h.[No of Family Members]) AS [Expected Population],

    -- Actual population (Eligible + Ineligible)
    SUM(COALESCE(ac.Actual_Found, 0)) AS [Actual Population Found],

    -- Difference
    SUM(h.[No of Family Members]) 
      - SUM(COALESCE(ac.Actual_Found, 0)) AS [Population Difference],

    -- Status flag
    CASE 
        WHEN SUM(h.[No of Family Members]) 
             = SUM(COALESCE(ac.Actual_Found, 0))
            THEN 'Match'
        WHEN SUM(h.[No of Family Members]) 
             > SUM(COALESCE(ac.Actual_Found, 0))
            THEN 'Missing Members'
        ELSE 'Extra Members Found'
    END AS [Cluster Status]

FROM 
    Households h
LEFT JOIN 
    Actual_Counts ac 
    ON h.[Household ID] = ac.[Household ID]

WHERE 
    h.State IN ('Bihar', 'Kerala', 'Kerala-1')

GROUP BY 
    h.State,
    h.Cluster

ORDER BY 
    h.State,
    h.Cluster;
