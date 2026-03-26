USE DLSS;

-- ============================================================
-- Step 1: Materialize joined into a temp table (runs ONCE)
-- ============================================================
IF OBJECT_ID('tempdb..#joined') IS NOT NULL DROP TABLE #joined;

SELECT 
    p.PID, 
    p.cluster, 
    p.[Ready to Participant], 
    p.[Consent], 
    p.[Interview Status], 
    p.[Eligible by Interview], 
    p.[Eligible by Xray], 
    p.[Eligible by Cy-TB], 
    p.[Is Eligible], 
    p.[Reason For Non Participation], 
    p.[Reason For Non Participation Other], 
    n.[Reason For Not Eligible], 
    x.[x-ray uploaded date], 
    x.[Date of assessment(MO)], 
    x.[Date of assessment(TELE)], 
    x.[Overall impression (MO)], 
    x.[Overall impression (TELE)], 
    c.[1st sample Received Date], 
    c.[Date of Report(1st)], 
    c.[MTB(1st)],
    c.[Rifampicin resistance(1st)],
    c.[Send Date(2nd)], 
    c.[Received Date(2nd)], 
    c.[Status(2nd)], 
    c.[Smear microscopy result(2nd)], 
    c.[Culture result(2nd)], 
    c.[Send Date(3rd)], 
    c.[Received Date(3rd)], 
    c.[Status(3rd)], 
    c.[Smear microscopy result(3rd)], 
    c.[Culture result(3rd)], 
    c.[MTB(3rd)],
    c.[Rifampicin resistance(3rd)]

INTO #joined

FROM dbo.participant_info p 

LEFT JOIN dbo.participant_noteligibleinfo n 
    ON p.PID = n.PID 

LEFT JOIN (
    SELECT *, 
           ROW_NUMBER() OVER (PARTITION BY participant_id ORDER BY [x-ray uploaded date] DESC) AS rn
    FROM dbo.xray_details
) x 
    ON p.PID = x.participant_id AND x.rn = 1

LEFT JOIN (
    SELECT *, 
           ROW_NUMBER() OVER (PARTITION BY participant_id ORDER BY [1st sample Received Date] DESC) AS rn
    FROM dbo.cdstdetail
) c 
    ON p.PID = c.participant_id AND c.rn = 1

WHERE p.cluster NOT IN ('Pilot Cluster', 'Thiruvallaur City');

-- ============================================================
-- Step 2: Index the temp table for fast counts
-- ============================================================
CREATE INDEX IX_joined_pid        ON #joined (PID);
CREATE INDEX IX_joined_rtp        ON #joined ([Ready to Participant], [Interview Status]);
CREATE INDEX IX_joined_consent    ON #joined ([Consent]);
CREATE INDEX IX_joined_interview  ON #joined ([Interview Status]);
CREATE INDEX IX_joined_xray       ON #joined ([x-ray uploaded date], [Date of assessment(MO)], [Date of assessment(TELE)]);
CREATE INDEX IX_joined_impression ON #joined ([Overall impression (MO)], [Overall impression (TELE)]);
CREATE INDEX IX_joined_iseligible ON #joined ([Is Eligible], [Eligible by Interview], [Eligible by Xray], [Eligible by Cy-TB]);
CREATE INDEX IX_joined_mtb1       ON #joined ([MTB(1st)], [Date of Report(1st)], [1st sample Received Date]);
CREATE INDEX IX_joined_mtb3       ON #joined ([MTB(3rd)], [Received Date(3rd)]);
CREATE INDEX IX_joined_smear2     ON #joined ([Smear microscopy result(2nd)], [Culture result(2nd)], [Status(2nd)]);
CREATE INDEX IX_joined_smear3     ON #joined ([Smear microscopy result(3rd)], [Culture result(3rd)], [Status(3rd)]);
CREATE INDEX IX_joined_send2      ON #joined ([Send Date(2nd)], [Received Date(2nd)]);
CREATE INDEX IX_joined_send3      ON #joined ([Send Date(3rd)], [Received Date(3rd)]);

-- ============================================================
-- Step 3: All CTEs now read from #joined (fast, no re-execution)
-- ============================================================
WITH

total_enum AS (
    SELECT COUNT(*) AS cnt 
    FROM (
        SELECT PID FROM dbo.participant_info p 
        WHERE p.cluster NOT IN ('Pilot Cluster', 'Thiruvallaur City')
        UNION 
        SELECT PID FROM dbo.participant_noteligibleinfo n 
        WHERE n.cluster NOT IN ('Pilot Cluster', 'Thiruvallaur City')
    ) t
),

ineligible AS (
    SELECT COUNT(*) AS cnt 
    FROM dbo.participant_noteligibleinfo n 
    WHERE n.cluster NOT IN ('Pilot Cluster', 'Thiruvallaur City') 
),

ineligible_reasons AS (
    SELECT 
        [Reason For Not Eligible] AS reason, 
        COUNT(*) AS cnt 
    FROM dbo.participant_noteligibleinfo n 
    WHERE n.cluster NOT IN ('Pilot Cluster', 'Thiruvallaur City') 
    GROUP BY [Reason For Not Eligible]
),

eligible AS (
    SELECT COUNT(*) AS cnt 
    FROM #joined
),

rtp_yes AS (
    SELECT COUNT(*) AS cnt 
    FROM #joined 
    WHERE ([Ready to Participant] = 'Yes') 
        OR ([Ready to Participant] IS NULL AND [Interview Status] IN ('Completed', 'Partially Completed')) 
        OR ([Ready to Participant] = 'No' AND [Interview Status] IN ('Completed', 'Partially Completed'))
),

rtp_no AS (
    SELECT COUNT(*) AS cnt 
    FROM #joined 
    WHERE 
        [Ready to Participant] = 'No'
        AND ([Interview Status] NOT IN ('Completed', 'Partially Completed') 
             OR [Interview Status] IS NULL)
),

rtp_no_reasons AS (
    SELECT reason_category, COUNT(*) AS cnt
    FROM (
        SELECT 
            CASE 
                WHEN LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%out of station%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%not available%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%out of town%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%out of country%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%study in outstation%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%work in chennai%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%not available in the household during the survey period%'
                THEN 'Not available / Out of station'

                WHEN LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%tomorrow%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%will come%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%visit later%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%come later%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%after few hours%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%evening%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%sunday%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%ask my husband%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%he will come%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%busy now will visit%'
                THEN 'Will participate later'

                WHEN LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%ill%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%sick%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%health%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%hospitalised%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%bedridden%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%paralys%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%handicapped%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%disability%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%amput%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%blind%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%mentally%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%old%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%cannot walk%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%not able to walk%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%physically%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%bed sick%'
                THEN 'Health / Disability / Age'

                WHEN LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%refused%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%not willing%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%not interested%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%don%t want%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%opposed%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%she is not willing%'
                THEN 'Refused / Not willing'

                WHEN LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%pregnan%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%lactat%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%breastfeed%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%periods%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%mother of new born%'
                THEN 'Pregnancy / Lactation'

                WHEN LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%locked%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%pid%exhausted%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%phc unable%'
                THEN 'Logistical (locked, no PID, etc.)'

                WHEN LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%below 10%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%not older than 10%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%age below%'
                THEN 'Too young (<10 years)'

                WHEN LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%work%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%busy%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%duty%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%exam%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%school%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%vacation%'
                     OR LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%tour%'
                THEN 'Work / Education / Busy'

                WHEN LOWER(COALESCE(NULLIF([Reason For Non Participation], 'Others (please specify)'), [Reason For Non Participation Other], '')) LIKE '%hostel%'
                THEN 'Living in hostel'

                ELSE 'Other / Unclassified'
            END AS reason_category
        FROM #joined
        WHERE [Ready to Participant] = 'No'
          AND ([Interview Status] NOT IN ('Completed', 'Partially Completed') 
               OR [Interview Status] IS NULL)
    ) t
    GROUP BY reason_category
),

consent AS (
    SELECT 'Consent: Yes' AS metric, COUNT(*) AS cnt FROM #joined WHERE Consent = 'Yes' 
    UNION ALL 
    SELECT 'Consent: No', COUNT(*) FROM #joined WHERE Consent = 'No' 
    UNION ALL 
    SELECT 'Consent: Blank', COUNT(*) FROM #joined WHERE Consent IS NULL OR LTRIM(RTRIM(Consent)) = ''
),

interview AS (
    SELECT 'Interview: Completed' AS metric, COUNT(*) AS cnt FROM #joined WHERE [Interview Status] = 'Completed' 
    UNION ALL 
    SELECT 'Interview: Partially Completed', COUNT(*) FROM #joined WHERE [Interview Status] = 'Partially Completed' 
    UNION ALL 
    SELECT 'Interview: Not Started', COUNT(*) FROM #joined WHERE [Interview Status] = 'Not Started'
),

xray AS (
    SELECT COUNT(*) AS cnt FROM #joined WHERE [x-ray uploaded date] IS NOT NULL
),

xray_breakdown AS (
    SELECT 
        SUM(CASE WHEN [Date of assessment(MO)] IS NOT NULL AND [Date of assessment(TELE)] IS NULL THEN 1 ELSE 0 END)        AS xray_mo_only,
        SUM(CASE WHEN [Date of assessment(TELE)] IS NOT NULL AND [Date of assessment(MO)] IS NULL THEN 1 ELSE 0 END)        AS xray_tele_only,
        SUM(CASE WHEN [Date of assessment(MO)] IS NOT NULL AND [Date of assessment(TELE)] IS NOT NULL THEN 1 ELSE 0 END)    AS xray_mo_and_tele,
        SUM(CASE WHEN [Overall impression (MO)] = 'Abnormal' THEN 1 ELSE 0 END)                                             AS mo_abnormal,
        SUM(CASE WHEN [Overall impression (MO)] = 'Normal' THEN 1 ELSE 0 END)                                               AS mo_normal,
        SUM(CASE WHEN [Overall impression (TELE)] = 'Abnormal' THEN 1 ELSE 0 END)                                           AS tele_abnormal,
        SUM(CASE WHEN [Overall impression (TELE)] = 'Normal' THEN 1 ELSE 0 END)                                             AS tele_normal,
        SUM(CASE WHEN [Overall impression (MO)] = 'Abnormal' OR [Overall impression (TELE)] = 'Abnormal' THEN 1 ELSE 0 END) AS any_abnormal,
        SUM(CASE WHEN [Overall impression (MO)] = 'Normal' AND [Overall impression (TELE)] = 'Normal' THEN 1 ELSE 0 END)    AS both_normal,
        SUM(CASE WHEN [x-ray uploaded date] IS NOT NULL
                      AND [Date of assessment(MO)] IS NULL
                      AND [Date of assessment(TELE)] IS NULL
                 THEN 1 ELSE 0 END)                                                                                          AS xray_uploaded_not_reported
    FROM #joined
),

eligibility AS (
    SELECT 

        -- TOTALS (needed for 9, 9a, 9b, 9c)

        SUM(CASE 
            WHEN [Is Eligible] = 'Yes'
        THEN 1 ELSE 0 END) 
        AS total_sputum_eligible,


        SUM(CASE 
            WHEN [Eligible by Interview] = 'Yes'
        THEN 1 ELSE 0 END) 
        AS interview_eligible,


        SUM(CASE 
            WHEN [Eligible by Xray] = 'Yes'
        THEN 1 ELSE 0 END) 
        AS xray_eligible,


        SUM(CASE 
            WHEN [Eligible by Cy-TB] = 'Yes'
        THEN 1 ELSE 0 END) 
        AS cytb_eligible,


        ------------------------------------------------
        -- PURE MUTUALLY EXCLUSIVE CATEGORIES
        ------------------------------------------------

        -- Only Xray
        SUM(CASE 
            WHEN [Eligible by Xray] = 'Yes'
             AND ISNULL([Eligible by Interview],'') <> 'Yes'
             AND ISNULL([Eligible by Cy-TB],'') <> 'Yes'
             --AND ISNULL([Is Eligible],'') <> 'Yes'
        THEN 1 ELSE 0 END) 
        AS only_xray,


        -- Only Interview
        SUM(CASE 
            WHEN [Eligible by Interview] = 'Yes'
             AND ISNULL([Eligible by Xray],'') <> 'Yes'
             AND ISNULL([Eligible by Cy-TB],'') <> 'Yes'
             --AND ISNULL([Is Eligible],'') <> 'Yes'
        THEN 1 ELSE 0 END) 
        AS only_interview,


        -- Only CyTB
        SUM(CASE 
            WHEN [Eligible by Cy-TB] = 'Yes'
             AND ISNULL([Eligible by Interview],'') <> 'Yes'
             AND ISNULL([Eligible by Xray],'') <> 'Yes'
             --AND ISNULL([Is Eligible],'') <> 'Yes'
        THEN 1 ELSE 0 END) 
        AS only_cytb,


        -- Only Is Eligible
        SUM(CASE 
            WHEN [Is Eligible] = 'Yes'
             AND ISNULL([Eligible by Interview],'') <> 'Yes'
             AND ISNULL([Eligible by Xray],'') <> 'Yes'
             AND ISNULL([Eligible by Cy-TB],'') <> 'Yes'
        THEN 1 ELSE 0 END) 
        AS only_is_eligible,


        -- Only Xray + Interview
        SUM(CASE 
            WHEN [Eligible by Xray] = 'Yes'
             AND [Eligible by Interview] = 'Yes'
             AND ISNULL([Eligible by Cy-TB],'') <> 'Yes'
             --AND ISNULL([Is Eligible],'') <> 'Yes'
        THEN 1 ELSE 0 END) 
        AS xray_interview_only,


        -- All Three
        SUM(CASE 
            WHEN [Eligible by Xray] = 'Yes'
             AND [Eligible by Interview] = 'Yes'
             AND [Eligible by Cy-TB] = 'Yes'
        THEN 1 ELSE 0 END) 
        AS all_three,


        -- Blank but Is Eligible
        SUM(CASE 
            WHEN [Is Eligible] = 'Yes'
             AND ISNULL([Eligible by Interview],'') <> 'Yes'
             AND ISNULL([Eligible by Xray],'') <> 'Yes'
             AND ISNULL([Eligible by Cy-TB],'') <> 'Yes'
        THEN 1 ELSE 0 END) 
        AS blank_but_iseligible,

		SUM(CASE 
        WHEN [Eligible by Interview] = 'Yes'
         AND [Eligible by Xray] = 'Yes'
         AND ISNULL([Eligible by Cy-TB],'') <> 'Yes'
         AND [Is Eligible] = 'Yes'
    THEN 1 ELSE 0 
END) 
AS eligible_interview_xray

    FROM #joined

)

-- ============================================================
-- FINAL REPORT
-- ============================================================
SELECT '1. Enumerated population (N)' AS Metric, cnt AS Count FROM total_enum 
UNION ALL SELECT '2. Ineligible population [NIE]', cnt FROM ineligible 
UNION ALL SELECT '  2a. Ineligible Reason: ' + ISNULL(reason, 'Not Specified'), cnt FROM ineligible_reasons 
UNION ALL SELECT '3. Total Eligible', cnt FROM eligible 
UNION ALL SELECT '4. Ready to Participate - Yes', cnt FROM rtp_yes 
UNION ALL SELECT '5. Ready to Participate - No', cnt FROM rtp_no 
UNION ALL SELECT '  5a. RTP No Reason: ' + reason_category, cnt FROM rtp_no_reasons 
UNION ALL SELECT metric, cnt FROM consent 
UNION ALL SELECT metric, cnt FROM interview 
UNION ALL SELECT '8. Total Xray Uploaded', cnt FROM xray 
UNION ALL SELECT '  8a. Xray Read by MO Only (not TELE)', xray_mo_only FROM xray_breakdown 
UNION ALL SELECT '  8b. Xray Read by TELE Only (not MO)', xray_tele_only FROM xray_breakdown 
UNION ALL SELECT '  8c. Xray Read by Both MO and TELE', xray_mo_and_tele FROM xray_breakdown 
UNION ALL SELECT '  8d. Xray Uploaded but Not Reported (neither MO nor TELE)', xray_uploaded_not_reported FROM xray_breakdown 
UNION ALL SELECT '  8e. Xray Abnormal by MO', mo_abnormal FROM xray_breakdown 
UNION ALL SELECT '  8f. Xray Normal by MO', mo_normal FROM xray_breakdown 
UNION ALL SELECT '  8g. Xray Abnormal by TELE', tele_abnormal FROM xray_breakdown 
UNION ALL SELECT '  8h. Xray Normal by TELE', tele_normal FROM xray_breakdown 
UNION ALL SELECT '  8i. Any Abnormal (MO or TELE)', any_abnormal FROM xray_breakdown 
UNION ALL SELECT '  8j. Both Normal (MO and TELE)', both_normal FROM xray_breakdown 
UNION ALL SELECT '9. Total Sputum Eligible [Is Eligible = Yes]', total_sputum_eligible FROM eligibility 
UNION ALL SELECT '  9a. Eligible by Interview (total)', interview_eligible FROM eligibility 

UNION ALL SELECT '  9b. Eligible by Xray (total)', xray_eligible FROM eligibility 

UNION ALL SELECT '  9c. Eligible by Cy-TB (total)', cytb_eligible FROM eligibility 


-- PURE CATEGORIES

UNION ALL SELECT '  9d. Only Xray', only_xray FROM eligibility 

UNION ALL SELECT '  9e. Only Interview', only_interview FROM eligibility 

UNION ALL SELECT '  9f. Only CyTB', only_cytb FROM eligibility 

UNION ALL SELECT '  9g. Only Is Eligible', only_is_eligible FROM eligibility 

UNION ALL SELECT '  9h. Only Xray + Interview', xray_interview_only FROM eligibility 

UNION ALL SELECT '  9i. All (Xray + Interview + CyTB)', all_three FROM eligibility 

UNION ALL SELECT '  9j. Blank but Is Eligible = Yes', blank_but_iseligible FROM eligibility
UNION ALL SELECT '  9k. interview+xray', Eligible_interview_xray FROM eligibility 
UNION ALL SELECT '10a. Eligible by Xray OR Interview', SUM(CASE WHEN [Eligible by Interview] = 'Yes' OR [Eligible by Xray] = 'Yes' THEN 1 ELSE 0 END) FROM #joined 
UNION ALL SELECT '10b. Eligible by Xray AND Interview', SUM(CASE WHEN [Eligible by Interview] = 'Yes' AND [Eligible by Xray] = 'Yes' THEN 1 ELSE 0 END) FROM #joined 
UNION ALL SELECT '11. 1st Sample Received', COUNT(*) FROM #joined WHERE [1st sample Received Date] IS NOT NULL 
UNION ALL SELECT '12. CBNAAT Report Submitted', COUNT(*) FROM #joined WHERE [Date of Report(1st)] IS NOT NULL 
UNION ALL SELECT '13. MTB(1st) High', COUNT(*) FROM #joined WHERE [MTB(1st)] = 'MTB detected high' 
UNION ALL SELECT '14. MTB(1st) Medium', COUNT(*) FROM #joined WHERE [MTB(1st)] = 'MTB detected medium' 
UNION ALL SELECT '15. MTB(1st) Low', COUNT(*) FROM #joined WHERE [MTB(1st)] = 'MTB detected low' 
UNION ALL SELECT '16. MTB(1st) Total Detected', COUNT(*) FROM #joined WHERE [MTB(1st)] IN ('MTB detected high', 'MTB detected medium', 'MTB detected low') 
UNION ALL SELECT '16a. MTB(1st) - RIF Resistance Detected', COUNT(*) FROM #joined WHERE [MTB(1st)] LIKE 'MTB detected%' AND [Rifampicin resistance(1st)] LIKE '%detected%'
UNION ALL SELECT '16b. MTB(1st) - RIF Resistance Not Detected', COUNT(*) FROM #joined WHERE [MTB(1st)] LIKE 'MTB detected%' AND [Rifampicin resistance(1st)] LIKE '%not detected%'
UNION ALL SELECT '16c. MTB(1st) - RIF Resistance Indeterminate', COUNT(*) FROM #joined WHERE [MTB(1st)] LIKE 'MTB detected%' AND [Rifampicin resistance(1st)] LIKE '%indeterminate%'
UNION ALL SELECT '16d. MTB(1st) - MTB Not Detected', COUNT(*) FROM #joined WHERE [MTB(1st)] LIKE '%not detected%' 
UNION ALL SELECT '16e. MTB(1st) - Invalid', COUNT(*) FROM #joined WHERE LOWER([MTB(1st)]) LIKE '%invalid%' 
UNION ALL SELECT '16f. MTB(1st) - Error', COUNT(*) FROM #joined WHERE LOWER([MTB(1st)]) LIKE '%error%' 
UNION ALL SELECT '16g. MTB(1st) - No Result', COUNT(*) FROM #joined WHERE LOWER([MTB(1st)]) LIKE '%no result%' 
UNION ALL SELECT '16h. MTB(1st) - Other / Unclassified', COUNT(*) FROM #joined 
WHERE [Date of Report(1st)] IS NOT NULL 
  AND ([MTB(1st)] IS NULL OR (LOWER([MTB(1st)]) NOT LIKE '%detected%' AND LOWER([MTB(1st)]) NOT LIKE '%invalid%' AND LOWER([MTB(1st)]) NOT LIKE '%error%' AND LOWER([MTB(1st)]) NOT LIKE '%no result%'))
UNION ALL SELECT '17. 2nd Sample Collected (Send Date present)', COUNT(*) FROM #joined WHERE [Send Date(2nd)] IS NOT NULL 
UNION ALL SELECT '18. 2nd Sample Received (Received Date present)', COUNT(*) FROM #joined WHERE [Received Date(2nd)] IS NOT NULL 
UNION ALL SELECT '19. 2nd Sample Accepted', COUNT(*) FROM #joined WHERE [Status(2nd)] = 'Accepted' 
UNION ALL SELECT '20. 2nd Sample Pending', COUNT(*) FROM #joined WHERE [Status(2nd)] = 'Pending' 
UNION ALL SELECT '21. 2nd Sample Rejected', COUNT(*) FROM #joined WHERE [Status(2nd)] = 'Rejected' 
UNION ALL SELECT '22. 2nd Smear 1+', COUNT(*) FROM #joined WHERE [Smear microscopy result(2nd)] = '1+' 
UNION ALL SELECT '23. 2nd Smear 2+', COUNT(*) FROM #joined WHERE [Smear microscopy result(2nd)] = '2+' 
UNION ALL SELECT '24. 2nd Smear Negative', COUNT(*) FROM #joined WHERE [Smear microscopy result(2nd)] = 'Negative' 
UNION ALL SELECT '25. 2nd Smear Scanty', COUNT(*) FROM #joined WHERE [Smear microscopy result(2nd)] = 'Scanty' 
UNION ALL SELECT '26. 2nd Smear Total Positive (1+, 2+, Scanty)', COUNT(*) FROM #joined WHERE [Smear microscopy result(2nd)] IN ('1+', '2+', 'Scanty') 
UNION ALL SELECT '27. 2nd Culture Positive', COUNT(*) FROM #joined WHERE [Culture result(2nd)] = 'Positive' 
UNION ALL SELECT '28. 2nd Culture Negative', COUNT(*) FROM #joined WHERE [Culture result(2nd)] = 'Negative' 
UNION ALL SELECT '29. 2nd Culture Contaminated', COUNT(*) FROM #joined WHERE [Culture result(2nd)] = 'Contaminated' 
UNION ALL SELECT '30. 3rd Sample Collected (Send Date present)', COUNT(*) FROM #joined WHERE [Send Date(3rd)] IS NOT NULL 
UNION ALL SELECT '31. 3rd Sample Received (Received Date present)', COUNT(*) FROM #joined WHERE [Received Date(3rd)] IS NOT NULL 
UNION ALL SELECT '32. 3rd Sample Accepted', COUNT(*) FROM #joined WHERE [Status(3rd)] = 'Accepted' 
UNION ALL SELECT '33. 3rd Sample Pending', COUNT(*) FROM #joined WHERE [Status(3rd)] = 'Pending' 
UNION ALL SELECT '34. 3rd Sample Rejected', COUNT(*) FROM #joined WHERE [Status(3rd)] = 'Rejected' 
UNION ALL SELECT '35. 3rd Smear 1+', COUNT(*) FROM #joined WHERE [Smear microscopy result(3rd)] = '1+' 
UNION ALL SELECT '36. 3rd Smear 2+', COUNT(*) FROM #joined WHERE [Smear microscopy result(3rd)] = '2+' 
UNION ALL SELECT '37. 3rd Smear Negative', COUNT(*) FROM #joined WHERE [Smear microscopy result(3rd)] = 'Negative' 
UNION ALL SELECT '38. 3rd Smear Scanty', COUNT(*) FROM #joined WHERE [Smear microscopy result(3rd)] = 'Scanty' 
UNION ALL SELECT '39. 3rd Smear Total Positive (1+, 2+, Scanty)', COUNT(*) FROM #joined WHERE [Smear microscopy result(3rd)] IN ('1+', '2+', 'Scanty') 
UNION ALL SELECT '40. 3rd Culture Positive', COUNT(*) FROM #joined WHERE [Culture result(3rd)] = 'Positive' 
UNION ALL SELECT '41. 3rd Culture Negative', COUNT(*) FROM #joined WHERE [Culture result(3rd)] = 'Negative' 
UNION ALL SELECT '42. 3rd Culture Contaminated', COUNT(*) FROM #joined WHERE [Culture result(3rd)] = 'Contaminated' 
UNION ALL SELECT '43. MTB(3rd) High', COUNT(*) FROM #joined WHERE [MTB(3rd)] = 'MTB detected high' 
UNION ALL SELECT '44. MTB(3rd) Medium', COUNT(*) FROM #joined WHERE [MTB(3rd)] = 'MTB detected medium' 
UNION ALL SELECT '45. MTB(3rd) Low', COUNT(*) FROM #joined WHERE [MTB(3rd)] = 'MTB detected low' 
UNION ALL SELECT '46. MTB(3rd) Total Detected', COUNT(*) FROM #joined WHERE [MTB(3rd)] IN ('MTB detected high', 'MTB detected medium', 'MTB detected low') 
UNION ALL SELECT '46a. MTB(3rd) - RIF Resistance Detected', COUNT(*) FROM #joined WHERE [MTB(3rd)] LIKE 'MTB detected%' AND [Rifampicin resistance(3rd)] LIKE '%detected%'
UNION ALL SELECT '46b. MTB(3rd) - RIF Resistance Not Detected', COUNT(*) FROM #joined WHERE [MTB(3rd)] LIKE 'MTB detected%' AND [Rifampicin resistance(3rd)] LIKE '%not detected%'
UNION ALL SELECT '46c. MTB(3rd) - RIF Resistance Indeterminate', COUNT(*) FROM #joined WHERE [MTB(3rd)] LIKE 'MTB detected%' AND [Rifampicin resistance(3rd)] LIKE '%indeterminate%'
UNION ALL SELECT '46d. MTB(3rd) - MTB Not Detected', COUNT(*) FROM #joined WHERE [MTB(3rd)] LIKE '%not detected%' 
UNION ALL SELECT '46e. MTB(3rd) - Invalid', COUNT(*) FROM #joined WHERE LOWER([MTB(3rd)]) LIKE '%invalid%' 
UNION ALL SELECT '46f. MTB(3rd) - Error', COUNT(*) FROM #joined WHERE LOWER([MTB(3rd)]) LIKE '%error%' 
UNION ALL SELECT '46g. MTB(3rd) - No Result', COUNT(*) FROM #joined WHERE LOWER([MTB(3rd)]) LIKE '%no result%' 
UNION ALL SELECT '46h. MTB(3rd) - Other / Unclassified', COUNT(*) FROM #joined 
WHERE [Received Date(3rd)] IS NOT NULL 
  AND ([MTB(3rd)] IS NULL OR (LOWER([MTB(3rd)]) NOT LIKE '%detected%' AND LOWER([MTB(3rd)]) NOT LIKE '%invalid%' AND LOWER([MTB(3rd)]) NOT LIKE '%error%' AND LOWER([MTB(3rd)]) NOT LIKE '%no result%'))
UNION ALL SELECT '47. Microbiologically confirmed pulmonary TB [N11]', COUNT(*) FROM #joined 
WHERE ((CASE WHEN [Smear microscopy result(2nd)] IN ('1+','2+','Scanty') THEN 1 ELSE 0 END + CASE WHEN [Smear microscopy result(3rd)] IN ('1+','2+','Scanty') THEN 1 ELSE 0 END + CASE WHEN [Culture result(2nd)] = 'Positive' THEN 1 ELSE 0 END + CASE WHEN [Culture result(3rd)] = 'Positive' THEN 1 ELSE 0 END + CASE WHEN [MTB(1st)] LIKE 'MTB detected%' THEN 1 ELSE 0 END + CASE WHEN [MTB(3rd)] LIKE 'MTB detected%' THEN 1 ELSE 0 END) >= 2)
OR ((CASE WHEN [Smear microscopy result(2nd)] IN ('1+','2+','Scanty') THEN 1 ELSE 0 END + CASE WHEN [Smear microscopy result(3rd)] IN ('1+','2+','Scanty') THEN 1 ELSE 0 END + CASE WHEN [Culture result(2nd)] = 'Positive' THEN 1 ELSE 0 END + CASE WHEN [Culture result(3rd)] = 'Positive' THEN 1 ELSE 0 END + CASE WHEN [MTB(1st)] LIKE 'MTB detected%' THEN 1 ELSE 0 END + CASE WHEN [MTB(3rd)] LIKE 'MTB detected%' THEN 1 ELSE 0 END) = 1 AND ([Overall impression (MO)] = 'Abnormal' OR [Overall impression (TELE)] = 'Abnormal'))
UNION ALL SELECT '48. Isolated microbiologically positive TB [N12]', COUNT(*) FROM #joined 
WHERE (CASE WHEN [Smear microscopy result(2nd)] IN ('1+','2+','Scanty') THEN 1 ELSE 0 END + CASE WHEN [Smear microscopy result(3rd)] IN ('1+','2+','Scanty') THEN 1 ELSE 0 END + CASE WHEN [Culture result(2nd)] = 'Positive' THEN 1 ELSE 0 END + CASE WHEN [Culture result(3rd)] = 'Positive' THEN 1 ELSE 0 END + CASE WHEN [MTB(1st)] LIKE 'MTB detected%' THEN 1 ELSE 0 END + CASE WHEN [MTB(3rd)] LIKE 'MTB detected%' THEN 1 ELSE 0 END) = 1 
AND (ISNULL([Overall impression (MO)], 'Normal') = 'Normal') AND (ISNULL([Overall impression (TELE)], 'Normal') = 'Normal')
UNION ALL SELECT '49. Clinically diagnosed TB [N13]', COUNT(*) FROM #joined 
WHERE ([Overall impression (MO)] = 'Abnormal' OR [Overall impression (TELE)] = 'Abnormal') 
AND (CASE WHEN [Smear microscopy result(2nd)] IN ('1+','2+','Scanty') THEN 1 ELSE 0 END + CASE WHEN [Smear microscopy result(3rd)] IN ('1+','2+','Scanty') THEN 1 ELSE 0 END + CASE WHEN [Culture result(2nd)] = 'Positive' THEN 1 ELSE 0 END + CASE WHEN [Culture result(3rd)] = 'Positive' THEN 1 ELSE 0 END + CASE WHEN [MTB(1st)] LIKE 'MTB detected%' THEN 1 ELSE 0 END + CASE WHEN [MTB(3rd)] LIKE 'MTB detected%' THEN 1 ELSE 0 END) = 0;



-- ============================================================
-- Cleanup
-- ============================================================
DROP TABLE #joined;



