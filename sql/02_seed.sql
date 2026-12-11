-- =====================================================================
-- Bright Path Tutoring Centre: seed data (run after 01_schema.sql)
-- Generated from the CSV exports and cleaned per MODEL.md.
-- Cleaning decisions:
--   * Guardians/students split out; guardian emails lower-cased (A14).
--   * Every student's first rate starts 2025-01-01 (A4, placeholder to confirm
--     with the manager); the two logged changes start 2025-02-15.
--   * CSV sessions 36 -> 37 -> 38 are ONE lesson (A1): kept as session 38,
--     held 2025-02-19, with two reschedule rows. 36 and 37 are not loaded.
--   * CSV session 40 is NOT loaded: it double-books Mr Adjei with session 39
--     (2025-02-25 13:00). Kept the first recorded (39). See A8, open issue.
--   * Status mapping (A10): COMPLETED -> HELD+ATTENDED, NO_SHOW -> HELD+NO_SHOW,
--     CANCELLED -> CANCELLED+CANCELLED.
--   * Legacy rows are stamped 'legacy import' / import time: the original
--     who/when was never recorded (A16).
-- =====================================================================
BEGIN;
SET LOCAL app.actor = 'legacy import';

INSERT INTO guardian (guardian_id, full_name, phone, email) OVERRIDING SYSTEM VALUE VALUES
  (1, 'Mrs Osei', '0209990003', 'osei.g@example.com'),
  (2, 'Mrs Frimpong', '0244555001', 'frimpong.g@example.com'),
  (3, 'Mrs Quaye', '0244880007', 'quaye.g@example.com'),
  (4, 'Mr Tetteh', '0559990004', 'tetteh.g@example.com'),
  (5, 'Mr Mensah', '0201110002', 'mensah.g@example.com'),
  (6, 'Mrs Iddrisu', '0246660005', 'iddrisu.g@example.com'),
  (7, 'Mr Agbeko', '0277770006', 'agbeko.g@example.com');

INSERT INTO student (student_id, guardian_id, full_name) OVERRIDING SYSTEM VALUE VALUES
  (1, 1, 'Abena Osei'),
  (2, 2, 'Adwoa Frimpong'),
  (3, 3, 'Esi Quaye'),
  (4, 4, 'Fiifi Tetteh'),
  (5, 5, 'Kojo Mensah'),
  (6, 6, 'Maimuna Iddrisu'),
  (7, 7, 'Selorm Agbeko');

INSERT INTO tutor (tutor_id, full_name) OVERRIDING SYSTEM VALUE VALUES
  (1, 'Mr Adjei'),
  (2, 'Ms Bonsu'),
  (3, 'Mr Tetteh'),
  (4, 'Ms Owusu');

INSERT INTO subject (subject_id, name) OVERRIDING SYSTEM VALUE VALUES
  (1, 'Maths'),
  (2, 'Science'),
  (3, 'English'),
  (4, 'French');

INSERT INTO tutor_subject (tutor_id, subject_id) VALUES
  (1, 1),
  (1, 2),
  (2, 3),
  (2, 4),
  (3, 2),
  (3, 1),
  (4, 4),
  (4, 3);

-- Rates. Initial rate from 2025-01-01, then the two logged changes (Centre manager).
INSERT INTO student_rate (student_id, effective_from, hourly_rate_ghs, recorded_by) VALUES
  (1, '2025-01-01', 50, 'legacy import'),
  (2, '2025-01-01', 80, 'legacy import'),
  (3, '2025-01-01', 60, 'legacy import'),
  (4, '2025-01-01', 60, 'legacy import'),
  (5, '2025-01-01', 60, 'legacy import'),
  (6, '2025-01-01', 60, 'legacy import'),
  (7, '2025-01-01', 80, 'legacy import'),
  (5, '2025-02-15', 70, 'Centre manager'),
  (1, '2025-02-15', 60, 'Centre manager');

INSERT INTO session (session_id, tutor_id, subject_id, start_at, duration_min, status) OVERRIDING SYSTEM VALUE VALUES
  (1, 1, 2, '2025-02-03 16:00+00', 60, 'HELD'),
  (2, 3, 3, '2025-02-04 15:00+00', 60, 'HELD'),
  (3, 1, 2, '2025-02-04 16:00+00', 60, 'HELD'),
  (4, 3, 3, '2025-02-04 17:00+00', 60, 'HELD'),
  (5, 2, 2, '2025-02-05 15:00+00', 60, 'HELD'),
  (6, 2, 3, '2025-02-05 16:00+00', 60, 'HELD'),
  (7, 2, 4, '2025-02-05 17:00+00', 60, 'HELD'),
  (8, 1, 3, '2025-02-06 16:00+00', 60, 'HELD'),
  (9, 2, 4, '2025-02-06 17:00+00', 60, 'HELD'),
  (10, 1, 2, '2025-02-07 16:00+00', 60, 'HELD'),
  (11, 1, 1, '2025-02-07 17:00+00', 60, 'HELD'),
  (12, 3, 3, '2025-02-10 15:00+00', 60, 'HELD'),
  (13, 3, 4, '2025-02-11 15:00+00', 60, 'HELD'),
  (14, 3, 3, '2025-02-11 16:00+00', 60, 'HELD'),
  (15, 3, 4, '2025-02-11 17:00+00', 60, 'CANCELLED'),
  (16, 3, 4, '2025-02-12 15:00+00', 60, 'HELD'),
  (17, 2, 2, '2025-02-12 16:00+00', 60, 'HELD'),
  (18, 3, 2, '2025-02-12 17:00+00', 60, 'HELD'),
  (19, 1, 4, '2025-02-14 15:00+00', 60, 'HELD'),
  (20, 3, 2, '2025-02-17 16:00+00', 60, 'HELD'),
  (21, 2, 3, '2025-02-18 17:00+00', 60, 'HELD'),
  (22, 3, 3, '2025-02-19 15:00+00', 60, 'HELD'),
  (23, 1, 4, '2025-02-19 17:00+00', 60, 'HELD'),
  (24, 1, 1, '2025-02-20 15:00+00', 60, 'HELD'),
  (25, 2, 2, '2025-02-20 16:00+00', 60, 'HELD'),
  (26, 1, 3, '2025-02-21 16:00+00', 60, 'HELD'),
  (27, 1, 2, '2025-02-24 15:00+00', 60, 'HELD'),
  (28, 1, 3, '2025-02-24 17:00+00', 60, 'HELD'),
  (29, 1, 3, '2025-02-25 16:00+00', 60, 'HELD'),
  (30, 3, 1, '2025-02-26 16:00+00', 60, 'HELD'),
  (31, 3, 1, '2025-02-27 15:00+00', 60, 'HELD'),
  (32, 1, 4, '2025-02-27 17:00+00', 60, 'HELD'),
  (33, 2, 3, '2025-02-04 14:00+00', 60, 'HELD'),
  (34, 2, 3, '2025-02-11 14:00+00', 60, 'CANCELLED'),
  (35, 2, 3, '2025-02-18 14:00+00', 60, 'HELD'),
  (38, 3, 2, '2025-02-19 18:00+00', 60, 'HELD'),
  (39, 1, 1, '2025-02-25 13:00+00', 60, 'HELD'),
  (41, 2, 4, '2025-02-26 14:00+00', 60, 'HELD');

INSERT INTO session_participant (session_id, student_id, outcome) VALUES
  (1, 7, 'ATTENDED'),
  (2, 3, 'ATTENDED'),
  (3, 5, 'ATTENDED'),
  (4, 7, 'ATTENDED'),
  (5, 7, 'ATTENDED'),
  (6, 1, 'ATTENDED'),
  (7, 6, 'ATTENDED'),
  (8, 3, 'ATTENDED'),
  (9, 5, 'ATTENDED'),
  (10, 2, 'ATTENDED'),
  (11, 3, 'ATTENDED'),
  (12, 1, 'ATTENDED'),
  (13, 4, 'ATTENDED'),
  (14, 1, 'ATTENDED'),
  (15, 7, 'CANCELLED'),
  (16, 7, 'ATTENDED'),
  (17, 2, 'ATTENDED'),
  (18, 4, 'ATTENDED'),
  (19, 3, 'ATTENDED'),
  (20, 6, 'ATTENDED'),
  (21, 7, 'ATTENDED'),
  (22, 1, 'ATTENDED'),
  (23, 1, 'NO_SHOW'),
  (24, 5, 'ATTENDED'),
  (25, 5, 'NO_SHOW'),
  (26, 4, 'ATTENDED'),
  (27, 1, 'ATTENDED'),
  (28, 2, 'ATTENDED'),
  (29, 5, 'ATTENDED'),
  (30, 6, 'ATTENDED'),
  (31, 5, 'ATTENDED'),
  (32, 1, 'ATTENDED'),
  (33, 7, 'NO_SHOW'),
  (34, 7, 'CANCELLED'),
  (35, 7, 'NO_SHOW'),
  (38, 1, 'ATTENDED'),
  (39, 2, 'ATTENDED'),
  (41, 4, 'ATTENDED');

-- Reschedule history of session 38 (CSV rows 36 -> 37 -> 38).
INSERT INTO session_reschedule (session_id, old_start_at, new_start_at, reason, changed_by) VALUES
  (38, '2025-02-12 18:00+00', '2025-02-13 18:00+00', NULL, 'legacy import'),
  (38, '2025-02-13 18:00+00', '2025-02-19 18:00+00', NULL, 'legacy import');

-- Progress notes as exported (written_at = import time; original time not recorded).
INSERT INTO progress_note (session_id, student_id, body) VALUES
  (2, 3, 'Fractions now solid; start decimals next week.'),
  (4, 7, 'Fractions now solid; start decimals next week.'),
  (5, 7, 'Struggled with essay structure.'),
  (6, 1, 'Struggled with essay structure.'),
  (7, 6, 'Struggled with essay structure.'),
  (8, 3, 'Struggled with essay structure.'),
  (9, 5, 'Needs more practice reading aloud.'),
  (12, 1, 'Needs more practice reading aloud.'),
  (13, 4, 'Needs more practice reading aloud.'),
  (14, 1, 'Struggled with essay structure.'),
  (16, 7, 'Excellent progress, ahead of the class.'),
  (17, 2, 'Fractions now solid; start decimals next week.'),
  (18, 4, 'Fractions now solid; start decimals next week.'),
  (19, 3, 'Struggled with essay structure.'),
  (20, 6, 'Needs more practice reading aloud.'),
  (24, 5, 'Excellent progress, ahead of the class.'),
  (27, 1, 'Excellent progress, ahead of the class.'),
  (28, 2, 'Struggled with essay structure.'),
  (29, 5, 'Needs more practice reading aloud.'),
  (32, 1, 'Excellent progress, ahead of the class.');

-- Keep identity sequences ahead of the explicit ids used above.
SELECT setval(pg_get_serial_sequence('guardian','guardian_id'),  (SELECT max(guardian_id) FROM guardian));
SELECT setval(pg_get_serial_sequence('student','student_id'),    (SELECT max(student_id)  FROM student));
SELECT setval(pg_get_serial_sequence('tutor','tutor_id'),        (SELECT max(tutor_id)    FROM tutor));
SELECT setval(pg_get_serial_sequence('subject','subject_id'),    (SELECT max(subject_id)  FROM subject));
SELECT setval(pg_get_serial_sequence('session','session_id'),    (SELECT max(session_id)  FROM session));

COMMIT;
