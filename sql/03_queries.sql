-- =====================================================================
-- Bright Path Tutoring Centre: SQL answers to BUSINESS_QUESTIONS.md
-- "Today" is 2025-02-28, so "last month" is February 2025:
--     2025-02-01 00:00 UTC (inclusive)  to  2025-03-01 00:00 UTC (exclusive)
-- Definitions (MODEL.md): a session is DELIVERED when it is HELD and at least
-- one participant ATTENDED. The rate for a lesson is the student's rate on
-- the date the lesson took place: the row with the latest effective_from
-- on or before that date.
-- =====================================================================


-- ---------------------------------------------------------------------
-- Q1. How many sessions did each tutor deliver last month?
-- Counts delivered February sessions per tutor. The month and status filters
-- sit in the LEFT JOIN's ON clause (not WHERE), so tutors with none still
-- appear with 0 (Ms Owusu).
-- ---------------------------------------------------------------------
SELECT t.tutor_id,
       t.full_name                AS tutor,
       count(s.session_id)        AS sessions_delivered
FROM tutor t
LEFT JOIN session s
       ON s.tutor_id = t.tutor_id
      AND s.status   = 'HELD'
      AND s.start_at >= TIMESTAMPTZ '2025-02-01 00:00+00'
      AND s.start_at <  TIMESTAMPTZ '2025-03-01 00:00+00'
      AND EXISTS (SELECT 1
                  FROM session_participant p
                  WHERE p.session_id = s.session_id
                    AND p.outcome = 'ATTENDED')
GROUP BY t.tutor_id, t.full_name
ORDER BY sessions_delivered DESC, t.full_name;


-- ---------------------------------------------------------------------
-- Q2. Which subjects bring in the most revenue?
-- For each attended February lesson, finds the student's rate on the lesson
-- date (LATERAL picks the latest rate starting on or before it), multiplies
-- by hours taught, then totals by subject. Each attending student is billed
-- at their own rate, so this also works for group sessions.
-- ---------------------------------------------------------------------
SELECT sub.name                                         AS subject,
       count(*)                                         AS billable_lessons,
       round(sum(r.hourly_rate_ghs * s.duration_min / 60.0), 2) AS revenue_ghs
FROM session s
JOIN session_participant p ON p.session_id = s.session_id
                          AND p.outcome = 'ATTENDED'
JOIN subject sub           ON sub.subject_id = s.subject_id
JOIN LATERAL (
        SELECT sr.hourly_rate_ghs
        FROM student_rate sr
        WHERE sr.student_id = p.student_id
          AND sr.effective_from <= (s.start_at AT TIME ZONE 'UTC')::date
        ORDER BY sr.effective_from DESC
        LIMIT 1
     ) r ON true
WHERE s.status = 'HELD'
  AND s.start_at >= TIMESTAMPTZ '2025-02-01 00:00+00'
  AND s.start_at <  TIMESTAMPTZ '2025-03-01 00:00+00'
GROUP BY sub.name
ORDER BY revenue_ghs DESC;


-- ---------------------------------------------------------------------
-- Q3. Which students are slipping on attendance?
-- Counts each student's cancelled and no-show outcomes in February and keeps
-- those with two or more (HAVING filters after grouping). Rescheduled
-- lessons are not missed lessons, so they are not counted.
-- ---------------------------------------------------------------------
SELECT st.student_id,
       st.full_name                                          AS student,
       count(*) FILTER (WHERE p.outcome = 'CANCELLED')       AS cancelled,
       count(*) FILTER (WHERE p.outcome = 'NO_SHOW')         AS no_shows,
       count(*)                                              AS missed_total
FROM student st
JOIN session_participant p ON p.student_id = st.student_id
JOIN session s             ON s.session_id = p.session_id
WHERE p.outcome IN ('CANCELLED', 'NO_SHOW')
  AND s.start_at >= TIMESTAMPTZ '2025-02-01 00:00+00'
  AND s.start_at <  TIMESTAMPTZ '2025-03-01 00:00+00'
GROUP BY st.student_id, st.full_name
HAVING count(*) >= 2
ORDER BY missed_total DESC, st.full_name;


-- ---------------------------------------------------------------------
-- Q4. A session's full history, for a disputed bill.
-- Abena Osei's Science lesson held on 2025-02-19: one row per reschedule
-- (old slot -> new slot, who, when) with the rate charged for the lesson
-- and, for contrast, the rate in force on the old slot's date. LEFT JOIN
-- keeps the session visible even if it was never rescheduled.
-- Change the three literals in the WHERE to look up another session.
-- ---------------------------------------------------------------------
SELECT s.session_id,
       st.full_name                         AS student,
       sub.name                             AS subject,
       t.full_name                          AS tutor,
       s.start_at                           AS held_at,
       rs.old_start_at,
       rs.new_start_at,
       rs.reason,
       rs.changed_by,
       rs.changed_at,
       charged.hourly_rate_ghs              AS rate_charged_ghs,
       old_rate.hourly_rate_ghs             AS rate_on_old_slot_date_ghs
FROM session s
JOIN session_participant p ON p.session_id = s.session_id
JOIN student st            ON st.student_id = p.student_id
JOIN subject sub           ON sub.subject_id = s.subject_id
JOIN tutor t               ON t.tutor_id = s.tutor_id
LEFT JOIN session_reschedule rs ON rs.session_id = s.session_id
JOIN LATERAL (
        SELECT sr.hourly_rate_ghs
        FROM student_rate sr
        WHERE sr.student_id = st.student_id
          AND sr.effective_from <= (s.start_at AT TIME ZONE 'UTC')::date
        ORDER BY sr.effective_from DESC LIMIT 1
     ) charged ON true
LEFT JOIN LATERAL (
        SELECT sr.hourly_rate_ghs
        FROM student_rate sr
        WHERE sr.student_id = st.student_id
          AND sr.effective_from <= (rs.old_start_at AT TIME ZONE 'UTC')::date
        ORDER BY sr.effective_from DESC LIMIT 1
     ) old_rate ON true
WHERE st.full_name = 'Abena Osei'
  AND sub.name     = 'Science'
  AND s.status     = 'HELD'
  AND (s.start_at AT TIME ZONE 'UTC')::date = DATE '2025-02-19'
ORDER BY rs.old_start_at;


-- ---------------------------------------------------------------------
-- Q5. What was a student's rate on a given date?
-- Kojo Mensah on 2025-02-10: the latest rate that started on or before that
-- date. Change the name and date to ask about anyone.
-- ---------------------------------------------------------------------
SELECT st.full_name,
       sr.hourly_rate_ghs AS rate_ghs,
       sr.effective_from  AS rate_started
FROM student st
JOIN student_rate sr ON sr.student_id = st.student_id
WHERE st.full_name = 'Kojo Mensah'
  AND sr.effective_from <= DATE '2025-02-10'
ORDER BY sr.effective_from DESC
LIMIT 1;


-- =====================================================================
-- Extra checks (not asked for, but they prove the data is sound)
-- =====================================================================

-- C1. Tutor double-booking check. Lists any pair of overlapping, non-cancelled
-- sessions for one tutor. Must return 0 rows: the constraint guarantees it.
SELECT a.tutor_id, a.session_id AS session_a, b.session_id AS session_b, a.start_at
FROM session a
JOIN session b ON b.tutor_id = a.tutor_id
              AND b.session_id > a.session_id
              AND a.status <> 'CANCELLED' AND b.status <> 'CANCELLED'
              AND tstzrange(a.start_at, a.start_at + a.duration_min * INTERVAL '1 minute')
               && tstzrange(b.start_at, b.start_at + b.duration_min * INTERVAL '1 minute');

-- C2. Sessions taught outside the tutor's listed subjects (A9). Shows the
-- tutor list is out of date; the schema deliberately does not reject these.
SELECT t.full_name AS tutor, sub.name AS subject, count(*) AS sessions
FROM session s
JOIN tutor t    ON t.tutor_id = s.tutor_id
JOIN subject sub ON sub.subject_id = s.subject_id
WHERE NOT EXISTS (SELECT 1 FROM tutor_subject ts
                  WHERE ts.tutor_id = s.tutor_id AND ts.subject_id = s.subject_id)
GROUP BY t.full_name, sub.name
ORDER BY sessions DESC, tutor;
