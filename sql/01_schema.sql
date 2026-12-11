-- =====================================================================
-- Bright Path Tutoring Centre: physical schema (PostgreSQL 16/17/18)
-- Run once against an empty database:  psql -d brightpath -f 01_schema.sql
-- Decisions referenced as A1..A18 are in MODEL.md.
-- =====================================================================

-- Needed so the exclusion constraint can mix equality (tutor_id) with
-- range overlap (time) in one GiST index.
CREATE EXTENSION IF NOT EXISTS btree_gist;

DROP TABLE IF EXISTS progress_note, session_reschedule, session_participant,
                     session, tutor_subject, subject, tutor,
                     student_rate, student, guardian, audit_log CASCADE;
DROP FUNCTION IF EXISTS forbid_change(), acting_user(), audit_row(),
                        log_reschedule(), cancel_participants() CASCADE;

-- ---------------------------------------------------------------------
-- People and reference data
-- ---------------------------------------------------------------------

CREATE TABLE guardian (
    guardian_id  bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    full_name    text NOT NULL CHECK (btrim(full_name) <> ''),
    phone        text,
    email        text NOT NULL CHECK (position('@' in email) > 1)
);
-- A14: "TETTEH.G@x" and "tetteh.g@x" are the same guardian.
CREATE UNIQUE INDEX guardian_email_uk ON guardian (lower(email));

CREATE TABLE student (
    student_id   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    -- RESTRICT: a guardian with students on file cannot be deleted
    -- (the family is who gets billed; the history must stay explainable).
    guardian_id  bigint NOT NULL REFERENCES guardian (guardian_id) ON DELETE RESTRICT,
    full_name    text NOT NULL CHECK (btrim(full_name) <> ''),
    active       boolean NOT NULL DEFAULT true   -- leave, don't delete
);
CREATE INDEX student_guardian_ix ON student (guardian_id);

CREATE TABLE tutor (
    tutor_id   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    full_name  text NOT NULL CHECK (btrim(full_name) <> ''),
    active     boolean NOT NULL DEFAULT true
);

CREATE TABLE subject (
    subject_id  bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name        text NOT NULL UNIQUE CHECK (btrim(name) <> '')
);

-- A9: what a tutor is qualified for. Information, not enforced on sessions.
-- CASCADE: pure link rows with no history value of their own.
CREATE TABLE tutor_subject (
    tutor_id    bigint NOT NULL REFERENCES tutor   (tutor_id)   ON DELETE CASCADE,
    subject_id  bigint NOT NULL REFERENCES subject (subject_id) ON DELETE CASCADE,
    PRIMARY KEY (tutor_id, subject_id)
);
CREATE INDEX tutor_subject_subject_ix ON tutor_subject (subject_id);

-- ---------------------------------------------------------------------
-- Rate history (A2, A3): append-only, effective-dated, per student
-- ---------------------------------------------------------------------

CREATE TABLE student_rate (
    -- RESTRICT: past rates explain past bills, so a student who has any
    -- rate history cannot be deleted.
    student_id        bigint NOT NULL REFERENCES student (student_id) ON DELETE RESTRICT,
    effective_from    date   NOT NULL,
    hourly_rate_ghs   numeric(8,2) NOT NULL CHECK (hourly_rate_ghs > 0),
    recorded_by       text   NOT NULL CHECK (btrim(recorded_by) <> ''),
    recorded_at       timestamptz NOT NULL DEFAULT now(),
    -- No effective_to: a rate runs until the next row starts, so gaps and
    -- overlaps are impossible by construction.
    PRIMARY KEY (student_id, effective_from)
);

CREATE FUNCTION forbid_change() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION '% is append-only: add a new row instead of changing history', TG_TABLE_NAME;
END $$;

CREATE TRIGGER student_rate_append_only
    BEFORE UPDATE OR DELETE ON student_rate
    FOR EACH ROW EXECUTE FUNCTION forbid_change();

-- ---------------------------------------------------------------------
-- Sessions
-- ---------------------------------------------------------------------

CREATE TABLE session (
    session_id    bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    -- RESTRICT on both: sessions are history; deactivate a tutor/subject
    -- rather than deleting one.
    tutor_id      bigint NOT NULL REFERENCES tutor   (tutor_id)   ON DELETE RESTRICT,
    subject_id    bigint NOT NULL REFERENCES subject (subject_id) ON DELETE RESTRICT,
    start_at      timestamptz NOT NULL,
    duration_min  integer NOT NULL CHECK (duration_min > 0),
    status        text NOT NULL DEFAULT 'SCHEDULED'
                  CHECK (status IN ('SCHEDULED', 'HELD', 'CANCELLED')),

    -- THE RULE (A7): a tutor can never hold two overlapping, non-cancelled
    -- sessions. The database refuses the second booking, whoever sends it.
    -- Half-open ranges: 15:00-16:00 and 16:00-17:00 do not collide.
    -- (AT TIME ZONE 'UTC' makes the expression IMMUTABLE, which indexes need.)
    CONSTRAINT session_no_tutor_overlap EXCLUDE USING gist (
        tutor_id WITH =,
        tsrange(start_at AT TIME ZONE 'UTC',
                (start_at AT TIME ZONE 'UTC') + make_interval(mins => duration_min)) WITH &&
    ) WHERE (status <> 'CANCELLED')
);
CREATE INDEX session_start_ix   ON session (start_at);
CREATE INDEX session_subject_ix ON session (subject_id);

-- A10: outcome is per student, so group sessions need no change.
CREATE TABLE session_participant (
    -- CASCADE from session: a participant row has no meaning without its
    -- session (and audit_log keeps the old values anyway).
    session_id  bigint NOT NULL REFERENCES session (session_id) ON DELETE CASCADE,
    -- RESTRICT: cannot delete a student who has taken part in a session.
    student_id  bigint NOT NULL REFERENCES student (student_id) ON DELETE RESTRICT,
    outcome     text NOT NULL DEFAULT 'BOOKED'
                CHECK (outcome IN ('BOOKED', 'ATTENDED', 'NO_SHOW', 'CANCELLED')),
    PRIMARY KEY (session_id, student_id)
);
CREATE INDEX participant_student_ix ON session_participant (student_id, outcome);

-- A1: every reschedule is a row here, written by trigger so it cannot be forgotten.
CREATE TABLE session_reschedule (
    reschedule_id  bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    session_id     bigint NOT NULL REFERENCES session (session_id) ON DELETE CASCADE,
    old_start_at   timestamptz NOT NULL,
    new_start_at   timestamptz NOT NULL,
    reason         text,
    changed_by     text NOT NULL,
    changed_at     timestamptz NOT NULL DEFAULT now(),
    CHECK (old_start_at <> new_start_at)
);
CREATE INDEX reschedule_session_ix ON session_reschedule (session_id, changed_at);

-- A15: notes live in the relational database, linked to the participant row.
CREATE TABLE progress_note (
    note_id     bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    session_id  bigint NOT NULL,
    student_id  bigint NOT NULL,
    body        text NOT NULL CHECK (btrim(body) <> ''),
    written_at  timestamptz NOT NULL DEFAULT now(),
    FOREIGN KEY (session_id, student_id)
        REFERENCES session_participant (session_id, student_id) ON DELETE CASCADE
);
CREATE INDEX note_session_ix ON progress_note (session_id, student_id);

-- ---------------------------------------------------------------------
-- Audit (A16): who changed what, and when. No foreign keys on purpose,
-- so the log outlives the rows it describes.
-- ---------------------------------------------------------------------

CREATE TABLE audit_log (
    audit_id    bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    table_name  text NOT NULL,
    row_key     text NOT NULL,
    action      text NOT NULL CHECK (action IN ('INSERT', 'UPDATE', 'DELETE')),
    old_values  jsonb,
    new_values  jsonb,
    changed_by  text NOT NULL,
    changed_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX audit_row_ix ON audit_log (table_name, row_key, changed_at);

-- The application names the acting user per transaction:
--     SET LOCAL app.actor = 'Centre manager';
-- If it forgets, the database login name is recorded instead (never blank).
CREATE FUNCTION acting_user() RETURNS text LANGUAGE sql STABLE AS $$
    SELECT coalesce(nullif(current_setting('app.actor', true), ''), current_user::text)
$$;

CREATE FUNCTION audit_row() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    j jsonb := to_jsonb(CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END);
    k text;
BEGIN
    k := CASE TG_TABLE_NAME
           WHEN 'session'             THEN j->>'session_id'
           WHEN 'session_participant' THEN (j->>'session_id') || '/' || (j->>'student_id')
         END;
    INSERT INTO audit_log (table_name, row_key, action, old_values, new_values, changed_by)
    VALUES (TG_TABLE_NAME, k, TG_OP,
            CASE WHEN TG_OP IN ('UPDATE', 'DELETE') THEN to_jsonb(OLD) END,
            CASE WHEN TG_OP IN ('INSERT', 'UPDATE') THEN to_jsonb(NEW) END,
            acting_user());
    RETURN NULL;
END $$;

CREATE TRIGGER session_audit
    AFTER INSERT OR UPDATE OR DELETE ON session
    FOR EACH ROW EXECUTE FUNCTION audit_row();
CREATE TRIGGER participant_audit
    AFTER INSERT OR UPDATE OR DELETE ON session_participant
    FOR EACH ROW EXECUTE FUNCTION audit_row();

-- Moving a session's time writes the reschedule history automatically.
-- An optional reason can be passed with:  SET LOCAL app.reason = '...';
CREATE FUNCTION log_reschedule() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO session_reschedule (session_id, old_start_at, new_start_at, reason, changed_by)
    VALUES (NEW.session_id, OLD.start_at, NEW.start_at,
            nullif(current_setting('app.reason', true), ''), acting_user());
    RETURN NULL;
END $$;

CREATE TRIGGER session_log_reschedule
    AFTER UPDATE OF start_at ON session
    FOR EACH ROW WHEN (OLD.start_at IS DISTINCT FROM NEW.start_at)
    EXECUTE FUNCTION log_reschedule();

-- A10: cancelling a session cancels its still-booked participants.
CREATE FUNCTION cancel_participants() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    UPDATE session_participant
       SET outcome = 'CANCELLED'
     WHERE session_id = NEW.session_id AND outcome = 'BOOKED';
    RETURN NULL;
END $$;

CREATE TRIGGER session_cancel_participants
    AFTER UPDATE OF status ON session
    FOR EACH ROW WHEN (NEW.status = 'CANCELLED' AND OLD.status <> 'CANCELLED')
    EXECUTE FUNCTION cancel_participants();
