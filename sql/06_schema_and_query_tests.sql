-- =====================================================================
-- Regression tests for the SCHEMA and the QUERY ANSWERS.
-- Run after 01_schema.sql, 02_seed.sql and 04_improvement.sql.
-- Read the results in pgAdmin's "Messages" tab: every line should start with PASS.
-- Nothing is changed: the schema tests only read the catalog; the data tests only read rows.
-- The queries are copied from 03_queries.sql, so if you change one, change it here too.
-- =====================================================================

-- ---------------------------------------------------------------------
-- SCHEMA TESTS
-- ---------------------------------------------------------------------

-- S1  All eleven tables exist.
DO $$
DECLARE missing text;
BEGIN
  SELECT string_agg(t, ', ') INTO missing
  FROM unnest(ARRAY['guardian','student','student_rate','tutor','subject','tutor_subject',
                    'session','session_participant','session_reschedule','progress_note','audit_log']) t
  WHERE to_regclass('public.' || t) IS NULL;
  IF missing IS NULL THEN RAISE NOTICE 'PASS S1: all 11 tables exist';
  ELSE RAISE NOTICE 'FAIL S1: missing %', missing; END IF;
END $$;

-- S2  Every table has a primary key.
DO $$
DECLARE bad text;
BEGIN
  SELECT string_agg(c.relname, ', ') INTO bad
  FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'public' AND c.relkind = 'r'
    AND NOT EXISTS (SELECT 1 FROM pg_constraint k WHERE k.conrelid = c.oid AND k.contype = 'p');
  IF bad IS NULL THEN RAISE NOTICE 'PASS S2: every table has a primary key';
  ELSE RAISE NOTICE 'FAIL S2: no primary key on %', bad; END IF;
END $$;

-- S3  Every foreign key has a deliberate delete rule (RESTRICT or CASCADE), never the default.
DO $$
DECLARE bad text;
BEGIN
  SELECT string_agg(conrelid::regclass || '.' || conname, ', ') INTO bad
  FROM pg_constraint
  WHERE contype = 'f' AND connamespace = 'public'::regnamespace
    AND confdeltype NOT IN ('r', 'c');       -- r = RESTRICT, c = CASCADE
  IF bad IS NULL THEN RAISE NOTICE 'PASS S3: every foreign key states its delete rule';
  ELSE RAISE NOTICE 'FAIL S3: default delete rule on %', bad; END IF;
END $$;

-- S4  The delete rules match the business decisions in RATIONALE.md.
DO $$
DECLARE bad text;
BEGIN
  WITH expected(tbl, ref, rule) AS (VALUES
    ('student',             'guardian', 'r'),
    ('student_rate',        'student',  'r'),
    ('session',             'tutor',    'r'),
    ('session',             'subject',  'r'),
    ('session_participant', 'student',  'r'),
    ('session_participant', 'session',  'c'),
    ('session_reschedule',  'session',  'c'),
    ('progress_note',       'session_participant', 'c'),
    ('tutor_subject',       'tutor',    'c'),
    ('tutor_subject',       'subject',  'c'))
  SELECT string_agg(e.tbl || '->' || e.ref, ', ') INTO bad
  FROM expected e
  WHERE NOT EXISTS (SELECT 1 FROM pg_constraint k
                    WHERE k.contype = 'f' AND k.conrelid = ('public.' || e.tbl)::regclass
                      AND k.confrelid = ('public.' || e.ref)::regclass
                      AND k.confdeltype = e.rule::"char");
  IF bad IS NULL THEN RAISE NOTICE 'PASS S4: delete rules match the documented business rules';
  ELSE RAISE NOTICE 'FAIL S4: unexpected delete rule on %', bad; END IF;
END $$;

-- S5  The double-booking exclusion constraint is in place and ignores cancelled sessions.
DO $$
DECLARE def text;
BEGIN
  SELECT pg_get_constraintdef(oid) INTO def
  FROM pg_constraint WHERE conname = 'session_no_tutor_overlap' AND contype = 'x';
  IF def IS NOT NULL AND def LIKE '%tutor_id WITH =%' AND def LIKE '%CANCELLED%'
  THEN RAISE NOTICE 'PASS S5: tutor double-booking exclusion constraint exists';
  ELSE RAISE NOTICE 'FAIL S5: constraint missing or wrong: %', coalesce(def, 'not found'); END IF;
END $$;

-- S6  The rate table has no end date (so rate gaps and overlaps cannot exist) and is append-only.
DO $$
DECLARE has_end boolean; has_trigger boolean;
BEGIN
  SELECT EXISTS (SELECT 1 FROM information_schema.columns
                 WHERE table_name = 'student_rate' AND column_name IN ('effective_to', 'valid_to'))
    INTO has_end;
  SELECT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'student_rate_append_only' AND NOT tgisinternal)
    INTO has_trigger;
  IF NOT has_end AND has_trigger THEN RAISE NOTICE 'PASS S6: rate history is start-dated only and append-only';
  ELSE RAISE NOTICE 'FAIL S6: has_end=%, append-only trigger=%', has_end, has_trigger; END IF;
END $$;

-- S7  The audit, reschedule and cancel triggers are installed.
DO $$
DECLARE missing text;
BEGIN
  SELECT string_agg(t, ', ') INTO missing
  FROM unnest(ARRAY['session_audit','participant_audit','session_log_reschedule','session_cancel_participants']) t
  WHERE NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = t AND NOT tgisinternal);
  IF missing IS NULL THEN RAISE NOTICE 'PASS S7: audit, reschedule and cancel triggers exist';
  ELSE RAISE NOTICE 'FAIL S7: missing triggers %', missing; END IF;
END $$;

-- S8  Seed data has the expected size.
DO $$
DECLARE got text;
BEGIN
  SELECT concat_ws(',', (SELECT count(*) FROM guardian), (SELECT count(*) FROM student),
                        (SELECT count(*) FROM tutor), (SELECT count(*) FROM subject),
                        (SELECT count(*) FROM student_rate), (SELECT count(*) FROM session),
                        (SELECT count(*) FROM session_participant), (SELECT count(*) FROM session_reschedule))
    INTO got;
  IF got = '7,7,4,4,9,38,38,2' THEN RAISE NOTICE 'PASS S8: seed row counts are as expected';
  ELSE RAISE NOTICE 'FAIL S8: guardian,student,tutor,subject,rate,session,participant,reschedule = % (expected 7,7,4,4,9,38,38,2)', got; END IF;
END $$;

-- ---------------------------------------------------------------------
-- QUERY TESTS: each query's exact result is compared with the expected answer.
-- ---------------------------------------------------------------------

-- Q1  Sessions delivered per tutor in February, including the tutor with none.
DO $$
DECLARE actual jsonb;
BEGIN
  SELECT jsonb_object_agg(tutor, sessions_delivered) INTO actual FROM (
    SELECT t.full_name AS tutor, count(s.session_id) AS sessions_delivered
    FROM tutor t
    LEFT JOIN session s
           ON s.tutor_id = t.tutor_id AND s.status = 'HELD'
          AND s.start_at >= TIMESTAMPTZ '2025-02-01 00:00+00'
          AND s.start_at <  TIMESTAMPTZ '2025-03-01 00:00+00'
          AND EXISTS (SELECT 1 FROM session_participant p
                      WHERE p.session_id = s.session_id AND p.outcome = 'ATTENDED')
    GROUP BY t.tutor_id, t.full_name) q;
  IF actual = '{"Mr Adjei": 13, "Mr Tetteh": 12, "Ms Bonsu": 7, "Ms Owusu": 0}'::jsonb
  THEN RAISE NOTICE 'PASS Q1: sessions per tutor are right, and Ms Owusu appears with 0';
  ELSE RAISE NOTICE 'FAIL Q1: got %', actual; END IF;
END $$;

-- Q2  Revenue per subject uses the rate in force on the lesson date.
DO $$
DECLARE actual jsonb;
BEGIN
  SELECT jsonb_object_agg(subject, revenue_ghs) INTO actual FROM (
    SELECT sub.name AS subject, round(sum(r.hourly_rate_ghs * s.duration_min / 60.0), 2) AS revenue_ghs
    FROM session s
    JOIN session_participant p ON p.session_id = s.session_id AND p.outcome = 'ATTENDED'
    JOIN subject sub ON sub.subject_id = s.subject_id
    JOIN LATERAL (SELECT sr.hourly_rate_ghs FROM student_rate sr
                  WHERE sr.student_id = p.student_id
                    AND sr.effective_from <= (s.start_at AT TIME ZONE 'UTC')::date
                  ORDER BY sr.effective_from DESC LIMIT 1) r ON true
    WHERE s.status = 'HELD'
      AND s.start_at >= TIMESTAMPTZ '2025-02-01 00:00+00'
      AND s.start_at <  TIMESTAMPTZ '2025-03-01 00:00+00'
    GROUP BY sub.name) q;
  IF actual = '{"Maths": 340, "French": 440, "Science": 620, "English": 700}'::jsonb
  THEN RAISE NOTICE 'PASS Q2: revenue by subject is right (English 700, Science 620, French 440, Maths 340)';
  ELSE RAISE NOTICE 'FAIL Q2: got %', actual; END IF;
END $$;

-- Q3  Only Selorm Agbeko is slipping (4 missed); one-off misses and rescheduled lessons do not count.
DO $$
DECLARE actual jsonb;
BEGIN
  SELECT jsonb_object_agg(student, missed_total) INTO actual FROM (
    SELECT st.full_name AS student, count(*) AS missed_total
    FROM student st
    JOIN session_participant p ON p.student_id = st.student_id
    JOIN session s ON s.session_id = p.session_id
    WHERE p.outcome IN ('CANCELLED', 'NO_SHOW')
      AND s.start_at >= TIMESTAMPTZ '2025-02-01 00:00+00'
      AND s.start_at <  TIMESTAMPTZ '2025-03-01 00:00+00'
    GROUP BY st.student_id, st.full_name
    HAVING count(*) >= 2) q;
  IF actual = '{"Selorm Agbeko": 4}'::jsonb
  THEN RAISE NOTICE 'PASS Q3: only Selorm Agbeko is slipping (4 missed lessons)';
  ELSE RAISE NOTICE 'FAIL Q3: got %', actual; END IF;
END $$;

-- Q4  Abena's 19 Feb Science lesson: two reschedules in order, charged 60, and 50 on the old dates.
DO $$
DECLARE actual jsonb;
BEGIN
  SELECT jsonb_agg(jsonb_build_object(
           'old', to_char(rs.old_start_at AT TIME ZONE 'UTC', 'MM-DD'),
           'new', to_char(rs.new_start_at AT TIME ZONE 'UTC', 'MM-DD'),
           'charged', charged.hourly_rate_ghs,
           'old_rate', old_rate.hourly_rate_ghs) ORDER BY rs.old_start_at)
    INTO actual
  FROM session s
  JOIN session_participant p ON p.session_id = s.session_id
  JOIN student st ON st.student_id = p.student_id
  JOIN subject sub ON sub.subject_id = s.subject_id
  LEFT JOIN session_reschedule rs ON rs.session_id = s.session_id
  JOIN LATERAL (SELECT sr.hourly_rate_ghs FROM student_rate sr
                WHERE sr.student_id = st.student_id
                  AND sr.effective_from <= (s.start_at AT TIME ZONE 'UTC')::date
                ORDER BY sr.effective_from DESC LIMIT 1) charged ON true
  LEFT JOIN LATERAL (SELECT sr.hourly_rate_ghs FROM student_rate sr
                WHERE sr.student_id = st.student_id
                  AND sr.effective_from <= (rs.old_start_at AT TIME ZONE 'UTC')::date
                ORDER BY sr.effective_from DESC LIMIT 1) old_rate ON true
  WHERE st.full_name = 'Abena Osei' AND sub.name = 'Science' AND s.status = 'HELD'
    AND (s.start_at AT TIME ZONE 'UTC')::date = DATE '2025-02-19';
  IF actual = '[{"old":"02-12","new":"02-13","charged":60,"old_rate":50},
                {"old":"02-13","new":"02-19","charged":60,"old_rate":50}]'::jsonb
  THEN RAISE NOTICE 'PASS Q4: Abena''s lesson shows 2 reschedules, charged 60, old dates at 50';
  ELSE RAISE NOTICE 'FAIL Q4: got %', actual; END IF;
END $$;

-- Q5  Rate look-up, including the day before and the day of each rate change.
DO $$
DECLARE actual jsonb;
BEGIN
  SELECT jsonb_object_agg(k, rate) INTO actual FROM (
    SELECT c.k, (SELECT sr.hourly_rate_ghs FROM student st
                 JOIN student_rate sr ON sr.student_id = st.student_id
                 WHERE st.full_name = c.who AND sr.effective_from <= c.d
                 ORDER BY sr.effective_from DESC LIMIT 1) AS rate
    FROM (VALUES ('Kojo 10 Feb',  'Kojo Mensah', DATE '2025-02-10'),
                 ('Kojo 14 Feb',  'Kojo Mensah', DATE '2025-02-14'),
                 ('Kojo 15 Feb',  'Kojo Mensah', DATE '2025-02-15'),
                 ('Abena 14 Feb', 'Abena Osei',  DATE '2025-02-14'),
                 ('Abena 15 Feb', 'Abena Osei',  DATE '2025-02-15')) AS c(k, who, d)) q;
  IF actual = '{"Kojo 10 Feb":60,"Kojo 14 Feb":60,"Kojo 15 Feb":70,"Abena 14 Feb":50,"Abena 15 Feb":60}'::jsonb
  THEN RAISE NOTICE 'PASS Q5: rate look-up is right on both sides of the 15 Feb change';
  ELSE RAISE NOTICE 'FAIL Q5: got %', actual; END IF;
END $$;

-- Q6  The improvement view agrees with Q2 exactly (bill and revenue report cannot disagree).
DO $$
DECLARE actual jsonb;
BEGIN
  IF to_regclass('public.v_lesson_bill') IS NULL THEN
    RAISE NOTICE 'FAIL Q6: v_lesson_bill does not exist (run 04_improvement.sql)';
    RETURN;
  END IF;
  SELECT jsonb_object_agg(subject, revenue_ghs) INTO actual FROM (
    SELECT subject, sum(amount_ghs) AS revenue_ghs FROM v_lesson_bill
    WHERE held_at >= TIMESTAMPTZ '2025-02-01 00:00+00' AND held_at < TIMESTAMPTZ '2025-03-01 00:00+00'
    GROUP BY subject) q;
  IF actual = '{"Maths": 340, "French": 440, "Science": 620, "English": 700}'::jsonb
  THEN RAISE NOTICE 'PASS Q6: v_lesson_bill revenue equals the Q2 answer';
  ELSE RAISE NOTICE 'FAIL Q6: got %', actual; END IF;
END $$;

-- Q7  The view shows Abena's rescheduled lesson with its history.
DO $$
DECLARE r record;
BEGIN
  SELECT * INTO r FROM v_lesson_bill WHERE student = 'Abena Osei' AND subject = 'Science'
                   AND (held_at AT TIME ZONE 'UTC')::date = DATE '2025-02-19';
  IF r.rate_ghs = 60 AND r.times_rescheduled = 2
     AND (r.first_booked_for AT TIME ZONE 'UTC') = TIMESTAMP '2025-02-12 18:00'
  THEN RAISE NOTICE 'PASS Q7: bill view shows rate 60, rescheduled 2 times, first booked 12 Feb';
  ELSE RAISE NOTICE 'FAIL Q7: got rate %, times %, first booked %', r.rate_ghs, r.times_rescheduled, r.first_booked_for; END IF;
END $$;

-- Q8  No tutor is double-booked anywhere in the data (check C1 returns no rows).
DO $$
DECLARE n int;
BEGIN
  SELECT count(*) INTO n
  FROM session a JOIN session b ON b.tutor_id = a.tutor_id AND b.session_id > a.session_id
   AND a.status <> 'CANCELLED' AND b.status <> 'CANCELLED'
   AND tstzrange(a.start_at, a.start_at + a.duration_min * INTERVAL '1 minute')
    && tstzrange(b.start_at, b.start_at + b.duration_min * INTERVAL '1 minute');
  IF n = 0 THEN RAISE NOTICE 'PASS Q8: no overlapping bookings exist';
  ELSE RAISE NOTICE 'FAIL Q8: % overlapping pairs', n; END IF;
END $$;

-- Q9  The data-quality query finds the tutor-subject mismatches (5 pairs, 18 sessions).
DO $$
DECLARE pairs int; total int;
BEGIN
  SELECT count(*), coalesce(sum(n), 0) INTO pairs, total FROM (
    SELECT s.tutor_id, s.subject_id, count(*) AS n FROM session s
    WHERE NOT EXISTS (SELECT 1 FROM tutor_subject ts
                      WHERE ts.tutor_id = s.tutor_id AND ts.subject_id = s.subject_id)
    GROUP BY s.tutor_id, s.subject_id) q;
  IF pairs = 5 AND total = 18 THEN RAISE NOTICE 'PASS Q9: 5 tutor-subject mismatches covering 18 sessions';
  ELSE RAISE NOTICE 'FAIL Q9: % pairs, % sessions', pairs, total; END IF;
END $$;
