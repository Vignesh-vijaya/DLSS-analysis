USE DLSS;

WITH joined AS (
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
        c.[MTB(3rd)]
    FROM dbo.participant_info p 
    LEFT JOIN dbo.participant_noteligibleinfo n ON p.PID = n.PID 
    LEFT JOIN dbo.xray_details x ON p.PID = x.participant_id 
    LEFT JOIN dbo.cdstdetail c ON p.PID = c.participant_id 
    WHERE p.cluster NOT IN ('Pilot Cluster', 'Thiruvallaur City') 
        --AND p.age >= 15
),

-- Enumeration
total_enum AS (
    SELECT COUNT(*) AS cnt 
    FROM (
        SELECT PID 
        FROM dbo.participant_info p 
        WHERE p.cluster NOT IN ('Pilot Cluster', 'Thiruvallaur City') 
            --AND p.age >= 15 
        UNION 
        SELECT PID 
        FROM dbo.participant_noteligibleinfo n 
        WHERE n.cluster NOT IN ('Pilot Cluster', 'Thiruvallaur City') 
            --AND n.age >= 15
    ) t
),

-- Ineligible
ineligible AS (
    SELECT COUNT(*) AS cnt 
    FROM dbo.participant_noteligibleinfo n 
    WHERE n.cluster NOT IN ('Pilot Cluster', 'Thiruvallaur City') 
        --AND n.age >= 15
),

ineligible_reasons AS (
    SELECT 
        [Reason For Not Eligible] AS reason, 
        COUNT(*) AS cnt 
    FROM dbo.participant_noteligibleinfo n 
    WHERE n.cluster NOT IN ('Pilot Cluster', 'Thiruvallaur City') 
        --AND n.age >= 15 
    GROUP BY [Reason For Not Eligible]
),

-- Eligible
eligible AS (
    SELECT COUNT(*) AS cnt 
    FROM joined
),

-- RTP
rtp_yes AS (
    SELECT COUNT(*) AS cnt 
    FROM joined 
    WHERE ([Ready to Participant] = 'Yes') 
        OR ([Ready to Participant] IS NULL AND [Interview Status] = 'Completed') 
        OR ([Ready to Participant] = 'No' AND [Interview Status] IN ('Completed', 'Partially Completed'))
),

rtp_no AS (
    SELECT COUNT(*) AS cnt 
    FROM joined 
    WHERE [Ready to Participant] = 'No'
),

rtp_no_reasons AS (
    SELECT 
        COALESCE(
            NULLIF([Reason For Non Participation], 'Others (please specify)'), 
            [Reason For Non Participation Other], 
            'Unknown'
        ) AS reason, 
        COUNT(*) AS cnt 
    FROM joined 
    WHERE [Ready to Participant] = 'No' 
    GROUP BY COALESCE(
        NULLIF([Reason For Non Participation], 'Others (please specify)'), 
        [Reason For Non Participation Other], 
        'Unknown'
    )
),

-- Consent
consent AS (
    SELECT 'Consent: Yes' AS metric, COUNT(*) AS cnt FROM joined WHERE Consent = 'Yes' 
    UNION ALL 
    SELECT 'Consent: No', COUNT(*) FROM joined WHERE Consent = 'No' 
    UNION ALL 
    SELECT 'Consent: Blank', COUNT(*) FROM joined WHERE Consent IS NULL OR LTRIM(RTRIM(Consent)) = ''
),

-- Interview
interview AS (
    SELECT 'Interview: Completed' AS metric, COUNT(*) AS cnt FROM joined WHERE [Interview Status] = 'Completed' 
    UNION ALL 
    SELECT 'Interview: Partially Completed', COUNT(*) FROM joined WHERE [Interview Status] = 'Partially Completed' 
    UNION ALL 
    SELECT 'Interview: Not Started', COUNT(*) FROM joined WHERE [Interview Status] = 'Not Started'
),

-- Xray
xray AS (
    SELECT COUNT(*) AS cnt 
    FROM joined 
    WHERE [x-ray uploaded date] IS NOT NULL
),

xray_breakdown AS (
    SELECT 
        SUM(CASE WHEN [Date of assessment(MO)] IS NOT NULL THEN 1 ELSE 0 END) AS xray_mo,
        SUM(CASE WHEN [Date of assessment(TELE)] IS NOT NULL THEN 1 ELSE 0 END) AS xray_tele,
        SUM(CASE WHEN [Date of assessment(MO)] IS NOT NULL OR [Date of assessment(TELE)] IS NOT NULL THEN 1 ELSE 0 END) AS xray_mo_or_tele,
        SUM(CASE WHEN [Date of assessment(MO)] IS NOT NULL AND [Date of assessment(TELE)] IS NOT NULL THEN 1 ELSE 0 END) AS xray_mo_and_tele,
        SUM(CASE WHEN [Overall impression (MO)] = 'Abnormal' THEN 1 ELSE 0 END) AS mo_abnormal,
        SUM(CASE WHEN [Overall impression (MO)] = 'Normal' THEN 1 ELSE 0 END) AS mo_normal,
        SUM(CASE WHEN [Overall impression (TELE)] = 'Abnormal' THEN 1 ELSE 0 END) AS tele_abnormal,
        SUM(CASE WHEN [Overall impression (TELE)] = 'Normal' THEN 1 ELSE 0 END) AS tele_normal,
        SUM(CASE WHEN [Overall impression (MO)] = 'Abnormal' OR [Overall impression (TELE)] = 'Abnormal' THEN 1 ELSE 0 END) AS any_abnormal,
        SUM(CASE WHEN [Overall impression (MO)] = 'Normal' AND [Overall impression (TELE)] = 'Normal' THEN 1 ELSE 0 END) AS both_normal
    FROM joined
),

-- Eligibility
eligibility AS (
    SELECT 
        SUM(CASE WHEN [Eligible by Interview] = 'Yes' THEN 1 ELSE 0 END) AS interview_eligible,
        SUM(CASE WHEN [Eligible by Xray] = 'Yes' THEN 1 ELSE 0 END) AS xray_eligible,
        SUM(CASE WHEN [Eligible by Cy-TB] = 'Yes' THEN 1 ELSE 0 END) AS cytb_eligible,
        SUM(CASE WHEN [Is Eligible] = 'Yes' THEN 1 ELSE 0 END) AS total_sputum_eligible
    FROM joined
)

-- Final Report - Horizontal Format
SELECT 
    '1. Enumerated population (N): ' AS Metric, 
    (SELECT cnt FROM total_enum) AS Count
UNION ALL 
SELECT 
    '2. Ineligible population[NIE]: ', 
    (SELECT cnt FROM ineligible)
UNION ALL 
SELECT 
    '3. Total Eligible', 
    (SELECT cnt FROM eligible)
UNION ALL 
SELECT 
    '4. Ready to Participate - Yes', 
    (SELECT cnt FROM rtp_yes)
UNION ALL 
SELECT 
    '5. Ready to Participate - No', 
    (SELECT cnt FROM rtp_no)
UNION ALL 
SELECT 
    '6. Consent: Yes', 
    (SELECT cnt FROM consent WHERE metric = 'Consent: Yes')
UNION ALL 
SELECT 
    '7. Consent: No', 
    (SELECT cnt FROM consent WHERE metric = 'Consent: No')
UNION ALL 
SELECT 
    '8. Consent: Blank', 
    (SELECT cnt FROM consent WHERE metric = 'Consent: Blank')
UNION ALL 
SELECT 
    '9. Interview: Completed', 
    (SELECT cnt FROM interview WHERE metric = 'Interview: Completed')
UNION ALL 
SELECT 
    '10. Interview: Partially Completed', 
    (SELECT cnt FROM interview WHERE metric = 'Interview: Partially Completed')
UNION ALL 
SELECT 
    '11. Interview: Not Started', 
    (SELECT cnt FROM interview WHERE metric = 'Interview: Not Started')
UNION ALL 
SELECT 
    '12. Total Xray Uploaded', 
    (SELECT cnt FROM xray)
UNION ALL 
SELECT 
    '13. Xray Read by MO', 
    (SELECT xray_mo FROM xray_breakdown)
UNION ALL 
SELECT 
    '14. Xray Read by TELE', 
    (SELECT xray_tele FROM xray_breakdown)
UNION ALL 
SELECT 
    '15. Xray Read by MO OR TELE', 
    (SELECT xray_mo_or_tele FROM xray_breakdown)
UNION ALL 
SELECT 
    '16. Xray Read by MO AND TELE', 
    (SELECT xray_mo_and_tele FROM xray_breakdown)
UNION ALL 
SELECT 
    '17. Xray Abnormal by MO', 
    (SELECT mo_abnormal FROM xray_breakdown)
UNION ALL 
SELECT 
    '18. Xray Normal by MO', 
    (SELECT mo_normal FROM xray_breakdown)
UNION ALL 
SELECT 
    '19. Xray Abnormal by TELE', 
    (SELECT tele_abnormal FROM xray_breakdown)
UNION ALL 
SELECT 
    '20. Xray Normal by TELE', 
    (SELECT tele_normal FROM xray_breakdown)
UNION ALL 
SELECT 
    '21. Any Abnormal (MO or TELE)', 
    (SELECT any_abnormal FROM xray_breakdown)
UNION ALL 
SELECT 
    '22. Both Normal (MO and TELE)', 
    (SELECT both_normal FROM xray_breakdown)
UNION ALL 
SELECT 
    '23. Total Sputum Eligible', 
    (SELECT total_sputum_eligible FROM eligibility)
UNION ALL 
SELECT 
    '24. Eligible by Interview', 
    (SELECT interview_eligible FROM eligibility)
UNION ALL 
SELECT 
    '25. Eligible by Xray', 
    (SELECT xray_eligible FROM eligibility)
UNION ALL 
SELECT 
    '26. Eligible by Cy-TB', 
    (SELECT cytb_eligible FROM eligibility)
UNION ALL 
SELECT 
    '27. Eligible by Xray OR Interview', 
    SUM(CASE WHEN [Eligible by Interview] = 'Yes' OR [Eligible by Xray] = 'Yes' THEN 1 ELSE 0 END) 
FROM joined
UNION ALL 
SELECT 
    '28. Eligible by Xray AND Interview', 
    SUM(CASE WHEN [Eligible by Interview] = 'Yes' AND [Eligible by Xray] = 'Yes' THEN 1 ELSE 0 END) 
FROM joined
UNION ALL 
SELECT 
    '29. 1st Sample Received', 
    COUNT(*) 
FROM joined 
WHERE [1st sample Received Date] IS NOT NULL
UNION ALL 
SELECT 
    '30. CBNAAT Report Submitted', 
    COUNT(*) 
FROM joined 
WHERE [Date of Report(1st)] IS NOT NULL
UNION ALL 
SELECT 
    '31. MTB(1st) High', 
    COUNT(*) 
FROM joined 
WHERE [MTB(1st)] = 'MTB detected high'
UNION ALL 
SELECT 
    '32. MTB(1st) Medium', 
    COUNT(*) 
FROM joined 
WHERE [MTB(1st)] = 'MTB detected medium'
UNION ALL 
SELECT 
    '33. MTB(1st) Low', 
    COUNT(*) 
FROM joined 
WHERE [MTB(1st)] = 'MTB detected low'
UNION ALL 
SELECT 
    '34. MTB(1st) Total Detected', 
    COUNT(*) 
FROM joined 
WHERE [MTB(1st)] IN ('MTB detected high', 'MTB detected medium', 'MTB detected low')
UNION ALL 
SELECT 
    '35. 2nd Sample Collected', 
    COUNT(*) 
FROM joined 
WHERE [Send Date(2nd)] IS NOT NULL
UNION ALL 
SELECT 
    '36. 2nd Sample Received', 
    COUNT(*) 
FROM joined 
WHERE [Received Date(2nd)] IS NOT NULL
UNION ALL 
SELECT 
    '37. 2nd Sample Accepted', 
    COUNT(*) 
FROM joined 
WHERE [Status(2nd)] = 'Accepted'
UNION ALL 
SELECT 
    '38. 2nd Sample Pending', 
    COUNT(*) 
FROM joined 
WHERE [Status(2nd)] = 'Pending'
UNION ALL 
SELECT 
    '39. 2nd Sample Rejected', 
    COUNT(*) 
FROM joined 
WHERE [Status(2nd)] = 'Rejected'
UNION ALL 
SELECT 
    '40. 2nd Smear 1+', 
    COUNT(*) 
FROM joined 
WHERE [Smear microscopy result(2nd)] = '1+'
UNION ALL 
SELECT 
    '41. 2nd Smear 2+', 
    COUNT(*) 
FROM joined 
WHERE [Smear microscopy result(2nd)] = '2+'
UNION ALL 
SELECT 
    '42. 2nd Smear Negative', 
    COUNT(*) 
FROM joined 
WHERE [Smear microscopy result(2nd)] = 'Negative'
UNION ALL 
SELECT 
    '43. 2nd Smear Scanty', 
    COUNT(*) 
FROM joined 
WHERE [Smear microscopy result(2nd)] = 'Scanty'
UNION ALL 
SELECT 
    '44. 2nd Smear Total Positive', 
    COUNT(*) 
FROM joined 
WHERE [Smear microscopy result(2nd)] IN ('1+', '2+', 'Scanty')
UNION ALL 
SELECT 
    '45. 2nd Culture Positive', 
    COUNT(*) 
FROM joined 
WHERE [Culture result(2nd)] = 'Positive'
UNION ALL 
SELECT 
    '46. 2nd Culture Negative', 
    COUNT(*) 
FROM joined 
WHERE [Culture result(2nd)] = 'Negative'
UNION ALL 
SELECT 
    '47. 2nd Culture Contaminated', 
    COUNT(*) 
FROM joined 
WHERE [Culture result(2nd)] = 'Contaminated'
UNION ALL 
SELECT 
    '48. 3rd Sample Collected', 
    COUNT(*) 
FROM joined 
WHERE [Send Date(3rd)] IS NOT NULL
UNION ALL 
SELECT 
    '49. 3rd Sample Received', 
    COUNT(*) 
FROM joined 
WHERE [Received Date(3rd)] IS NOT NULL
UNION ALL 
SELECT 
    '50. 3rd Sample Accepted', 
    COUNT(*) 
FROM joined 
WHERE [Status(3rd)] = 'Accepted'
UNION ALL 
SELECT 
    '51. 3rd Sample Pending', 
    COUNT(*) 
FROM joined 
WHERE [Status(3rd)] = 'Pending'
UNION ALL 
SELECT 
    '52. 3rd Sample Rejected', 
    COUNT(*) 
FROM joined 
WHERE [Status(3rd)] = 'Rejected'
UNION ALL 
SELECT 
    '53. 3rd Smear 1+', 
    COUNT(*) 
FROM joined 
WHERE [Smear microscopy result(3rd)] = '1+'
UNION ALL 
SELECT 
    '54. 3rd Smear 2+', 
    COUNT(*) 
FROM joined 
WHERE [Smear microscopy result(3rd)] = '2+'
UNION ALL 
SELECT 
    '55. 3rd Smear Negative', 
    COUNT(*) 
FROM joined 
WHERE [Smear microscopy result(3rd)] = 'Negative'
UNION ALL 
SELECT 
    '56. 3rd Smear Scanty', 
    COUNT(*) 
FROM joined 
WHERE [Smear microscopy result(3rd)] = 'Scanty'
UNION ALL 
SELECT 
    '57. 3rd Smear Total Positive', 
    COUNT(*) 
FROM joined 
WHERE [Smear microscopy result(3rd)] IN ('1+', '2+', 'Scanty')
UNION ALL 
SELECT 
    '58. 3rd Culture Positive', 
    COUNT(*) 
FROM joined 
WHERE [Culture result(3rd)] = 'Positive'
UNION ALL 
SELECT 
    '59. 3rd Culture Negative', 
    COUNT(*) 
FROM joined 
WHERE [Culture result(3rd)] = 'Negative'
UNION ALL 
SELECT 
    '60. 3rd Culture Contaminated', 
    COUNT(*) 
FROM joined 
WHERE [Culture result(3rd)] = 'Contaminated'
UNION ALL 
SELECT 
    '61. MTB(3rd) High', 
    COUNT(*) 
FROM joined 
WHERE [MTB(3rd)] = 'MTB detected high'
UNION ALL 
SELECT 
    '62. MTB(3rd) Medium', 
    COUNT(*) 
FROM joined 
WHERE [MTB(3rd)] = 'MTB detected medium'
UNION ALL 
SELECT 
    '63. MTB(3rd) Low', 
    COUNT(*) 
FROM joined 
WHERE [MTB(3rd)] = 'MTB detected low'
UNION ALL 
SELECT 
    '64. MTB(3rd) Total Detected', 
    COUNT(*) 
FROM joined 
WHERE [MTB(3rd)] IN ('MTB detected high', 'MTB detected medium', 'MTB detected low')
UNION ALL 
SELECT 
    '65. Microbiologically confirmed pulmonary TB [N11]', 
    COUNT(*) 
FROM joined 
WHERE (
    -- Case 1: At least 2 microbiological evidences
    (
        (CASE WHEN [Smear microscopy result(2nd)] IN ('1+', '2+', 'Scanty') THEN 1 ELSE 0 END) +
        (CASE WHEN [Smear microscopy result(3rd)] IN ('1+', '2+', 'Scanty') THEN 1 ELSE 0 END) +
        (CASE WHEN [Culture result(2nd)] = 'Positive' THEN 1 ELSE 0 END) +
        (CASE WHEN [Culture result(3rd)] = 'Positive' THEN 1 ELSE 0 END) +
        (CASE WHEN [MTB(1st)] LIKE 'MTB detected%' THEN 1 ELSE 0 END) +
        (CASE WHEN [MTB(3rd)] LIKE 'MTB detected%' THEN 1 ELSE 0 END)
    ) >= 2
    
    -- Case 2: One microbiological + radiological (MO or TELE abnormal)
    OR (
        (
            (CASE WHEN [Smear microscopy result(2nd)] IN ('1+', '2+', 'Scanty') THEN 1 ELSE 0 END) +
            (CASE WHEN [Smear microscopy result(3rd)] IN ('1+', '2+', 'Scanty') THEN 1 ELSE 0 END) +
            (CASE WHEN [Culture result(2nd)] = 'Positive' THEN 1 ELSE 0 END) +
            (CASE WHEN [Culture result(3rd)] = 'Positive' THEN 1 ELSE 0 END) +
            (CASE WHEN [MTB(1st)] LIKE 'MTB detected%' THEN 1 ELSE 0 END) +
            (CASE WHEN [MTB(3rd)] LIKE 'MTB detected%' THEN 1 ELSE 0 END)
        ) = 1 
        AND ([Overall impression (MO)] = 'Abnormal' OR [Overall impression (TELE)] = 'Abnormal')
    )
)
UNION ALL 
SELECT 
    '66. Isolated microbiologically positive TB [N12]', 
    COUNT(*) 
FROM joined 
WHERE (
    (
        (CASE WHEN [Smear microscopy result(2nd)] IN ('1+', '2+', 'Scanty') THEN 1 ELSE 0 END) +
        (CASE WHEN [Smear microscopy result(3rd)] IN ('1+', '2+', 'Scanty') THEN 1 ELSE 0 END) +
        (CASE WHEN [Culture result(2nd)] = 'Positive' THEN 1 ELSE 0 END) +
        (CASE WHEN [Culture result(3rd)] = 'Positive' THEN 1 ELSE 0 END) +
        (CASE WHEN [MTB(1st)] LIKE 'MTB detected%' THEN 1 ELSE 0 END) +
        (CASE WHEN [MTB(3rd)] LIKE 'MTB detected%' THEN 1 ELSE 0 END)
    ) = 1 
    AND (
        ([Overall impression (MO)] IS NULL OR [Overall impression (MO)] = 'Normal') 
        AND ([Overall impression (TELE)] IS NULL OR [Overall impression (TELE)] = 'Normal')
    )
)
UNION ALL 
SELECT 
    '67. Clinically diagnosed TB [N13]', 
    COUNT(*) 
FROM joined 
WHERE 
    ([Overall impression (MO)] = 'Abnormal' OR [Overall impression (TELE)] = 'Abnormal') 
    AND (
        (
            (CASE WHEN [Smear microscopy result(2nd)] IN ('1+', '2+', 'Scanty') THEN 1 ELSE 0 END) +
            (CASE WHEN [Smear microscopy result(3rd)] IN ('1+', '2+', 'Scanty') THEN 1 ELSE 0 END) +
            (CASE WHEN [Culture result(2nd)] = 'Positive' THEN 1 ELSE 0 END) +
            (CASE WHEN [Culture result(3rd)] = 'Positive' THEN 1 ELSE 0 END) +
            (CASE WHEN [MTB(1st)] LIKE 'MTB detected%' THEN 1 ELSE 0 END) +
            (CASE WHEN [MTB(3rd)] LIKE 'MTB detected%' THEN 1 ELSE 0 END)
        ) = 0
    );