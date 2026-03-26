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
    WHERE  p.cluster NOT IN ('Pilot Cluster', 'Thiruvallaur City') 
	--AND p.age >= 15
),

/* =========================
   Enumeration & Eligibility
   ========================= */
total_enum AS (
    SELECT COUNT(*) AS cnt 
    FROM (
        SELECT PID FROM dbo.participant_info 
        WHERE  cluster NOT IN ('Pilot Cluster','Thiruvallaur City')
		--AND age >= 15 
        UNION
        SELECT PID FROM dbo.participant_noteligibleinfo
        WHERE  cluster NOT IN ('Pilot Cluster','Thiruvallaur City')
		--AND age >= 15
    ) t
),

ineligible AS (
    SELECT COUNT(*) AS cnt 
    FROM dbo.participant_noteligibleinfo
    WHERE  cluster NOT IN ('Pilot Cluster','Thiruvallaur City')
	--AND age >= 15
),

ineligible_reasons AS (
    SELECT [Reason For Not Eligible] AS reason, COUNT(*) AS cnt
    FROM dbo.participant_noteligibleinfo
    WHERE  cluster NOT IN ('Pilot Cluster','Thiruvallaur City') 
	--AND age >= 15
    GROUP BY [Reason For Not Eligible]
),

eligible AS (
    SELECT COUNT(*) AS cnt FROM joined
),

/* =========================
   RTP
   ========================= */
rtp_yes AS (
    SELECT COUNT(*) AS cnt FROM joined
    WHERE ([Ready to Participant] = 'Yes')
       OR ([Ready to Participant] IS NULL AND [Interview Status] = 'Completed')
       OR ([Ready to Participant] = 'No' AND [Interview Status] IN ('Completed','Partially Completed'))
),

rtp_no AS (
    SELECT COUNT(*) AS cnt FROM joined
    WHERE [Ready to Participant] = 'No'
      AND [Interview Status] NOT IN ('Completed','Partially Completed')
),

rtp_no_reasons AS (
    SELECT
        CASE 
            WHEN LOWER(COALESCE(NULLIF([Reason For Non Participation],'Others (please specify)'),
                                [Reason For Non Participation Other],'')) LIKE '%out of%' THEN 'Not available / Out of station'
            WHEN LOWER(COALESCE(NULLIF([Reason For Non Participation],'Others (please specify)'),
                                [Reason For Non Participation Other],'')) LIKE '%tomorrow%' THEN 'Will participate later'
            WHEN LOWER(COALESCE(NULLIF([Reason For Non Participation],'Others (please specify)'),
                                [Reason For Non Participation Other],'')) LIKE '%ill%' THEN 'Health / Disability / Age'
            WHEN LOWER(COALESCE(NULLIF([Reason For Non Participation],'Others (please specify)'),
                                [Reason For Non Participation Other],'')) LIKE '%refus%' THEN 'Refused / Not willing'
            ELSE 'Other / Unclassified'
        END AS reason_category,
        COUNT(*) AS cnt
    FROM joined
    WHERE [Ready to Participant] = 'No'
      AND [Interview Status] NOT IN ('Completed','Partially Completed')
    GROUP BY 
        CASE 
            WHEN LOWER(COALESCE(NULLIF([Reason For Non Participation],'Others (please specify)'),
                                [Reason For Non Participation Other],'')) LIKE '%out of%' THEN 'Not available / Out of station'
            WHEN LOWER(COALESCE(NULLIF([Reason For Non Participation],'Others (please specify)'),
                                [Reason For Non Participation Other],'')) LIKE '%tomorrow%' THEN 'Will participate later'
            WHEN LOWER(COALESCE(NULLIF([Reason For Non Participation],'Others (please specify)'),
                                [Reason For Non Participation Other],'')) LIKE '%ill%' THEN 'Health / Disability / Age'
            WHEN LOWER(COALESCE(NULLIF([Reason For Non Participation],'Others (please specify)'),
                                [Reason For Non Participation Other],'')) LIKE '%refus%' THEN 'Refused / Not willing'
            ELSE 'Other / Unclassified'
        END
),

/* =========================
   Consent & Interview
   ========================= */
consent AS (
    SELECT 'Consent: Yes' AS metric, COUNT(*) AS cnt FROM joined WHERE Consent='Yes'
    UNION ALL SELECT 'Consent: No', COUNT(*) FROM joined WHERE Consent='No'
    UNION ALL SELECT 'Consent: Blank', COUNT(*) FROM joined WHERE Consent IS NULL OR LTRIM(RTRIM(Consent))=''
),

interview AS (
    SELECT 'Interview: Completed' AS metric, COUNT(*) AS cnt FROM joined WHERE [Interview Status]='Completed'
    UNION ALL SELECT 'Interview: Partially Completed', COUNT(*) FROM joined WHERE [Interview Status]='Partially Completed'
    UNION ALL SELECT 'Interview: Not Started', COUNT(*) FROM joined WHERE [Interview Status]='Not Started'
),

/* =========================
   X-ray
   ========================= */
xray AS (
    SELECT COUNT(*) AS cnt FROM joined WHERE [x-ray uploaded date] IS NOT NULL
),

xray_breakdown AS (
    SELECT 
        SUM(CASE WHEN [Date of assessment(MO)] IS NOT NULL THEN 1 ELSE 0 END) AS xray_mo,
        SUM(CASE WHEN [Date of assessment(TELE)] IS NOT NULL THEN 1 ELSE 0 END) AS xray_tele,
        SUM(CASE WHEN [Overall impression (MO)]='Abnormal' THEN 1 ELSE 0 END) AS mo_abnormal,
        SUM(CASE WHEN [Overall impression (TELE)]='Abnormal' THEN 1 ELSE 0 END) AS tele_abnormal,
        SUM(CASE WHEN [Overall impression (MO)]='Abnormal'
              OR [Overall impression (TELE)]='Abnormal' THEN 1 ELSE 0 END) AS any_abnormal,
        SUM(CASE WHEN [Overall impression (MO)]='Normal'
              AND [Overall impression (TELE)]='Normal' THEN 1 ELSE 0 END) AS both_normal
    FROM joined
),

/* =========================
   Eligibility
   ========================= */
eligibility AS (
    SELECT 
        SUM(CASE WHEN [Eligible by Interview]='Yes' THEN 1 ELSE 0 END) AS interview_eligible,
        SUM(CASE WHEN [Eligible by Xray]='Yes' THEN 1 ELSE 0 END) AS xray_eligible,
        SUM(CASE WHEN [Eligible by Cy-TB]='Yes' THEN 1 ELSE 0 END) AS cytb_eligible,
        SUM(CASE WHEN [Is Eligible]='Yes' THEN 1 ELSE 0 END) AS total_sputum_eligible
    FROM joined
),

/* =========================
   FULL SPUTUM PIPELINE
   ========================= */
sputum_pipeline AS (
    SELECT
        -- 1st sample
        SUM(CASE WHEN [1st sample Received Date] IS NOT NULL THEN 1 ELSE 0 END) AS first_sample_received,
        SUM(CASE WHEN [Date of Report(1st)] IS NOT NULL THEN 1 ELSE 0 END) AS cbnaat_report_submitted,
        SUM(CASE WHEN UPPER([MTB(1st)])='MTB DETECTED HIGH' THEN 1 ELSE 0 END) AS mtb_1st_high,
        SUM(CASE WHEN UPPER([MTB(1st)])='MTB DETECTED MEDIUM' THEN 1 ELSE 0 END) AS mtb_1st_medium,
        SUM(CASE WHEN UPPER([MTB(1st)])='MTB DETECTED LOW' THEN 1 ELSE 0 END) AS mtb_1st_low,
        SUM(CASE WHEN UPPER([MTB(1st)]) LIKE 'MTB DETECTED%' THEN 1 ELSE 0 END) AS mtb_1st_total_detected,

        -- 2nd sample
        SUM(CASE WHEN [Send Date(2nd)] IS NOT NULL THEN 1 ELSE 0 END) AS second_sample_collected,
        SUM(CASE WHEN [Received Date(2nd)] IS NOT NULL THEN 1 ELSE 0 END) AS second_sample_received,
        SUM(CASE WHEN [Status(2nd)]='Accepted' THEN 1 ELSE 0 END) AS second_sample_accepted,
        SUM(CASE WHEN [Status(2nd)]='Pending' THEN 1 ELSE 0 END) AS second_sample_pending,
        SUM(CASE WHEN [Status(2nd)]='Rejected' THEN 1 ELSE 0 END) AS second_sample_rejected,
        SUM(CASE WHEN [Smear microscopy result(2nd)]='1+' THEN 1 ELSE 0 END) AS second_smear_1plus,
        SUM(CASE WHEN [Smear microscopy result(2nd)]='2+' THEN 1 ELSE 0 END) AS second_smear_2plus,
        SUM(CASE WHEN [Smear microscopy result(2nd)]='Negative' THEN 1 ELSE 0 END) AS second_smear_negative,
        SUM(CASE WHEN [Smear microscopy result(2nd)]='Scanty' THEN 1 ELSE 0 END) AS second_smear_scanty,
        SUM(CASE WHEN [Smear microscopy result(2nd)] IN ('1+','2+','Scanty') THEN 1 ELSE 0 END) AS second_smear_total_positive,
        SUM(CASE WHEN [Culture result(2nd)]='Positive' THEN 1 ELSE 0 END) AS second_culture_positive,
        SUM(CASE WHEN [Culture result(2nd)]='Negative' THEN 1 ELSE 0 END) AS second_culture_negative,
        SUM(CASE WHEN [Culture result(2nd)]='Contaminated' THEN 1 ELSE 0 END) AS second_culture_contaminated,

        -- 3rd sample
        SUM(CASE WHEN [Send Date(3rd)] IS NOT NULL THEN 1 ELSE 0 END) AS third_sample_collected,
        SUM(CASE WHEN [Received Date(3rd)] IS NOT NULL THEN 1 ELSE 0 END) AS third_sample_received,
        SUM(CASE WHEN [Status(3rd)]='Accepted' THEN 1 ELSE 0 END) AS third_sample_accepted,
        SUM(CASE WHEN [Status(3rd)]='Pending' THEN 1 ELSE 0 END) AS third_sample_pending,
        SUM(CASE WHEN [Status(3rd)]='Rejected' THEN 1 ELSE 0 END) AS third_sample_rejected,
        SUM(CASE WHEN [Smear microscopy result(3rd)]='1+' THEN 1 ELSE 0 END) AS third_smear_1plus,
        SUM(CASE WHEN [Smear microscopy result(3rd)]='2+' THEN 1 ELSE 0 END) AS third_smear_2plus,
        SUM(CASE WHEN [Smear microscopy result(3rd)]='Negative' THEN 1 ELSE 0 END) AS third_smear_negative,
        SUM(CASE WHEN [Smear microscopy result(3rd)]='Scanty' THEN 1 ELSE 0 END) AS third_smear_scanty,
        SUM(CASE WHEN [Smear microscopy result(3rd)] IN ('1+','2+','Scanty') THEN 1 ELSE 0 END) AS third_smear_total_positive,
        SUM(CASE WHEN [Culture result(3rd)]='Positive' THEN 1 ELSE 0 END) AS third_culture_positive,
        SUM(CASE WHEN [Culture result(3rd)]='Negative' THEN 1 ELSE 0 END) AS third_culture_negative,
        SUM(CASE WHEN [Culture result(3rd)]='Contaminated' THEN 1 ELSE 0 END) AS third_culture_contaminated,
        SUM(CASE WHEN UPPER([MTB(3rd)])='MTB DETECTED HIGH' THEN 1 ELSE 0 END) AS mtb_3rd_high,
        SUM(CASE WHEN UPPER([MTB(3rd)])='MTB DETECTED MEDIUM' THEN 1 ELSE 0 END) AS mtb_3rd_medium,
        SUM(CASE WHEN UPPER([MTB(3rd)])='MTB DETECTED LOW' THEN 1 ELSE 0 END) AS mtb_3rd_low,
        SUM(CASE WHEN UPPER([MTB(3rd)]) LIKE 'MTB DETECTED%' THEN 1 ELSE 0 END) AS mtb_3rd_total_detected,

        -- Eligibility logic
        SUM(CASE WHEN [Eligible by Interview]='Yes' OR [Eligible by Xray]='Yes' THEN 1 ELSE 0 END) AS eligible_by_xray_or_interview,
        SUM(CASE WHEN [Eligible by Interview]='Yes' AND [Eligible by Xray]='Yes' THEN 1 ELSE 0 END) AS eligible_by_xray_and_interview
    FROM joined
)

-- =========================
-- FINAL KPI OUTPUT
-- =========================
SELECT '1. Enumerated population (N):', cnt FROM total_enum
UNION ALL SELECT '2. Ineligible population', cnt FROM ineligible
UNION ALL SELECT '2a. Ineligible Reason: ' + reason, cnt FROM ineligible_reasons
UNION ALL SELECT '3. Total Eligible', cnt FROM eligible
UNION ALL SELECT '4. Ready to Participate - Yes', cnt FROM rtp_yes
UNION ALL SELECT '5. Ready to Participate - No', cnt FROM rtp_no
UNION ALL SELECT '5a. RTP No Reason: ' + reason_category, cnt FROM rtp_no_reasons
UNION ALL SELECT metric, cnt FROM consent
UNION ALL SELECT metric, cnt FROM interview
UNION ALL SELECT '8. Total Xray Uploaded', cnt FROM xray
UNION ALL SELECT '8i. Any abnormal', any_abnormal FROM xray_breakdown
UNION ALL SELECT '9. Total Sputum Eligible', total_sputum_eligible FROM eligibility

-- 🔬 SPUTUM FINAL KPI OUTPUT
UNION ALL SELECT '10a. 1st Sample Received', first_sample_received FROM sputum_pipeline
UNION ALL SELECT '10b. CBNAAT Report Submitted', cbnaat_report_submitted FROM sputum_pipeline
UNION ALL SELECT '10c. MTB Detected (1st) - High', mtb_1st_high FROM sputum_pipeline
UNION ALL SELECT '10d. MTB Detected (1st) - Medium', mtb_1st_medium FROM sputum_pipeline
UNION ALL SELECT '10e. MTB Detected (1st) - Low', mtb_1st_low FROM sputum_pipeline
UNION ALL SELECT '10f. MTB Detected (1st) - Total', mtb_1st_total_detected FROM sputum_pipeline
UNION ALL SELECT '10g. 2nd Sample Collected', second_sample_collected FROM sputum_pipeline
UNION ALL SELECT '10h. 2nd Sample Received', second_sample_received FROM sputum_pipeline
UNION ALL SELECT '10i. 2nd Sample Accepted', second_sample_accepted FROM sputum_pipeline
UNION ALL SELECT '10j. 2nd Sample Pending', second_sample_pending FROM sputum_pipeline
UNION ALL SELECT '10k. 2nd Sample Rejected', second_sample_rejected FROM sputum_pipeline
UNION ALL SELECT '10l. 2nd Smear 1+', second_smear_1plus FROM sputum_pipeline
UNION ALL SELECT '10m. 2nd Smear 2+', second_smear_2plus FROM sputum_pipeline
UNION ALL SELECT '10n. 2nd Smear Negative', second_smear_negative FROM sputum_pipeline
UNION ALL SELECT '10o. 2nd Smear Scanty', second_smear_scanty FROM sputum_pipeline
UNION ALL SELECT '10p. 2nd Smear Total Positive', second_smear_total_positive FROM sputum_pipeline
UNION ALL SELECT '10q. 2nd Culture Positive', second_culture_positive FROM sputum_pipeline
UNION ALL SELECT '10r. 2nd Culture Negative', second_culture_negative FROM sputum_pipeline
UNION ALL SELECT '10s. 2nd Culture Contaminated', second_culture_contaminated FROM sputum_pipeline
UNION ALL SELECT '10t. 3rd Sample Collected', third_sample_collected FROM sputum_pipeline
UNION ALL SELECT '10u. 3rd Sample Received', third_sample_received FROM sputum_pipeline
UNION ALL SELECT '10v. 3rd Sample Accepted', third_sample_accepted FROM sputum_pipeline
UNION ALL SELECT '10w. 3rd Sample Pending', third_sample_pending FROM sputum_pipeline
UNION ALL SELECT '10x. 3rd Sample Rejected', third_sample_rejected FROM sputum_pipeline
UNION ALL SELECT '10y. 3rd Smear 1+', third_smear_1plus FROM sputum_pipeline
UNION ALL SELECT '10z. 3rd Smear 2+', third_smear_2plus FROM sputum_pipeline
UNION ALL SELECT '10aa. 3rd Smear Negative', third_smear_negative FROM sputum_pipeline
UNION ALL SELECT '10ab. 3rd Smear Scanty', third_smear_scanty FROM sputum_pipeline
UNION ALL SELECT '10ac. 3rd Smear Total Positive', third_smear_total_positive FROM sputum_pipeline
UNION ALL SELECT '10ad. 3rd Culture Positive', third_culture_positive FROM sputum_pipeline
UNION ALL SELECT '10ae. 3rd Culture Negative', third_culture_negative FROM sputum_pipeline
UNION ALL SELECT '10af. 3rd Culture Contaminated', third_culture_contaminated FROM sputum_pipeline
UNION ALL SELECT '10ag. MTB Detected (3rd) - High', mtb_3rd_high FROM sputum_pipeline
UNION ALL SELECT '10ah. MTB Detected (3rd) - Medium', mtb_3rd_medium FROM sputum_pipeline
UNION ALL SELECT '10ai. MTB Detected (3rd) - Low', mtb_3rd_low FROM sputum_pipeline
UNION ALL SELECT '10aj. MTB Detected (3rd) - Total', mtb_3rd_total_detected FROM sputum_pipeline
UNION ALL SELECT '10ak. Eligible by Xray OR Interview', eligible_by_xray_or_interview FROM sputum_pipeline
UNION ALL SELECT '10al. Eligible by Xray AND Interview', eligible_by_xray_and_interview FROM sputum_pipeline;
