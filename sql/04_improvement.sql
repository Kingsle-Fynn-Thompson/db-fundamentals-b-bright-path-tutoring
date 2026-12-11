-- =====================================================================
-- IMPROVEMENT BEYOND THE BRIEF: a single, trusted definition of "a billed lesson"
--
-- Problem it solves (from the brief): a parent disputes a bill and staff cannot
-- reconstruct it. Before, the answer needed joining six tables plus a
-- date-based rate lookup, and every report re-wrote that logic, so two reports
-- could quietly disagree.
--
-- v_lesson_bill has one row per billed lesson: who, which tutor and subject,
-- when it was held, the rate that applied that day and since when, the amount,
-- how often it was rescheduled and when it was first booked for. Reports and
-- bill look-ups read the same view, so the bill a parent sees and the revenue
-- the manager sees come from one definition and always agree.
--
-- No new index: the lookup "latest rate on or before a date" is already served
-- by the primary key (student_id, effective_from), and at this size extra
-- indexes would add write cost for no measurable gain.
-- =====================================================================

CREATE OR REPLACE VIEW v_lesson_bill AS
SELECT s.session_id,
       st.student_id,
       st.full_name                                  AS student,
       g.full_name                                   AS guardian,
       g.email                                       AS guardian_email,
       t.full_name                                   AS tutor,
       sub.name                                      AS subject,
       s.start_at                                    AS held_at,
       s.duration_min,
       r.hourly_rate_ghs                             AS rate_ghs,
       r.effective_from                              AS rate_in_force_since,
       round(r.hourly_rate_ghs * s.duration_min / 60.0, 2) AS amount_ghs,
       h.times_rescheduled,
       h.first_booked_for
FROM session s
JOIN session_participant p ON p.session_id = s.session_id
                          AND p.outcome = 'ATTENDED'
JOIN student st  ON st.student_id  = p.student_id
JOIN guardian g  ON g.guardian_id  = st.guardian_id
JOIN tutor t     ON t.tutor_id     = s.tutor_id
JOIN subject sub ON sub.subject_id = s.subject_id
JOIN LATERAL (
        SELECT sr.hourly_rate_ghs, sr.effective_from
        FROM student_rate sr
        WHERE sr.student_id = st.student_id
          AND sr.effective_from <= (s.start_at AT TIME ZONE 'UTC')::date
        ORDER BY sr.effective_from DESC
        LIMIT 1
     ) r ON true
LEFT JOIN LATERAL (
        SELECT count(*)                                              AS times_rescheduled,
               (array_agg(rs.old_start_at ORDER BY rs.reschedule_id))[1] AS first_booked_for
        FROM session_reschedule rs
        WHERE rs.session_id = s.session_id
     ) h ON true
WHERE s.status = 'HELD';

COMMENT ON VIEW v_lesson_bill IS
  'One row per billed lesson (held, student attended) with the rate in force on the day it was held.';


-- Use 1: answer a parent's dispute in one line.
SELECT student, tutor, subject, held_at, rate_ghs, rate_in_force_since,
       amount_ghs, times_rescheduled, first_booked_for
FROM v_lesson_bill
WHERE student = 'Abena Osei'
ORDER BY held_at;

-- Use 2: what one family owes for February (billing the guardian).
SELECT guardian, guardian_email, count(*) AS lessons, sum(amount_ghs) AS total_ghs
FROM v_lesson_bill
WHERE held_at >= TIMESTAMPTZ '2025-02-01 00:00+00'
  AND held_at <  TIMESTAMPTZ '2025-03-01 00:00+00'
GROUP BY guardian, guardian_email
ORDER BY total_ghs DESC;

-- Reconciliation: revenue by subject read from the view. It must equal Q2 in
-- 03_queries.sql (English 700, Science 620, French 440, Maths 340).
SELECT subject, sum(amount_ghs) AS revenue_ghs
FROM v_lesson_bill
WHERE held_at >= TIMESTAMPTZ '2025-02-01 00:00+00'
  AND held_at <  TIMESTAMPTZ '2025-03-01 00:00+00'
GROUP BY subject
ORDER BY revenue_ghs DESC;
