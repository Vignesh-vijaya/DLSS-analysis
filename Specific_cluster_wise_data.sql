USE DLSS;

WITH joined AS (
    SELECT
        p.PID,
        p.cluster,
        p.state,
        p.[state group],
        p.district,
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

        (
            (CASE WHEN [Smear microscopy result(2nd)] IN ('1+','2+','Scanty') THEN 1 ELSE 0 END) +
            (CASE WHEN [Smear microscopy result(3rd)] IN ('1+','2+','Scanty') THEN 1 ELSE 0 END) +
            (CASE WHEN [Culture result(2nd)] = 'Positive' THEN 1 ELSE 0 END) +
            (CASE WHEN [Culture result(3rd)] = 'Positive' THEN 1 ELSE 0 END) +
            (CASE WHEN UPPER([MTB(1st)]) LIKE 'MTB DETECTED%' THEN 1 ELSE 0 END) +
            (CASE WHEN UPPER([MTB(3rd)]) LIKE 'MTB DETECTED%' THEN 1 ELSE 0 END)
        ) AS microbio_evidence_count,

        CASE 
            WHEN [Overall impression (MO)] = 'Abnormal'
              OR [Overall impression (TELE)] = 'Abnormal'
            THEN 1 ELSE 0 
        END AS any_abnormal_xray

    FROM dbo.participant_info p
    LEFT JOIN dbo.participant_noteligibleinfo n ON p.PID = n.PID
    LEFT JOIN dbo.xray_details x ON p.PID = x.participant_id
    LEFT JOIN dbo.cdstdetail c ON p.PID = c.participant_id
    WHERE LTRIM(RTRIM(p.state)) LIKE 'JK%'
),

total_enum AS (
    SELECT 
        cluster, state, [state group], district,
        COUNT(*) AS cnt
    FROM (
        SELECT PID, cluster, state, [state group], district
        FROM participant_info
        WHERE LTRIM(RTRIM(state)) LIKE 'JK%'

        UNION ALL

        SELECT PID, cluster, state, [state group], district
        FROM participant_noteligibleinfo
        WHERE LTRIM(RTRIM(state)) LIKE 'JK%'
    ) x
    GROUP BY cluster, state, [state group], district
),

ineligible AS (
    SELECT 
        cluster, state, [state group], district,
        COUNT(*) AS cnt
    FROM participant_noteligibleinfo
    WHERE LTRIM(RTRIM(state)) LIKE 'JK%'
    GROUP BY cluster, state, [state group], district
),

ineligible_reasons AS (
    SELECT
        n1.cluster, n1.state, n1.[state group], n1.district,
        STUFF((
            SELECT '; ' + 
                   COALESCE(NULLIF(LTRIM(RTRIM(n2.[Reason For Not Eligible])), ''), 'Unknown')
                   + ': ' + CAST(COUNT(*) AS VARCHAR(10))
            FROM participant_noteligibleinfo n2
            WHERE n2.cluster = n1.cluster
              AND n2.state = n1.state
              AND n2.[state group] = n1.[state group]
              AND n2.district = n1.district
              AND LTRIM(RTRIM(n2.state)) LIKE 'JK%'
            GROUP BY COALESCE(NULLIF(LTRIM(RTRIM(n2.[Reason For Not Eligible])), ''), 'Unknown')
            FOR XML PATH('')
        ),1,2,'') AS ineligible_reasons
    FROM participant_noteligibleinfo n1
    WHERE LTRIM(RTRIM(n1.state)) LIKE 'JK%'
    GROUP BY cluster, state, [state group], district
),

eligible AS (
    SELECT
        p.cluster, p.state, p.[state group], p.district,
        COUNT(*) AS cnt
    FROM participant_info p
    LEFT JOIN participant_noteligibleinfo n ON p.PID = n.PID
    WHERE n.PID IS NULL
      AND LTRIM(RTRIM(p.state)) LIKE 'JK%'
    GROUP BY p.cluster, p.state, p.[state group], p.district
),

rtp_yes AS (
    SELECT cluster, state, [state group], district,
        COUNT(*) AS cnt
    FROM joined
    WHERE [Ready to Participant] = 'Yes'
       OR ([Ready to Participant] IS NULL AND [Interview Status] = 'Completed')
       OR ([Ready to Participant] = 'No' AND [Interview Status] IN ('Completed','Partially Completed'))
    GROUP BY cluster, state, [state group], district
),

rtp_no AS (
    SELECT cluster, state, [state group], district,
        COUNT(*) AS cnt
    FROM joined
    WHERE [Ready to Participant] = 'No'
    GROUP BY cluster, state, [state group], district
),

rtp_no_reasons AS (
    SELECT
        j1.cluster, j1.state, j1.[state group], j1.district,
        STUFF((
            SELECT '; ' +
                   COALESCE(
                       NULLIF(LTRIM(RTRIM(j2.[Reason For Non Participation])), 'Others (please specify)'),
                       NULLIF(LTRIM(RTRIM(j2.[Reason For Non Participation Other])), ''),
                       'Unknown'
                   ) + ': ' + CAST(COUNT(*) AS VARCHAR(10))
            FROM joined j2
            WHERE j2.cluster = j1.cluster
              AND j2.state = j1.state
              AND j2.[state group] = j1.[state group]
              AND j2.district = j1.district
              AND j2.[Ready to Participant] = 'No'
            GROUP BY COALESCE(
                       NULLIF(LTRIM(RTRIM(j2.[Reason For Non Participation])), 'Others (please specify)'),
                       NULLIF(LTRIM(RTRIM(j2.[Reason For Non Participation Other])), ''),
                       'Unknown'
                   )
            FOR XML PATH('')
        ),1,2,'') AS rtp_no_reasons
    FROM joined j1
    WHERE j1.[Ready to Participant] = 'No'
    GROUP BY cluster, state, [state group], district
),

consent AS (
    SELECT 
        cluster, state, [state group], district,
        SUM(CASE WHEN Consent='Yes' THEN 1 ELSE 0 END) AS consent_yes,
        SUM(CASE WHEN Consent='No'  THEN 1 ELSE 0 END) AS consent_no,
        SUM(CASE WHEN NULLIF(LTRIM(RTRIM(Consent)),'') IS NULL THEN 1 ELSE 0 END) AS consent_blank
    FROM joined
    GROUP BY cluster, state, [state group], district
),

interview AS (
    SELECT 
        cluster, state, [state group], district,
        SUM(CASE WHEN [Interview Status]='Completed' THEN 1 ELSE 0 END) AS interview_completed,
        SUM(CASE WHEN [Interview Status]='Partially Completed' THEN 1 ELSE 0 END) AS interview_partially_completed,
        SUM(CASE WHEN [Interview Status]='Not Started' THEN 1 ELSE 0 END) AS interview_not_started
    FROM joined
    GROUP BY cluster, state, [state group], district
),

xray AS (
    SELECT cluster, state, [state group], district,
        COUNT(*) AS cnt
    FROM joined
    WHERE [x-ray uploaded date] IS NOT NULL
    GROUP BY cluster, state, [state group], district
),

xray_breakdown AS (
    SELECT cluster, state, [state group], district,
        SUM(CASE WHEN [Overall impression (MO)]='Abnormal' THEN 1 ELSE 0 END) AS mo_abnormal,
        SUM(CASE WHEN [Overall impression (TELE)]='Abnormal' THEN 1 ELSE 0 END) AS tele_abnormal,
        SUM(CASE WHEN ([Overall impression (MO)]='Abnormal' OR [Overall impression (TELE)]='Abnormal')
                 THEN 1 ELSE 0 END) AS any_abnormal,
        SUM(CASE WHEN ([Overall impression (MO)]='Normal' AND [Overall impression (TELE)]='Normal')
                 THEN 1 ELSE 0 END) AS both_normal
    FROM joined
    GROUP BY cluster, state, [state group], district
),

eligibility AS (
    SELECT cluster, state, [state group], district,
        SUM(CASE WHEN [Is Eligible]='Yes' THEN 1 ELSE 0 END) AS total_sputum_eligible,
        SUM(CASE WHEN [Eligible by Interview]='Yes' THEN 1 ELSE 0 END) AS interview_eligible,
        SUM(CASE WHEN [Eligible by Xray]='Yes' THEN 1 ELSE 0 END) AS xray_eligible,
        SUM(CASE WHEN [Eligible by Cy-TB]='Yes' THEN 1 ELSE 0 END) AS cytb_eligible
    FROM joined
    GROUP BY cluster, state, [state group], district
),

tb_diagnosis AS (
    SELECT cluster, state, [state group], district,
        SUM(CASE WHEN (
            microbio_evidence_count >= 2
            OR (microbio_evidence_count = 1 AND any_abnormal_xray=1)
        ) THEN 1 ELSE 0 END) AS microbiologically_confirmed_tb,

        SUM(CASE WHEN (
            microbio_evidence_count = 1 AND any_abnormal_xray=0
        ) THEN 1 ELSE 0 END) AS isolated_microbiologically_positive_tb,

        SUM(CASE WHEN (
            microbio_evidence_count = 0 AND any_abnormal_xray=1
        ) THEN 1 ELSE 0 END) AS clinically_diagnosed_tb
    FROM joined
    GROUP BY cluster, state, [state group], district
),

sputum_pipeline AS (
    SELECT cluster, state, [state group], district,
        SUM(CASE WHEN [1st sample Received Date] IS NOT NULL THEN 1 ELSE 0 END) AS first_sample_received,
        SUM(CASE WHEN [Date of Report(1st)] IS NOT NULL THEN 1 ELSE 0 END) AS cbnaat_report_submitted,
        SUM(CASE WHEN UPPER([MTB(1st)]) LIKE 'MTB DETECTED%' THEN 1 ELSE 0 END) AS mtb_1st_total_detected,
        SUM(CASE WHEN [Send Date(2nd)] IS NOT NULL THEN 1 ELSE 0 END) AS second_sample_collected,
        SUM(CASE WHEN [Received Date(2nd)] IS NOT NULL THEN 1 ELSE 0 END) AS second_sample_received,
        SUM(CASE WHEN [Send Date(3rd)] IS NOT NULL THEN 1 ELSE 0 END) AS third_sample_collected,
        SUM(CASE WHEN [Received Date(3rd)] IS NOT NULL THEN 1 ELSE 0 END) AS third_sample_received
    FROM joined
    GROUP BY cluster, state, [state group], district
)

SELECT
    t.cluster,
    t.state,
    t.[state group],
    t.district,

    t.cnt AS enumerated_population,
    i.cnt AS ineligible_population,
    ir.ineligible_reasons,
    e.cnt AS total_eligible,

    ry.cnt AS ready_to_participate_yes,
    rn.cnt AS ready_to_participate_no,
    rnr.rtp_no_reasons,

    c.consent_yes,
    c.consent_no,
    c.consent_blank,

    inv.interview_completed,
    inv.interview_partially_completed,
    inv.interview_not_started,

    x.cnt AS total_xray_uploaded,

    xb.mo_abnormal,
    xb.tele_abnormal,
    xb.any_abnormal,
    xb.both_normal,

    el.total_sputum_eligible,
    el.interview_eligible,
    el.xray_eligible,
    el.cytb_eligible,

    sp.first_sample_received,
    sp.cbnaat_report_submitted,
    sp.mtb_1st_total_detected,
    sp.second_sample_collected,
    sp.second_sample_received,
    sp.third_sample_collected,
    sp.third_sample_received,

    tb.microbiologically_confirmed_tb,
    tb.isolated_microbiologically_positive_tb,
    tb.clinically_diagnosed_tb

FROM total_enum t
LEFT JOIN ineligible i 
  ON t.cluster=i.cluster AND t.state=i.state AND t.[state group]=i.[state group] AND t.district=i.district
LEFT JOIN ineligible_reasons ir 
  ON t.cluster=ir.cluster AND t.state=ir.state AND t.[state group]=ir.[state group] AND t.district=ir.district
LEFT JOIN eligible e 
  ON t.cluster=e.cluster AND t.state=e.state AND t.[state group]=e.[state group] AND t.district=e.district
LEFT JOIN rtp_yes ry 
  ON t.cluster=ry.cluster AND t.state=ry.state AND t.[state group]=ry.[state group] AND t.district=ry.district
LEFT JOIN rtp_no rn 
  ON t.cluster=rn.cluster AND t.state=rn.state AND t.[state group]=rn.[state group] AND t.district=rn.district
LEFT JOIN rtp_no_reasons rnr 
  ON t.cluster=rnr.cluster AND t.state=rnr.state AND t.[state group]=rnr.[state group] AND t.district=rnr.district
LEFT JOIN consent c 
  ON t.cluster=c.cluster AND t.state=c.state AND t.[state group]=c.[state group] AND t.district=c.district
LEFT JOIN interview inv 
  ON t.cluster=inv.cluster AND t.state=inv.state AND t.[state group]=inv.[state group] AND t.district=inv.district
LEFT JOIN xray x 
  ON t.cluster=x.cluster AND t.state=x.state AND t.[state group]=x.[state group] AND t.district=x.district
LEFT JOIN xray_breakdown xb 
  ON t.cluster=xb.cluster AND t.state=xb.state AND t.[state group]=xb.[state group] AND t.district=xb.district
LEFT JOIN eligibility el 
  ON t.cluster=el.cluster AND t.state=el.state AND t.[state group]=el.[state group] AND t.district=el.district
LEFT JOIN sputum_pipeline sp 
  ON t.cluster=sp.cluster AND t.state=sp.state AND t.[state group]=sp.[state group] AND t.district=sp.district
LEFT JOIN tb_diagnosis tb 
  ON t.cluster=tb.cluster AND t.state=tb.state AND t.[state group]=tb.[state group] AND t.district=tb.district

ORDER BY 
    t.[state group],
    t.state,
    t.district,
    t.cluster;
