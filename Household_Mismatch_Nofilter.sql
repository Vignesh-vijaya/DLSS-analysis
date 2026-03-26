USE DLSS;

WITH Actual_Counts AS (
    -- 1. Calculate how many people are actually in the 2 data sheets per Household
    SELECT 
        [Household ID],
        SUM(In_Eligible) AS Count_Eligible,
        SUM(In_Ineligible) AS Count_Ineligible
    FROM (
        -- Count from Eligible Table
        SELECT 
            [Household ID], 
            1 AS In_Eligible, 
            0 AS In_Ineligible 
        FROM participant_info

        UNION ALL

        -- Count from Ineligible Table
        SELECT 
            [Household ID], 
            0 AS In_Eligible, 
            1 AS In_Ineligible 
        FROM participant_noteligibleinfo
    ) AS combined_data
    GROUP BY [Household ID]
)

SELECT 
    h.State,                               -- ✅ State added to output
    h.[Household ID],
    h.Cluster,
    
    -- 1. The Target Number (from Household Sheet)
    h.[No of Family Members] AS [Expected Total (Household Sheet)],

    -- 2. The Actual Found (Sum of Eligible + Ineligible)
    COALESCE(ac.Count_Eligible, 0) 
      + COALESCE(ac.Count_Ineligible, 0) AS [Actual Total Found],

    -- 3. Detailed Breakdown
    COALESCE(ac.Count_Eligible, 0) AS [Found in Eligible],
    COALESCE(ac.Count_Ineligible, 0) AS [Found in Ineligible],

    -- 4. Status Check (Difference)
    CASE 
        WHEN h.[No of Family Members] 
             = (COALESCE(ac.Count_Eligible, 0) + COALESCE(ac.Count_Ineligible, 0))
            THEN 'Match'
        WHEN h.[No of Family Members] 
             > (COALESCE(ac.Count_Eligible, 0) + COALESCE(ac.Count_Ineligible, 0))
            THEN 'Missing Members'
        ELSE 'Extra Members Found'
    END AS [Status],

    -- 5. Exact discrepancy number
    h.[No of Family Members] 
      - (COALESCE(ac.Count_Eligible, 0) + COALESCE(ac.Count_Ineligible, 0)) 
      AS [Missing Count]

FROM 
    Households h
LEFT JOIN 
    Actual_Counts ac 
    ON h.[Household ID] = ac.[Household ID]

ORDER BY 
    h.State,
    h.Cluster,
    h.[Household ID];
