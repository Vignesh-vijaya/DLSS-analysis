USE DLSS;

WITH all_participants AS (
    SELECT 
        p.State,
        p.District,
        p.Cluster,
        p.PID
    FROM participant_info p
    WHERE (p.cluster NOT IN ('Pilot Cluster', 'Thiruvallaur City') 
           OR p.cluster IS NULL)
      AND p.Age < 15

    UNION ALL

    SELECT 
        n.State,
        n.District,
        n.Cluster,
        n.PID
    FROM participant_noteligibleinfo n
    WHERE (n.cluster NOT IN ('Pilot Cluster', 'Thiruvallaur City') 
           OR n.cluster IS NULL)
      AND n.Age < 15
)
SELECT COUNT(*) AS total_enumeration
FROM all_participants;
