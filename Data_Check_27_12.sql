USE DLSS;

-- We use CTEs to filter the base tables once, making the UNION ALL much faster and cleaner.
WITH FilteredInfo AS (
    SELECT * FROM participant_info 
    WHERE cluster NOT IN ('Pilot Cluster', 'Thiruvallaur City')
),
FilteredNotEligible AS (
    SELECT * FROM participant_noteligibleinfo 
    WHERE cluster NOT IN ('Pilot Cluster', 'Thiruvallaur City')
),
FilteredXray AS (
    SELECT x.* FROM xray_details x
    INNER JOIN FilteredInfo p ON x.participant_id = p.PID -- Only include X-rays for filtered participants
),
FilteredCDST AS (
    SELECT c.* FROM cdstdetail c
    INNER JOIN FilteredInfo p ON c.participant_id = p.PID -- Only include Samples for filtered participants
)

--------------------------------------------------
-- TOTAL ENUMERATION
--------------------------------------------------
SELECT 'Total Enumeration' AS Metric,
       (SELECT COUNT(*) FROM FilteredInfo) + (SELECT COUNT(*) FROM FilteredNotEligible) AS Count

UNION ALL
SELECT 'Total Ineligible', COUNT(*) FROM FilteredNotEligible

UNION ALL
SELECT 'Total Eligible (Enumeration - Ineligible)', (SELECT COUNT(*) FROM FilteredInfo)

--------------------------------------------------
-- RTP (Ready to Participate)
--------------------------------------------------
UNION ALL
SELECT 'RTP - Yes', COUNT(*) FROM FilteredInfo WHERE [Ready to Participant] = 'Yes'

UNION ALL
SELECT 'RTP - No', COUNT(*) FROM FilteredInfo WHERE [Ready to Participant] = 'No'

--------------------------------------------------
-- CONSENT
--------------------------------------------------
UNION ALL
SELECT 'Consent - Yes', COUNT(*) FROM FilteredInfo WHERE Consent = 'Yes'

UNION ALL
SELECT 'Consent - No', COUNT(*) FROM FilteredInfo WHERE Consent = 'No'

UNION ALL
SELECT 'Consent - Blank', COUNT(*) FROM FilteredInfo 
WHERE Consent IS NULL OR LTRIM(RTRIM(CAST(Consent AS NVARCHAR(MAX)))) = ''

--------------------------------------------------
-- INTERVIEW
--------------------------------------------------
UNION ALL
SELECT 'Interview Completed', COUNT(*) FROM FilteredInfo WHERE [Interview Status] = 'Completed'

UNION ALL
SELECT 'Interview Partially Completed', COUNT(*) FROM FilteredInfo WHERE [Interview Status] = 'Partially Completed'

UNION ALL
SELECT 'Interview Not Started', COUNT(*) FROM FilteredInfo WHERE [Interview Status] = 'Not Started'

--------------------------------------------------
-- XRAY (Using FilteredXray)
--------------------------------------------------
UNION ALL
SELECT 'Xray Uploaded', COUNT(*) FROM FilteredXray WHERE [x-ray uploaded date] IS NOT NULL

UNION ALL
SELECT 'Xray Read by MO', COUNT(*) FROM FilteredXray WHERE [Date of assessment(MO)] IS NOT NULL

UNION ALL
SELECT 'Xray Read by TELE', COUNT(*) FROM FilteredXray WHERE [Date of assessment(TELE)] IS NOT NULL

UNION ALL
SELECT 'Xray Abnormal', COUNT(*) FROM FilteredXray 
WHERE [Overall impression (MO)] = 'Abnormal' OR [Overall impression (TELE)] = 'Abnormal'

UNION ALL
SELECT 'Xray Normal (Both)', COUNT(*) FROM FilteredXray 
WHERE [Overall impression (MO)] = 'Normal' AND [Overall impression (TELE)] = 'Normal'

--------------------------------------------------
-- 1st SAMPLE (Using FilteredCDST)
--------------------------------------------------
UNION ALL
SELECT '1st Sample Received', COUNT(*) FROM FilteredCDST WHERE [1st sample Received Date] IS NOT NULL

UNION ALL
SELECT 'CBNAAT Report Submitted', COUNT(*) FROM FilteredCDST WHERE [Date of Report(1st)] IS NOT NULL

UNION ALL
SELECT 'MTB 1st - Total Detected', COUNT(*) FROM FilteredCDST WHERE UPPER([MTB(1st)]) LIKE 'MTB DETECTED%'

--------------------------------------------------
-- 2nd SAMPLE
--------------------------------------------------
UNION ALL
SELECT '2nd Sample Collected', COUNT(*) FROM FilteredCDST WHERE [Send Date(2nd)] IS NOT NULL

UNION ALL
SELECT '2nd Sample Received', COUNT(*) FROM FilteredCDST WHERE [Received Date(2nd)] IS NOT NULL

UNION ALL
SELECT '2nd Sample Accepted', COUNT(*) FROM FilteredCDST WHERE [Status(2nd)] = 'Accepted'

UNION ALL
SELECT '2nd Sample Pending', COUNT(*) FROM FilteredCDST WHERE [Status(2nd)] = 'Pending'

UNION ALL
SELECT '2nd Sample Rejected', COUNT(*) FROM FilteredCDST WHERE [Status(2nd)] = 'Rejected'

--------------------------------------------------
-- 2nd Smear & Culture
--------------------------------------------------
UNION ALL
SELECT '2nd Smear Total Positive', COUNT(*) FROM FilteredCDST WHERE [Smear microscopy result(2nd)] IN ('1+','2+','Scanty')

UNION ALL
SELECT '2nd Culture Positive', COUNT(*) FROM FilteredCDST WHERE [Culture result(2nd)] = 'Positive'

UNION ALL
SELECT '2nd Culture Negative', COUNT(*) FROM FilteredCDST WHERE [Culture result(2nd)] = 'Negative'

UNION ALL
SELECT '2nd Culture Contaminated', COUNT(*) FROM FilteredCDST WHERE [Culture result(2nd)] = 'Contaminated'

--------------------------------------------------
-- 3rd SAMPLE
--------------------------------------------------
UNION ALL
SELECT '3rd Sample Collected', COUNT(*) FROM FilteredCDST WHERE [Send Date(3rd)] IS NOT NULL

UNION ALL
SELECT '3rd Sample Received', COUNT(*) FROM FilteredCDST WHERE [Received Date(3rd)] IS NOT NULL

UNION ALL
SELECT '3rd Sample Accepted', COUNT(*) FROM FilteredCDST WHERE [Status(3rd)] = 'Accepted'

UNION ALL
SELECT '3rd Sample Pending', COUNT(*) FROM FilteredCDST WHERE [Status(3rd)] = 'Pending'

UNION ALL
SELECT '3rd Sample Rejected', COUNT(*) FROM FilteredCDST WHERE [Status(3rd)] = 'Rejected'

--------------------------------------------------
-- 3rd Smear & Culture
--------------------------------------------------
UNION ALL
SELECT '3rd Smear Total Positive', COUNT(*) FROM FilteredCDST WHERE [Smear microscopy result(3rd)] IN ('1+','2+','Scanty')

UNION ALL
SELECT '3rd Culture Positive', COUNT(*) FROM FilteredCDST WHERE [Culture result(3rd)] = 'Positive'

UNION ALL
SELECT '3rd Culture Negative', COUNT(*) FROM FilteredCDST WHERE [Culture result(3rd)] = 'Negative'

UNION ALL
SELECT '3rd Culture Contaminated', COUNT(*) FROM FilteredCDST WHERE [Culture result(3rd)] = 'Contaminated'

--------------------------------------------------
-- MTB 3rd
--------------------------------------------------
UNION ALL
SELECT 'MTB 3rd - Total Detected', COUNT(*) FROM FilteredCDST WHERE UPPER([MTB(3rd)]) LIKE 'MTB DETECTED%';