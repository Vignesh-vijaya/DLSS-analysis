USE DLSS;

WITH joined AS (
    -- Base CTE with early filtering and precomputed microbiological evidence
    SELECT
        p.PID,
        p.cluster,
        p.state,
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
        c.[MTB(3rd)],
        -- Precompute microbiological evidence count
        (
            (CASE WHEN [Smear microscopy result(2nd)] IN ('1+', '2+', 'Scanty') THEN 1 ELSE 0 END) +
            (CASE WHEN [Smear microscopy result(3rd)] IN ('1+', '2+', 'Scanty') THEN 1 ELSE 0 END) +
            (CASE WHEN [Culture result(2nd)] = 'Positive' THEN 1 ELSE 0 END) +
            (CASE WHEN [Culture result(3rd)] = 'Positive' THEN 1 ELSE 0 END) +
            (CASE WHEN UPPER([MTB(1st)]) LIKE 'MTB DETECTED%' THEN 1 ELSE 0 END) +
            (CASE WHEN UPPER([MTB(3rd)]) LIKE 'MTB DETECTED%' THEN 1 ELSE 0 END)
        ) AS microbio_evidence_count,
        -- Flag for any abnormal X-ray
        (CASE WHEN [Overall impression (MO)] = 'Abnormal' OR [Overall impression (TELE)] = 'Abnormal' THEN 1 ELSE 0 END) AS any_abnormal_xray
    FROM dbo.participant_info p
    LEFT JOIN dbo.participant_noteligibleinfo n ON p.PID = n.PID
    LEFT JOIN dbo.xray_details x ON p.PID = x.participant_id
    LEFT JOIN dbo.cdstdetail c ON p.PID = c.participant_id
    WHERE p.cluster NOT IN ('Pilot Cluster', 'Thiruvallaur City')
        --AND p.age < 15
),
-- Enumeration (per cluster)
total_enum AS (
    SELECT cluster, COUNT(*) AS cnt
    FROM dbo.participant_info
    WHERE cluster NOT IN ('Pilot Cluster', 'Thiruvallaur City')
        --AND age < 15
    GROUP BY cluster
),
-- Ineligible (per cluster)
ineligible AS (
    SELECT cluster, COUNT(*) AS cnt
    FROM dbo.participant_noteligibleinfo
    WHERE cluster NOT IN ('Pilot Cluster', 'Thiruvallaur City')
        --AND age < 15
    GROUP BY cluster
),
-- Ineligible Reasons (concatenated using FOR XML PATH)
ineligible_reasons AS (
    SELECT
        cluster,
        STUFF((
            SELECT '; ' + COALESCE(NULLIF(LTRIM(RTRIM([Reason For Not Eligible])), ''), 'Unknown') + ': ' + CAST(COUNT(*) AS VARCHAR(10))
            FROM dbo.participant_noteligibleinfo n2
            WHERE n2.cluster = n1.cluster
                AND n2.cluster NOT IN ('Pilot Cluster', 'Thiruvallaur City')
                --AND n2.age < 15
            GROUP BY COALESCE(NULLIF(LTRIM(RTRIM([Reason For Not Eligible])), ''), 'Unknown')
            FOR XML PATH(''), TYPE
        ).value('.', 'NVARCHAR(MAX)'), 1, 2, '') AS ineligible_reasons
    FROM dbo.participant_noteligibleinfo n1
    WHERE cluster NOT IN ('Pilot Cluster', 'Thiruvallaur City')
        --AND age < 15
    GROUP BY cluster
),
-- Eligible (per cluster)
eligible AS (
    SELECT cluster, COUNT(*) AS cnt
    FROM joined
    GROUP BY cluster
),
-- Ready to Participate - Yes (per cluster)
rtp_yes AS (
    SELECT cluster, COUNT(*) AS cnt
    FROM joined
    WHERE [Ready to Participant] = 'Yes'
        OR ([Ready to Participant] IS NULL AND [Interview Status] = 'Completed')
        OR ([Ready to Participant] = 'No' AND [Interview Status] IN ('Completed', 'Partially Completed'))
    GROUP BY cluster
),
-- Ready to Participate - No (per cluster)
rtp_no AS (
    SELECT cluster, COUNT(*) AS cnt
    FROM joined
    WHERE [Ready to Participant] = 'No'
    GROUP BY cluster
),
-- RTP No Reasons (concatenated using FOR XML PATH)
rtp_no_reasons AS (
    SELECT
        cluster,
        STUFF((
            SELECT '; ' + COALESCE(
                NULLIF(LTRIM(RTRIM([Reason For Non Participation])), 'Others (please specify)'),
                NULLIF(LTRIM(RTRIM([Reason For Non Participation Other])), ''),
                'Unknown'
            ) + ': ' + CAST(COUNT(*) AS VARCHAR(10))
            FROM joined j2
            WHERE j2.cluster = j1.cluster
                AND j2.[Ready to Participant] = 'No'
            GROUP BY COALESCE(
                NULLIF(LTRIM(RTRIM([Reason For Non Participation])), 'Others (please specify)'),
                NULLIF(LTRIM(RTRIM([Reason For Non Participation Other])), ''),
                'Unknown'
            )
            FOR XML PATH(''), TYPE
        ).value('.', 'NVARCHAR(MAX)'), 1, 2, '') AS rtp_no_reasons
    FROM joined j1
    WHERE [Ready to Participant] = 'No'
    GROUP BY cluster
),
-- Consent (per cluster)
consent AS (
    SELECT
        cluster,
        SUM(CASE WHEN Consent = 'Yes' THEN 1 ELSE 0 END) AS consent_yes,
        SUM(CASE WHEN Consent = 'No' THEN 1 ELSE 0 END) AS consent_no,
        SUM(CASE WHEN NULLIF(LTRIM(RTRIM(Consent)), '') IS NULL THEN 1 ELSE 0 END) AS consent_blank
    FROM joined
    GROUP BY cluster
),
-- Interview (per cluster)
interview AS (
    SELECT
        cluster,
        SUM(CASE WHEN [Interview Status] = 'Completed' THEN 1 ELSE 0 END) AS interview_completed,
        SUM(CASE WHEN [Interview Status] = 'Partially Completed' THEN 1 ELSE 0 END) AS interview_partially_completed,
        SUM(CASE WHEN [Interview Status] = 'Not Started' THEN 1 ELSE 0 END) AS interview_not_started
    FROM joined
    GROUP BY cluster
),
-- X-ray (per cluster)
xray AS (
    SELECT cluster, COUNT(*) AS cnt
    FROM joined
    WHERE [x-ray uploaded date] IS NOT NULL
    GROUP BY cluster
),
xray_breakdown AS (
    SELECT
        cluster,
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
    GROUP BY cluster
),
eligibility AS (
    SELECT
        cluster,
        SUM(CASE WHEN [Eligible by Interview] = 'Yes' THEN 1 ELSE 0 END) AS interview_eligible,
        SUM(CASE WHEN [Eligible by Xray] = 'Yes' THEN 1 ELSE 0 END) AS xray_eligible,
        SUM(CASE WHEN [Eligible by Cy-TB] = 'Yes' THEN 1 ELSE 0 END) AS cytb_eligible,
        SUM(CASE WHEN [Is Eligible] = 'Yes' THEN 1 ELSE 0 END) AS total_sputum_eligible
    FROM joined
    GROUP BY cluster
),
tb_diagnosis AS (
    SELECT
        cluster,
        SUM(CASE WHEN (
            microbio_evidence_count >= 2
            OR (microbio_evidence_count = 1 AND any_abnormal_xray = 1)
        ) THEN 1 ELSE 0 END) AS microbiologically_confirmed_tb,
        SUM(CASE WHEN (
            microbio_evidence_count = 1
            AND any_abnormal_xray = 0
            AND (
                ([Overall impression (MO)] IS NULL OR [Overall impression (MO)] = 'Normal')
                AND ([Overall impression (TELE)] IS NULL OR [Overall impression (TELE)] = 'Normal')
            )
        ) THEN 1 ELSE 0 END) AS isolated_microbiologically_positive_tb,
        SUM(CASE WHEN (
            any_abnormal_xray = 1
            AND microbio_evidence_count = 0
        ) THEN 1 ELSE 0 END) AS clinically_diagnosed_tb
    FROM joined
    GROUP BY cluster
),
sputum_pipeline AS (
    SELECT
        cluster,
        SUM(CASE WHEN [1st sample Received Date] IS NOT NULL THEN 1 ELSE 0 END) AS first_sample_received,
        SUM(CASE WHEN [Date of Report(1st)] IS NOT NULL THEN 1 ELSE 0 END) AS cbnaat_report_submitted,
        SUM(CASE WHEN UPPER([MTB(1st)]) = 'MTB DETECTED HIGH' THEN 1 ELSE 0 END) AS mtb_1st_high,
        SUM(CASE WHEN UPPER([MTB(1st)]) = 'MTB DETECTED MEDIUM' THEN 1 ELSE 0 END) AS mtb_1st_medium,
        SUM(CASE WHEN UPPER([MTB(1st)]) = 'MTB DETECTED LOW' THEN 1 ELSE 0 END) AS mtb_1st_low,
        SUM(CASE WHEN UPPER([MTB(1st)]) LIKE 'MTB DETECTED%' THEN 1 ELSE 0 END) AS mtb_1st_total_detected,
        SUM(CASE WHEN [Send Date(2nd)] IS NOT NULL THEN 1 ELSE 0 END) AS second_sample_collected,
        SUM(CASE WHEN [Received Date(2nd)] IS NOT NULL THEN 1 ELSE 0 END) AS second_sample_received,
        SUM(CASE WHEN [Status(2nd)] = 'Accepted' THEN 1 ELSE 0 END) AS second_sample_accepted,
        SUM(CASE WHEN [Status(2nd)] = 'Pending' THEN 1 ELSE 0 END) AS second_sample_pending,
        SUM(CASE WHEN [Status(2nd)] = 'Rejected' THEN 1 ELSE 0 END) AS second_sample_rejected,
        SUM(CASE WHEN [Smear microscopy result(2nd)] = '1+' THEN 1 ELSE 0 END) AS second_smear_1plus,
        SUM(CASE WHEN [Smear microscopy result(2nd)] = '2+' THEN 1 ELSE 0 END) AS second_smear_2plus,
        SUM(CASE WHEN [Smear microscopy result(2nd)] = 'Negative' THEN 1 ELSE 0 END) AS second_smear_negative,
        SUM(CASE WHEN [Smear microscopy result(2nd)] = 'Scanty' THEN 1 ELSE 0 END) AS second_smear_scanty,
        SUM(CASE WHEN [Smear microscopy result(2nd)] IN ('1+', '2+', 'Scanty') THEN 1 ELSE 0 END) AS second_smear_total_positive,
        SUM(CASE WHEN [Culture result(2nd)] = 'Positive' THEN 1 ELSE 0 END) AS second_culture_positive,
        SUM(CASE WHEN [Culture result(2nd)] = 'Negative' THEN 1 ELSE 0 END) AS second_culture_negative,
        SUM(CASE WHEN [Culture result(2nd)] = 'Contaminated' THEN 1 ELSE 0 END) AS second_culture_contaminated,
        SUM(CASE WHEN [Send Date(3rd)] IS NOT NULL THEN 1 ELSE 0 END) AS third_sample_collected,
        SUM(CASE WHEN [Received Date(3rd)] IS NOT NULL THEN 1 ELSE 0 END) AS third_sample_received,
        SUM(CASE WHEN [Status(3rd)] = 'Accepted' THEN 1 ELSE 0 END) AS third_sample_accepted,
        SUM(CASE WHEN [Status(3rd)] = 'Pending' THEN 1 ELSE 0 END) AS third_sample_pending,
        SUM(CASE WHEN [Status(3rd)] = 'Rejected' THEN 1 ELSE 0 END) AS third_sample_rejected,
        SUM(CASE WHEN [Smear microscopy result(3rd)] = '1+' THEN 1 ELSE 0 END) AS third_smear_1plus,
        SUM(CASE WHEN [Smear microscopy result(3rd)] = '2+' THEN 1 ELSE 0 END) AS third_smear_2plus,
        SUM(CASE WHEN [Smear microscopy result(3rd)] = 'Negative' THEN 1 ELSE 0 END) AS third_smear_negative,
        SUM(CASE WHEN [Smear microscopy result(3rd)] = 'Scanty' THEN 1 ELSE 0 END) AS third_smear_scanty,
        SUM(CASE WHEN [Smear microscopy result(3rd)] IN ('1+', '2+', 'Scanty') THEN 1 ELSE 0 END) AS third_smear_total_positive,
        SUM(CASE WHEN [Culture result(3rd)] = 'Positive' THEN 1 ELSE 0 END) AS third_culture_positive,
        SUM(CASE WHEN [Culture result(3rd)] = 'Negative' THEN 1 ELSE 0 END) AS third_culture_negative,
        SUM(CASE WHEN [Culture result(3rd)] = 'Contaminated' THEN 1 ELSE 0 END) AS third_culture_contaminated,
        SUM(CASE WHEN UPPER([MTB(3rd)]) = 'MTB DETECTED HIGH' THEN 1 ELSE 0 END) AS mtb_3rd_high,
        SUM(CASE WHEN UPPER([MTB(3rd)]) = 'MTB DETECTED MEDIUM' THEN 1 ELSE 0 END) AS mtb_3rd_medium,
        SUM(CASE WHEN UPPER([MTB(3rd)]) = 'MTB DETECTED LOW' THEN 1 ELSE 0 END) AS mtb_3rd_low,
        SUM(CASE WHEN UPPER([MTB(3rd)]) LIKE 'MTB DETECTED%' THEN 1 ELSE 0 END) AS mtb_3rd_total_detected,
        SUM(CASE WHEN [Eligible by Interview] = 'Yes' OR [Eligible by Xray] = 'Yes' THEN 1 ELSE 0 END) AS eligible_by_xray_or_interview,
        SUM(CASE WHEN [Eligible by Interview] = 'Yes' AND [Eligible by Xray] = 'Yes' THEN 1 ELSE 0 END) AS eligible_by_xray_and_interview
    FROM joined
    GROUP BY cluster
),
-- Cluster -> State mapping (take a single state per cluster; using MIN to handle possible duplicates)
cluster_state AS (
    SELECT cluster, MIN(state) AS state
    FROM joined
    GROUP BY cluster
)
-- Final pivoted report
SELECT
    t.cluster,
    cs.state AS state,
    t.cnt AS Enumerated_population,
    i.cnt AS Ineligible_population,
    ir.ineligible_reasons AS Ineligible_reasons,
    e.cnt AS Total_eligible,
    ry.cnt AS Ready_to_participate_yes,
    rn.cnt AS Ready_to_participate_no,
    rnr.rtp_no_reasons AS RTP_no_reasons,
    c.consent_yes AS Consent_yes,
    c.consent_no AS Consent_no,
    c.consent_blank AS Consent_blank,
    inv.interview_completed AS Interview_completed,
    inv.interview_partially_completed AS Interview_partially_completed,
    inv.interview_not_started AS Interview_not_started,
    x.cnt AS Total_xray_uploaded,
    xb.xray_mo AS Xray_read_by_MO,
    xb.xray_tele AS Xray_read_by_TELE,
    xb.xray_mo_or_tele AS Xray_read_by_MO_or_TELE,
    xb.xray_mo_and_tele AS Xray_read_by_MO_and_TELE,
    xb.mo_abnormal AS Xray_abnormal_by_MO,
    xb.mo_normal AS Xray_normal_by_MO,
    xb.tele_abnormal AS Xray_abnormal_by_TELE,
    xb.tele_normal AS Xray_normal_by_TELE,
    xb.any_abnormal AS Any_abnormal_MO_or_TELE,
    xb.both_normal AS Both_normal_MO_and_TELE,
    el.total_sputum_eligible AS Total_sputum_eligible,
    el.interview_eligible AS Eligible_by_interview,
    el.xray_eligible AS Eligible_by_xray,
    el.cytb_eligible AS Eligible_by_CyTB,
    sp.eligible_by_xray_or_interview AS Eligible_by_xray_or_interview,
    sp.eligible_by_xray_and_interview AS Eligible_by_xray_and_interview,
    sp.first_sample_received AS First_sample_received,
    sp.cbnaat_report_submitted AS CBNAAT_report_submitted,
    sp.mtb_1st_high AS MTB_1st_high,
    sp.mtb_1st_medium AS MTB_1st_medium,
    sp.mtb_1st_low AS MTB_1st_low,
    sp.mtb_1st_total_detected AS MTB_1st_total_detected,
    sp.second_sample_collected AS Second_sample_collected,
    sp.second_sample_received AS Second_sample_received,
    sp.second_sample_accepted AS Second_sample_accepted,
    sp.second_sample_pending AS Second_sample_pending,
    sp.second_sample_rejected AS Second_sample_rejected,
    sp.second_smear_1plus AS Second_smear_1plus,
    sp.second_smear_2plus AS Second_smear_2plus,
    sp.second_smear_negative AS Second_smear_negative,
    sp.second_smear_scanty AS Second_smear_scanty,
    sp.second_smear_total_positive AS Second_smear_total_positive,
    sp.second_culture_positive AS Second_culture_positive,
    sp.second_culture_negative AS Second_culture_negative,
    sp.second_culture_contaminated AS Second_culture_contaminated,
    sp.third_sample_collected AS Third_sample_collected,
    sp.third_sample_received AS Third_sample_received,
    sp.third_sample_accepted AS Third_sample_accepted,
    sp.third_sample_pending AS Third_sample_pending,
    sp.third_sample_rejected AS Third_sample_rejected,
    sp.third_smear_1plus AS Third_smear_1plus,
    sp.third_smear_2plus AS Third_smear_2plus,
    sp.third_smear_negative AS Third_smear_negative,
    sp.third_smear_scanty AS Third_smear_scanty,
    sp.third_smear_total_positive AS Third_smear_total_positive,
    sp.third_culture_positive AS Third_culture_positive,
    sp.third_culture_negative AS Third_culture_negative,
    sp.third_culture_contaminated AS Third_culture_contaminated,
    sp.mtb_3rd_high AS MTB_3rd_high,
    sp.mtb_3rd_medium AS MTB_3rd_medium,
    sp.mtb_3rd_low AS MTB_3rd_low,
    sp.mtb_3rd_total_detected AS MTB_3rd_total_detected,
    tb.microbiologically_confirmed_tb AS Microbiologically_confirmed_TB,
    tb.isolated_microbiologically_positive_tb AS Isolated_microbiologically_positive_TB,
    tb.clinically_diagnosed_tb AS Clinically_diagnosed_TB
FROM total_enum t
LEFT JOIN ineligible i ON t.cluster = i.cluster
LEFT JOIN ineligible_reasons ir ON t.cluster = ir.cluster
LEFT JOIN eligible e ON t.cluster = e.cluster
LEFT JOIN rtp_yes ry ON t.cluster = ry.cluster
LEFT JOIN rtp_no rn ON t.cluster = rn.cluster
LEFT JOIN rtp_no_reasons rnr ON t.cluster = rnr.cluster
LEFT JOIN consent c ON t.cluster = c.cluster
LEFT JOIN interview inv ON t.cluster = inv.cluster
LEFT JOIN xray x ON t.cluster = x.cluster
LEFT JOIN xray_breakdown xb ON t.cluster = xb.cluster
LEFT JOIN eligibility el ON t.cluster = el.cluster
LEFT JOIN sputum_pipeline sp ON t.cluster = sp.cluster
LEFT JOIN tb_diagnosis tb ON t.cluster = tb.cluster
LEFT JOIN cluster_state cs ON t.cluster = cs.cluster
ORDER BY t.cluster;
