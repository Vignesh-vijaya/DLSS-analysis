USE DLSS;

WITH ClusterList AS (
    SELECT 'West Godavari' as DT, 'Guravaigudem' as CL UNION ALL
    SELECT 'Prakasam', 'Idupulapadu' UNION ALL
    SELECT 'Morigaon', 'Killing Bagicha' UNION ALL
    SELECT 'Kamrup Metropolitan', 'Guwahati (M Corp.) WARD NO.-0013' UNION ALL
    SELECT 'Samastipur', 'Gaura Kalyanpur' UNION ALL
    SELECT 'Begusarai', 'Kusmaut' UNION ALL
    SELECT 'Nawada', 'Ratni' UNION ALL
    SELECT 'Raipur', 'Tilda Newra (M) WARD NO.-0007' UNION ALL
    SELECT 'North', 'Salem Pur Majra Burari' UNION ALL
    -- UPDATED: Exact match for Rajkot from your DB search
    SELECT 'Rajkot', 'Rajkot (M Corp.) WARD NO.-0014' UNION ALL 
    SELECT 'Ahmedabad', 'Ahmedabad (M Corp.) WARD NO.-0028' UNION ALL
    SELECT 'Bhiwani', 'Imlota (159)' UNION ALL
    SELECT 'Pashchimi Singhbhum-1', 'Kurposi' UNION ALL
    SELECT 'Chikkamagaluru', 'Lingadahalli Jodi' UNION ALL
    SELECT 'Chikkaballapura', 'Bisalahalli' UNION ALL
    SELECT 'Neemuch', 'Kanawati' UNION ALL
    SELECT 'Khargone', 'Roshya Ja.' UNION ALL
    SELECT 'Betul', 'Gubrel' UNION ALL
    SELECT 'Dhule', 'Bhadane' UNION ALL
    SELECT 'Thane', 'Mira-Bhayandar (M Corp.) WARD NO.-0002' UNION ALL
    SELECT 'Mumbai Suburban', 'Greater Mumbai (M Corp.) (Part) WARD NO.-1771' UNION ALL
    SELECT 'Pune', 'Pawaimal' UNION ALL
    SELECT 'Satara', 'Karandoshi' UNION ALL
    SELECT 'Imphal West', 'Mayang Imphal (MCl) WARD NO.-0003' UNION ALL
    SELECT 'Baleshwar', 'Chatirikhunta' UNION ALL
    SELECT 'Patiala', 'Nabha (M Cl) WARD NO.-0011' UNION ALL
    SELECT 'Alwar', 'Hameerpur' UNION ALL
    SELECT 'Ajmer', 'Kekri (M) WARD NO.-0011' UNION ALL
    SELECT 'Baran', 'Danta' UNION ALL
    SELECT 'Tiruvannamalai', 'Mamandur' UNION ALL
    SELECT 'Nagapattinam', 'Karunguni' UNION ALL
    SELECT 'Krishnagiri', 'Salinayanapalli' UNION ALL
    SELECT 'Tiruppur', 'Muthanampalayam (CT) WARD NO.-0001' UNION ALL
    SELECT 'Nalgonda', 'Golankonda' UNION ALL
    SELECT 'Ghaziabad', 'Ilaichipur' UNION ALL
    SELECT 'Aligarh', 'Nathpur' UNION ALL
    SELECT 'Mainpuri', 'Devpur Bharthra' UNION ALL
    SELECT 'Unnao', 'Bachhaura' UNION ALL
    SELECT 'Allahabad', 'Ulda' UNION ALL
    SELECT 'Gonda', 'Tendua Chokhria' UNION ALL
    SELECT 'Mirzapur', 'Baghaura' UNION ALL
    SELECT 'Dehradun', 'Virbhadra IDPL (ITS) WARD NO.-0001' UNION ALL
    SELECT 'Malda', 'Jhangra (CT) WARD NO.-0001' UNION ALL
    SELECT 'North 24 Parganas', 'Chak Tengramari' UNION ALL
    SELECT 'Hugli', 'Chilladangi' UNION ALL
    SELECT 'Purba Medinipur', 'Kayemgeria'
),

BaseParticipants AS (
    SELECT 
        p.PID, p.district, p.cluster, p.[Ready to Participant], p.[Interview Status],
        p.[Date of Inoculation], p.[Date of Result], p.[Eligible by Cy-TB], p.[Is Eligible],
        x.[x-ray uploaded date]
    FROM dbo.participant_info p
    INNER JOIN ClusterList cl 
        ON UPPER(LTRIM(RTRIM(p.cluster))) = UPPER(LTRIM(RTRIM(cl.CL)))
        AND UPPER(LTRIM(RTRIM(p.district))) = UPPER(LTRIM(RTRIM(cl.DT)))
    LEFT JOIN dbo.xray_details x ON p.PID = x.participant_id
),

EnumCounts AS (
    SELECT district, cluster, COUNT(DISTINCT PID) as total_enumerated
    FROM (
        SELECT PID, district, cluster FROM participant_info
        UNION ALL
        SELECT PID, district, cluster FROM participant_noteligibleinfo
    ) u
    WHERE EXISTS (
        SELECT 1 FROM ClusterList cl 
        WHERE UPPER(LTRIM(RTRIM(u.cluster))) = UPPER(LTRIM(RTRIM(cl.CL)))
        AND UPPER(LTRIM(RTRIM(u.district))) = UPPER(LTRIM(RTRIM(cl.DT)))
    )
    GROUP BY district, cluster
),

AggregatedMetrics AS (
    SELECT 
        district, cluster,
        SUM(CASE WHEN ([Ready to Participant] = 'Yes') 
                  OR ([Ready to Participant] IS NULL AND [Interview Status] = 'Completed') 
                  OR ([Ready to Participant] = 'No' AND [Interview Status] IN ('Completed', 'Partially Completed')) 
            THEN 1 ELSE 0 END) AS rtp_yes,
        SUM(CASE WHEN [Ready to Participant] = 'No' AND [Interview Status] NOT IN ('Completed', 'Partially Completed') 
            THEN 1 ELSE 0 END) AS rtp_no,
        SUM(CASE WHEN [Interview Status] = 'Completed' THEN 1 ELSE 0 END) AS interview_completed,
        SUM(CASE WHEN [x-ray uploaded date] IS NOT NULL THEN 1 ELSE 0 END) AS xray_uploaded,
        SUM(CASE WHEN [Date of Inoculation] IS NOT NULL THEN 1 ELSE 0 END) AS cytb_inoculated,
        SUM(CASE WHEN [Date of Result] IS NOT NULL THEN 1 ELSE 0 END) AS cytb_read,
        SUM(CASE WHEN [Eligible by Cy-TB] = 'Yes' THEN 1 ELSE 0 END) AS cytb_eligible,
        SUM(CASE WHEN [Is Eligible] = 'Yes' THEN 1 ELSE 0 END) AS total_sputum_eligible
    FROM BaseParticipants
    GROUP BY district, cluster
)

SELECT 
    ec.district, ec.cluster, ec.total_enumerated,
    am.rtp_yes, am.rtp_no, am.interview_completed, am.xray_uploaded,
    am.cytb_inoculated, am.cytb_read,
    (ISNULL(am.cytb_inoculated, 0) - ISNULL(am.cytb_read, 0)) as cytb_missed,
    am.cytb_eligible, am.total_sputum_eligible
FROM EnumCounts ec
LEFT JOIN AggregatedMetrics am 
    ON UPPER(LTRIM(RTRIM(ec.district))) = UPPER(LTRIM(RTRIM(am.district)))
    AND UPPER(LTRIM(RTRIM(ec.cluster))) = UPPER(LTRIM(RTRIM(am.cluster)))
ORDER BY ec.district, ec.cluster;