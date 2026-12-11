# MODEL.md: Bright Path Tutoring Centre

This document has four parts: what I found in the data, the conceptual ERD, the logical ERD, and the ambiguity log. The log is the core of it. Every place the brief or the data was unclear has a decision and a reason.

---

## 1. What the data and brief tell me

| Finding | Evidence | Consequence for the model |
|---|---|---|
| One tutor is already double-booked | Sessions 39 and 40: Mr Adjei, 2025-02-25 13:00, Adwoa Frimpong and Kojo Mensah | The database must refuse this by constraint (A7, A8) |
| A reschedule is stored as a chain of rows linked by a timestamp | Sessions 36 → 37 → 38 (Abena, Science, 12 Feb → 13 Feb → 19 Feb) | One lesson is being counted as three; reschedules need their own history (A1) |
| The rate column is the *current* rate on every row | Kojo shows 70 and Abena 60 even before 15 Feb | Rates need effective dates (A3) |
| The rate change log has no starting rate or date | `rate_changes.csv` has only old → new | Initial rates need an explicit start date (A4) |
| Tutor-subject list disagrees with what is taught | 18 of 41 sessions are outside the tutor's listed subjects | Decide if the list is a rule or a record (A9) |
| Student and guardian details repeat on every row | `sessions.csv` | Separate `student` and `guardian` (3NF) |
| A guardian shares a name with a tutor | Fiifi Tetteh's guardian is "Mr Tetteh"; tutor is also "Mr Tetteh" | Never use names as identity (A14) |
| Dirty email | Session 41: `TETTEH.G@example.com` vs `tetteh.g@example.com` | Case-insensitive uniqueness (A14) |
| Ms Owusu has no sessions | `tutors.csv` only | Q1 must use an outer join |
| Notes are repeated phrases, many unrelated to the subject | e.g. "Fractions now solid" on an English session | Notes are weak data; keep them off the critical path (A15) |

---

## 2. Conceptual ERD

Entities and relationships only. No attributes.

```mermaid
erDiagram
    GUARDIAN ||--o{ STUDENT : "is responsible for"
    STUDENT  ||--o{ STUDENT_RATE : "is charged under"
    STUDENT  }o--o{ SESSION : "takes part in"
    TUTOR    ||--o{ SESSION : "teaches"
    SUBJECT  ||--o{ SESSION : "is the topic of"
    TUTOR    }o--o{ SUBJECT : "is qualified in"
    SESSION  ||--o{ SESSION_RESCHEDULE : "has history of"
    SESSION  ||--o{ PROGRESS_NOTE : "produces"
    AUDIT_LOG }o--|| SESSION : "records changes to (by key, no FK)"
```

The many-to-many between STUDENT and SESSION is deliberate. Today every session has one student, but group sessions are coming, so a session must be able to have many students from the start (see section 5).

---

## 3. Logical ERD

Keys, attributes and cardinalities. `PK` = primary key, `FK` = foreign key, `UK` = unique.

```mermaid
erDiagram
    GUARDIAN {
        bigint guardian_id PK
        text full_name
        text phone
        text email UK "unique on lower(email)"
    }
    STUDENT {
        bigint student_id PK
        bigint guardian_id FK
        text full_name
        boolean active
    }
    STUDENT_RATE {
        bigint student_id PK, FK
        date effective_from PK
        numeric hourly_rate_ghs "CHECK > 0"
        text recorded_by
        timestamptz recorded_at
    }
    TUTOR {
        bigint tutor_id PK
        text full_name
        boolean active
    }
    SUBJECT {
        bigint subject_id PK
        text name UK
    }
    TUTOR_SUBJECT {
        bigint tutor_id PK, FK
        bigint subject_id PK, FK
    }
    SESSION {
        bigint session_id PK
        bigint tutor_id FK
        bigint subject_id FK
        timestamptz start_at
        int duration_min "CHECK > 0"
        text status "SCHEDULED, HELD, CANCELLED"
    }
    SESSION_PARTICIPANT {
        bigint session_id PK, FK
        bigint student_id PK, FK
        text outcome "BOOKED, ATTENDED, NO_SHOW, CANCELLED"
    }
    SESSION_RESCHEDULE {
        bigint reschedule_id PK
        bigint session_id FK
        timestamptz old_start_at
        timestamptz new_start_at
        text reason "nullable"
        text changed_by
        timestamptz changed_at
    }
    PROGRESS_NOTE {
        bigint note_id PK
        bigint session_id FK
        bigint student_id FK
        text body
        timestamptz written_at
    }
    AUDIT_LOG {
        bigint audit_id PK
        text table_name
        text row_key
        text action "INSERT, UPDATE, DELETE"
        jsonb old_values
        jsonb new_values
        text changed_by
        timestamptz changed_at
    }

    GUARDIAN ||--o{ STUDENT : "responsible for"
    STUDENT ||--o{ STUDENT_RATE : "rate history"
    STUDENT ||--o{ SESSION_PARTICIPANT : "attends"
    SESSION ||--|{ SESSION_PARTICIPANT : "has"
    TUTOR ||--o{ SESSION : "teaches"
    SUBJECT ||--o{ SESSION : "topic of"
    TUTOR ||--o{ TUTOR_SUBJECT : "qualified"
    SUBJECT ||--o{ TUTOR_SUBJECT : "taught by"
    SESSION ||--o{ SESSION_RESCHEDULE : "history"
    SESSION_PARTICIPANT ||--o{ PROGRESS_NOTE : "receives"
```

**Rules the model must make true by design** (the schema step will turn each into a constraint):

1. A tutor cannot have two non-cancelled sessions that overlap in time (exclusion constraint on `session`).
2. A past rate can always be found: rate rows are never overwritten, only added.
3. Every reschedule leaves a row in `session_reschedule`.
4. Every change to a session or participant row records who and when (`audit_log`, written by trigger).
5. A session can have one student or many without any structural change.

`AUDIT_LOG` has no foreign keys on purpose. It must outlive the rows it describes, including deleted ones.

---

## 4. Ambiguity log

### A1. Is a reschedule a new session or an event on the same session?
- **Options:** (a) each reschedule creates a new session row linked to the old one; (b) one session row whose time changes, with a history table of the moves.
- **Decision:** (b) `session_reschedule`.
- **Why:** One lesson should count once. Under (a), Abena's one Science lesson becomes three sessions, which distorts Q1 and Q2, and the Q4 history needs a recursive chain walk. Under (b), Q4 is a join. The seed data collapses sessions 36, 37 and 38 into one session (held 2025-02-19) with two reschedule rows.

### A2. Whom does a rate belong to?
- **Options:** student, subject, tutor, or student-and-subject.
- **Decision:** the student.
- **Why:** In the data each student has one rate across every subject and tutor (e.g. Selorm pays 80 for English, Science and French with different tutors), and the rate change log is per student. A subject or tutor rate is a possible future change and would be a new table, not a rebuild.

### A3. How is rate history stored?
- **Options:** (a) keep a current rate on `student` and log old values elsewhere; (b) one row per rate with `effective_from`, plus an optional `effective_to`; (c) `effective_from` only.
- **Decision:** (c). Primary key is `(student_id, effective_from)`. The rate on date D is the row with the latest `effective_from <= D`.
- **Why:** With (a) the old rate vanishes, which is the exact problem the business reported. (b) needs extra checks to prevent gaps and overlaps; (c) cannot have either. The table is append-only: a rate change inserts a row, and UPDATE/DELETE are blocked. Each row carries `recorded_by` and `recorded_at`, so "who changed the rate and when" is answered by the row itself.

### A4. What start date does a student's first rate have?
- **Unclear:** The log only holds old → new changes. Nothing says when 60 or 50 started.
- **Decision:** every student's first rate gets `effective_from = 2025-01-01`, labelled in the seed as "start of records".
- **Why:** The earliest session is 2025-02-03, so any date at or before it gives correct answers for this data. It is a placeholder the manager should confirm, and I will say so in the seed file.

### A5. Which date picks the rate when a rescheduled lesson crosses a rate change?
- **Case:** Abena's Science lesson was first booked for 12 Feb (rate 50) and held on 19 Feb (rate 60, changed 15 Feb).
- **Decision:** the rate on the date the lesson actually took place (60).
- **Why:** The brief says "the rate that applied on the day of each session", and a lesson is billed when delivered. The Q4 answer will also show the original booking date, so the manager can explain the difference to the parent.

### A6. Is the charged rate stored on the session or looked up?
- **Options:** (a) copy the rate onto the session when billed; (b) look it up from `student_rate` by session date.
- **Decision:** (b).
- **Why:** (a) stores a value that can be derived (a redundancy that can drift). Because `student_rate` is append-only and audited, (b) always reproduces the same answer. A formal invoice table is out of scope for this lab; if added, it would hold the amount charged at billing time.

### A7. What does "booked for two students in the same slot" mean?
- **Options:** (a) same start time; (b) any overlap in time.
- **Decision:** (b), via an exclusion constraint on `(tutor_id, time range)` where `status <> 'CANCELLED'`. The range is half-open, so 15:00–16:00 followed by 16:00–17:00 is allowed.
- **Why:** (a) lets a 15:00 and a 15:30 booking collide. A cancelled session frees the slot. A no-show does not, because the tutor was still waiting. A group session is one `session` row with many participants, so the rule holds unchanged when group sessions arrive.

### A8. Sessions 39 and 40 are a real double-booking. Which one is kept?
- **Facts:** both are Mr Adjei, 2025-02-25 13:00, both Maths and both COMPLETED (Adwoa at 80, Kojo at 70).
- **Decision:** keep 39 (the first recorded); exclude 40 from the seed and list it as an open data issue for the manager.
- **Why:** The rule says this cannot exist, so the schema cannot load both, and I will not invent a cancellation or move one to a different time. This changes the answers: Mr Adjei's February count and Maths revenue are one session lower (70 GHS) than the raw CSV would give. Two students with the same subject, tutor and time could be a group session in disguise, but group sessions are not live yet and the brief states the rule without exceptions. **Open question for the manager or reviewer.**

### A9. The tutor-subject list contradicts what tutors actually teach
- **Facts:** 18 of 41 sessions are outside the tutor's listed subjects (e.g. Mr Tetteh listed for Science and Maths, but teaching English and French).
- **Options:** (a) enforce it with a composite foreign key from session to `tutor_subject` (this would reject 18 rows); (b) treat the list as "qualified in" information only; (c) rewrite the list to match the sessions.
- **Decision:** (b). Seed `tutor_subject` exactly as `tutors.csv` gives it, do not enforce it on sessions, and report mismatches with a query.
- **Why:** The brief never states "tutors may only teach listed subjects". Enforcing an unstated rule would reject half the history, and (c) is silently changing data. Flagged for the manager: the list is probably out of date.

### A10. Where does attendance live, and what counts as "delivered"?
- **Decision:** `session.status` describes the slot (SCHEDULED, HELD, CANCELLED). `session_participant.outcome` describes each student (BOOKED, ATTENDED, NO_SHOW, CANCELLED). A session is **delivered** if it is HELD and at least one participant ATTENDED.
- **CSV mapping:** COMPLETED → HELD + ATTENDED. NO_SHOW → HELD + NO_SHOW. CANCELLED → CANCELLED + CANCELLED. RESCHEDULED rows are not statuses in my model (see A1).
- **Why:** In a group session, one student can no-show while the lesson still happens, so outcome must be per student. A cancelled one-to-one session sets both the session and its participant to CANCELLED; the data-access layer and a trigger keep them in step.

### A11. What does "slipping on attendance" count?
- **Decision:** a student with two or more participant outcomes of CANCELLED or NO_SHOW in February.
- **Why:** This is the brief's own threshold. Rescheduled lessons are not counted, since they were not missed. The data does not say who cancelled (student or centre), so I assume all cancellations are student-side. **Flagged.**

### A12. What does "last month" mean for a rescheduled session?
- **Decision:** the month of the session's current `start_at` (the date it was held or is booked). "Today" is fixed at 2025-02-28, so last month is February 2025.
- **Why:** It matches A5 and keeps one lesson in one month.

### A13. Are cancelled or no-show sessions billed?
- **Decision:** No. Revenue = rate × duration_min / 60 for ATTENDED participants only.
- **Why:** The brief says revenue is for completed sessions, and it mentions no cancellation fees. A group session bills each attending student at their own rate, which is the correct generalisation.

### A14. How are students, guardians and tutors identified?
- **Decision:** surrogate integer keys everywhere. Names are never identity. A guardian can have several students (siblings), but each student has exactly one guardian. Guardian email is unique on `lower(email)` and stored lower-case.
- **Why:** "Mr Tetteh" is both a tutor and a guardian, and names can repeat. The dirty email in session 41 is the same guardian as sessions 13, 18 and 26. The data shows one guardian per student; a many-to-many with a billing flag is possible later but not needed now.

### A15. Where do the progress notes go?
- **Decision:** a separate `progress_note` table in PostgreSQL, one note per student per session (a session can have several), body stored as `text`. Not a document store, for now.
- **Why:** No business question searches inside notes, they link to a session and student (which relational integrity protects), and one database is simpler to run and back up. If notes later gain varied structure, a `jsonb` column can be added without a second system. The full argument goes in the design rationale. The sample notes are repeated stock phrases, often unrelated to the subject, so I seed them as given and treat them as low-quality data.

### A16. Who changed it, and when, for history that already exists?
- **Unclear:** `rate_changes.csv` says "Centre manager" but not when it was entered. Nothing records who rescheduled a session.
- **Decision:** legacy rows are loaded with `recorded_by` = the name in the log (or `legacy import`) and `recorded_at` = the import time, plainly labelled as import time. From then on, rate rows carry their own who/when and `audit_log` captures every change to sessions and participants by trigger, with the user passed in from the application.
- **Why:** I cannot recover facts the business never recorded, and I will not invent them.

### A17. Time zones
- **Decision:** `timestamptz` for session times. Ghana is UTC+0 with no daylight saving, so CSV times are loaded as UTC.
- **Why:** it is the standard type for real moments, and it makes range arithmetic safe.

### A18. Can a student be in two places at once?
- **Decision:** not enforced in this version. The data has no such case.
- **Why:** The brief only demands the tutor rule. Enforcing it on students would need participant rows to carry the session time, which duplicates data (not 3NF), or a trigger. Noted as a future rule.

---

## 5. How group sessions fit without a rebuild

`session_participant` already exists, and a one-to-one session is just a session with one participant row. A group session is one `session` row with several. The double-booking rule sits on `session`, so one tutor teaching five students in one slot is a single row and never conflicts with itself. Outcome, billing (each student at their own rate) and notes are all per participant. The only likely addition is an optional `max_participants` column.

---

## 6. Questions for the reviewer

1. Is collapsing the reschedule chain into one session plus history rows (A1) the right reading of "reconstruct any session's history"?
2. Sessions 39 and 40 (A8): is keeping the first and excluding the second acceptable, or would you handle it differently?
3. Is a rate keyed to the date the lesson was *held* (A5) correct when a reschedule crosses a rate change?
4. Is it right to treat the tutor-subject list as information rather than a rule (A9)?