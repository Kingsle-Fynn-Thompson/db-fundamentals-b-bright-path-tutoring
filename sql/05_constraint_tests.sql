-- =====================================================================
-- Proof that the business rules are enforced by the database itself.
-- Run after 01_schema.sql and 02_seed.sql. Each test tries something, then
-- undoes it, so the data is left untouched. Read the results in pgAdmin's
-- "Messages" tab (or the psql output): every line should start with PASS.
-- =====================================================================

-- T1  Double-booking, same start time, same tutor: must be refused.
DO $$ BEGIN
  BEGIN
    INSERT INTO session (tutor_id, subject_id, start_at, duration_min, status)
    VALUES (1, 1, '2025-02-25 13:00+00', 60, 'HELD');      -- Mr Adjei already has 39 here
    RAISE EXCEPTION 'allowed' USING ERRCODE = 'T0001';
  EXCEPTION
    WHEN exclusion_violation THEN RAISE NOTICE 'PASS T1: same tutor, same slot is refused';
    WHEN OTHERS THEN RAISE NOTICE 'FAIL T1: % %', SQLSTATE, SQLERRM;
  END;
END $$;

-- T2  Partial overlap (13:30 against a 13:00-14:00 lesson): must be refused.
DO $$ BEGIN
  BEGIN
    INSERT INTO session (tutor_id, subject_id, start_at, duration_min)
    VALUES (1, 1, '2025-02-25 13:30+00', 60);
    RAISE EXCEPTION 'allowed' USING ERRCODE = 'T0001';
  EXCEPTION
    WHEN exclusion_violation THEN RAISE NOTICE 'PASS T2: partly overlapping booking is refused';
    WHEN OTHERS THEN RAISE NOTICE 'FAIL T2: % %', SQLSTATE, SQLERRM;
  END;
END $$;

-- T3  Moving (rescheduling) an existing session onto a busy slot: must be refused.
DO $$
DECLARE other bigint;
BEGIN
  SELECT session_id INTO other FROM session
   WHERE tutor_id = 1 AND session_id <> 39 AND status <> 'CANCELLED' LIMIT 1;
  BEGIN
    UPDATE session SET start_at = '2025-02-25 13:00+00' WHERE session_id = other;
    RAISE EXCEPTION 'allowed' USING ERRCODE = 'T0001';
  EXCEPTION
    WHEN exclusion_violation THEN RAISE NOTICE 'PASS T3: rescheduling onto a busy slot is refused';
    WHEN OTHERS THEN RAISE NOTICE 'FAIL T3: % %', SQLSTATE, SQLERRM;
  END;
END $$;

-- T4  Back-to-back lessons (14:00 right after 13:00-14:00) are fine.
DO $$ BEGIN
  BEGIN
    INSERT INTO session (tutor_id, subject_id, start_at, duration_min)
    VALUES (1, 1, '2025-02-25 14:00+00', 60);
    RAISE EXCEPTION 'ok' USING ERRCODE = 'T0002';
  EXCEPTION
    WHEN SQLSTATE 'T0002' THEN RAISE NOTICE 'PASS T4: back-to-back lessons are allowed';
    WHEN OTHERS THEN RAISE NOTICE 'FAIL T4: % %', SQLSTATE, SQLERRM;
  END;
END $$;

-- T5  A different tutor in the same slot is fine.
DO $$ BEGIN
  BEGIN
    INSERT INTO session (tutor_id, subject_id, start_at, duration_min)
    VALUES (2, 1, '2025-02-25 13:00+00', 60);
    RAISE EXCEPTION 'ok' USING ERRCODE = 'T0002';
  EXCEPTION
    WHEN SQLSTATE 'T0002' THEN RAISE NOTICE 'PASS T5: a different tutor can use the same slot';
    WHEN OTHERS THEN RAISE NOTICE 'FAIL T5: % %', SQLSTATE, SQLERRM;
  END;
END $$;

-- T6  Cancelling a session frees the slot for rebooking.
DO $$ BEGIN
  BEGIN
    UPDATE session SET status = 'CANCELLED' WHERE session_id = 39;
    INSERT INTO session (tutor_id, subject_id, start_at, duration_min)
    VALUES (1, 1, '2025-02-25 13:00+00', 60);
    RAISE EXCEPTION 'ok' USING ERRCODE = 'T0002';
  EXCEPTION
    WHEN SQLSTATE 'T0002' THEN RAISE NOTICE 'PASS T6: a cancelled session frees its slot';
    WHEN OTHERS THEN RAISE NOTICE 'FAIL T6: % %', SQLSTATE, SQLERRM;
  END;
END $$;

-- T7  Rate history cannot be overwritten or deleted.
DO $$ BEGIN
  BEGIN
    UPDATE student_rate SET hourly_rate_ghs = 1;
    RAISE EXCEPTION 'allowed' USING ERRCODE = 'T0001';
  EXCEPTION
    WHEN raise_exception THEN RAISE NOTICE 'PASS T7: changing a past rate is refused (%)', SQLERRM;
    WHEN OTHERS THEN RAISE NOTICE 'FAIL T7: % %', SQLSTATE, SQLERRM;
  END;
END $$;

-- T8  The same guardian email in a different case is a duplicate.
DO $$ BEGIN
  BEGIN
    INSERT INTO guardian (full_name, email) VALUES ('Copy', 'AGBEKO.G@EXAMPLE.COM');
    RAISE EXCEPTION 'allowed' USING ERRCODE = 'T0001';
  EXCEPTION
    WHEN unique_violation THEN RAISE NOTICE 'PASS T8: duplicate email (any case) is refused';
    WHEN OTHERS THEN RAISE NOTICE 'FAIL T8: % %', SQLSTATE, SQLERRM;
  END;
END $$;

-- T9  A student with history cannot be deleted.
DO $$ BEGIN
  BEGIN
    DELETE FROM student WHERE student_id = 1;
    RAISE EXCEPTION 'allowed' USING ERRCODE = 'T0001';
  EXCEPTION
    WHEN restrict_violation OR foreign_key_violation THEN
      RAISE NOTICE 'PASS T9: deleting a student who has sessions is refused';
    WHEN OTHERS THEN RAISE NOTICE 'FAIL T9: % %', SQLSTATE, SQLERRM;
  END;
END $$;

-- T10 A made-up status is refused.
DO $$ BEGIN
  BEGIN
    INSERT INTO session (tutor_id, subject_id, start_at, duration_min, status)
    VALUES (4, 1, '2025-03-01 09:00+00', 60, 'RESCHEDULED');
    RAISE EXCEPTION 'allowed' USING ERRCODE = 'T0001';
  EXCEPTION
    WHEN check_violation THEN RAISE NOTICE 'PASS T10: an invalid status is refused';
    WHEN OTHERS THEN RAISE NOTICE 'FAIL T10: % %', SQLSTATE, SQLERRM;
  END;
END $$;

-- T11 Moving a session writes the reschedule history and the audit trail by itself.
DO $$
DECLARE n_res int; n_aud int;
BEGIN
  BEGIN
    PERFORM set_config('app.actor', 'Centre manager', true);
    PERFORM set_config('app.reason', 'Parent asked', true);
    UPDATE session SET start_at = '2025-03-05 10:00+00' WHERE session_id = 1;
    SELECT count(*) INTO n_res FROM session_reschedule
     WHERE session_id = 1 AND changed_by = 'Centre manager' AND reason = 'Parent asked';
    SELECT count(*) INTO n_aud FROM audit_log
     WHERE table_name = 'session' AND row_key = '1' AND action = 'UPDATE' AND changed_by = 'Centre manager';
    IF n_res = 1 AND n_aud = 1 THEN RAISE EXCEPTION 'ok' USING ERRCODE = 'T0002';
    ELSE RAISE EXCEPTION 'missing history' USING ERRCODE = 'T0001'; END IF;
  EXCEPTION
    WHEN SQLSTATE 'T0002' THEN RAISE NOTICE 'PASS T11: a reschedule records history, who and when';
    WHEN OTHERS THEN RAISE NOTICE 'FAIL T11: % %', SQLSTATE, SQLERRM;
  END;
END $$;

-- T12 Group session: one tutor, one slot, three students, with no schema change.
DO $$
DECLARE sid bigint; n int;
BEGIN
  BEGIN
    INSERT INTO session (tutor_id, subject_id, start_at, duration_min)
    VALUES (4, 1, '2025-03-10 10:00+00', 60) RETURNING session_id INTO sid;
    INSERT INTO session_participant (session_id, student_id) VALUES (sid, 1), (sid, 2), (sid, 3);
    SELECT count(*) INTO n FROM session_participant WHERE session_id = sid;
    IF n = 3 THEN RAISE EXCEPTION 'ok' USING ERRCODE = 'T0002';
    ELSE RAISE EXCEPTION 'wrong count' USING ERRCODE = 'T0001'; END IF;
  EXCEPTION
    WHEN SQLSTATE 'T0002' THEN RAISE NOTICE 'PASS T12: a group session (1 tutor, 3 students) fits the schema as it is';
    WHEN OTHERS THEN RAISE NOTICE 'FAIL T12: % %', SQLSTATE, SQLERRM;
  END;
END $$;
