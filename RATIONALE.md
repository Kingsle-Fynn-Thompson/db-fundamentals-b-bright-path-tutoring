# Design rationale: Bright Path Tutoring Centre

This explains the main choices behind the database, why they suit this business, and where the design has limits. The detailed list of every unclear point and how I resolved it is in `MODEL.md` (decisions A1 to A18).

## 1. The problem, in one paragraph

The centre keeps one flat spreadsheet. Everything about a student, guardian, tutor and rate is repeated on every session row, a reschedule is a new row linked only by a date, and the rate column holds only today's rate. That is why it cannot count sessions reliably, explain an old bill, or stop a tutor being booked twice. The design fixes each of those at the root rather than working around it in queries.

## 2. Key modelling decisions

**One lesson is one session, whatever happens to it.** A reschedule is an event in a session's life, so it goes in `session_reschedule` and does not create a new session row. In the old data Abena's one Science lesson was three rows (36, 37, 38), which inflates session counts and revenue. A database trigger writes the history row whenever `start_at` changes, so a reschedule cannot be forgotten.

**The rate belongs to the student and is never overwritten.** `student_rate` has one row per rate, keyed by `(student_id, effective_from)`. The rate on any date is the row with the latest start on or before it. I left out an end date on purpose: with only a start date, gaps and overlaps between rates cannot exist. The table is append-only (a trigger refuses UPDATE and DELETE), and each row records who added it and when. This answers "when a rate changes, the old one vanishes" directly: Kojo was charged 60 until 14 Feb and 70 after, and both are still there.

**The charged amount is looked up, not stored.** Copying the rate onto each session would store a value that can be derived and could drift. Because rate rows never change, the lookup always gives the same answer for the same lesson. If the centre later issues invoices, an invoice table would store the amount at billing time. That is out of scope here.

**Attendance belongs to the student, not the session.** `session.status` describes the slot (SCHEDULED, HELD, CANCELLED) and `session_participant.outcome` describes each student (BOOKED, ATTENDED, NO_SHOW, CANCELLED). A "delivered" lesson is a HELD session with at least one student who attended. I accepted one small overlap: cancelling a one-to-one session means both the session and its participant are CANCELLED. A trigger keeps them in step, so they cannot disagree.

**Who and when is recorded by the database.** Sessions and participants are changed often, so triggers copy every change into `audit_log` (old and new values as JSON, the acting user, and the time). The application names the user with `set_config('app.actor', ...)` per transaction; if it forgets, the database login is recorded, so the field is never blank. `audit_log` has no foreign keys so it survives deleted rows.

**The tutor-subject list is information, not a rule.** `tutors.csv` lists subjects per tutor, but 18 of 41 sessions are outside those lists. The brief never says tutors may only teach listed subjects, so enforcing it would reject nearly half of the real history. I kept the list as "qualified in" data and added a check query (C2 in `03_queries.sql`) that shows the mismatch. The list is probably out of date, which is a question for the manager.

## 3. Why each table is in third normal form

A table is in 3NF when every non-key column depends on the key, the whole key, and nothing but the key.

| Table | Key | Why it is in 3NF |
|---|---|---|
| `guardian` | `guardian_id` | Name, phone and email describe only the guardian. Email is unique on `lower(email)`. |
| `student` | `student_id` | Only the student's own facts plus `guardian_id`. Guardian details were removed from here: before, student determined guardian, and guardian determined phone and email (a transitive dependency). |
| `tutor`, `subject` | surrogate id | Only their own attributes. |
| `tutor_subject` | `(tutor_id, subject_id)` | A pure link table resolving the many-to-many; it has no other columns. |
| `student_rate` | `(student_id, effective_from)` | The rate depends on the whole key (which student, from when). |
| `session` | `session_id` | Time, duration and status describe the session. Tutor and subject are references, so no names are repeated. |
| `session_participant` | `(session_id, student_id)` | The outcome depends on both together. |
| `session_reschedule`, `progress_note` | own id (note links to the participant by a composite foreign key) | Each row is one fact about one session or participant. |
| `audit_log` | `audit_id` | Intentionally a record of the past, not a business entity: it stores JSON snapshots so it stays true even after the source rows change. |

## 4. Making the rules true by design

The rule the manager cares about most is that a tutor can never be double-booked. It is enforced in the database, not in application code:

```sql
EXCLUDE USING gist (tutor_id WITH =, tsrange(start, start + duration) WITH &&)
WHERE (status <> 'CANCELLED')
```

This refuses any booking that overlaps another non-cancelled booking for the same tutor, whether it comes from the Java layer, a script or a person typing SQL. Ranges are half-open, so a lesson at 14:00 right after one ending at 14:00 is allowed. A cancelled session frees its slot, and a no-show does not, because the tutor still waited. `sql/05_constraint_tests.sql` runs twelve checks that prove this and the other rules; all pass.

The old data already contains a clash: sessions 39 and 40 (Mr Adjei, 25 Feb 13:00). The schema cannot hold both, so I kept 39 (the first recorded) and left 40 out of the seed, flagged as an open question for the manager.

Other rules: `CHECK` on status, outcome, duration and rate; `NOT NULL` where a value is required; a unique case-insensitive guardian email; and an append-only rate table.

**Foreign key actions, each chosen for a business reason:**

| Relationship | Action | Reason |
|---|---|---|
| student → guardian, session → tutor/subject, rate → student, participant → student | `RESTRICT` | These rows are history. Nothing that explains a past bill may be deleted. People leave by being marked inactive. |
| participant, reschedule, note → session | `CASCADE` | They have no meaning without their session, and `audit_log` keeps the old values. |
| tutor_subject → tutor/subject | `CASCADE` | A link row has no history value of its own. |

## 5. How the coming change (group sessions) is absorbed without a rebuild

Group sessions needed no new design because the model was built for them from the start. `session_participant` already sits between sessions and students, so a one-to-one lesson is simply a session with one participant row, and a group lesson is a session with several. I tested this: a single session for one tutor with three students inserts with no schema change (test T12).

Everything downstream already works per participant:
- **Double-booking:** a group is one `session` row, so a tutor teaching five students in one slot never conflicts with themselves.
- **Billing:** the revenue and bill queries sum per attending student at that student's own rate.
- **Attendance and notes:** outcome and progress notes are stored per student per session.

The only likely addition is a `max_participants` column on `session`, which is a small change, not a rebuild.

## 6. Where the free-form progress notes should live

**Recommendation: keep them in PostgreSQL, in their own `progress_note` table, one row per student per session.**

Reasons:
1. **They belong to a session and a student.** A foreign key guarantees every note points to a real attendance record, and deleting a mistaken session removes its notes. A separate document store would have to keep that link in sync by hand.
2. **Nothing the business asked requires searching inside them.** None of the questions needs the note text. The notes are read, not queried, so a document store's main strength is not needed here.
3. **Volume is small.** One note per lesson is tiny for PostgreSQL.
4. **Varying shape is handled.** A `text` column holds any length. If notes later gain structure (for example tagged skills or scores), a `jsonb` column can be added to the same table, and PostgreSQL can index it. Full-text search is also built in if staff want to search notes later.
5. **One system is simpler and safer.** These are notes about children, so access control, backups and deletion on request are far easier in one database than across two.

**When I would change my mind:** if notes grew into rich documents (attachments, audio, templates that change often), reached very large volumes, or needed heavy querying of their inner structure. Even then, I would first try a `jsonb` column and keep a document store only as a second step, with the relational row still holding the link to the session.

The sample notes in the CSV are a handful of stock phrases repeated across unrelated subjects, which looks like placeholder data, so I loaded them as given and did not read anything into them.

## 7. The improvement beyond the brief: `v_lesson_bill`

The manager's complaint is that staff cannot reconstruct a disputed bill. Doing it by hand needs a six-table join and a date-based rate lookup, and every report that rewrote that logic could disagree with the others. `v_lesson_bill` has one row per billed lesson: student, guardian, tutor, subject, date held, the rate that applied that day and since when, the amount, how many times it was rescheduled, and when it was first booked for.

It gives the centre two things: a parent's dispute can be answered with one query, and the bill and the revenue report read the same definition, so they cannot disagree. I checked this by summing the view by subject, which equals the Q2 answer exactly (English 700, Science 620, French 440, Maths 340).

I deliberately did not add an index. The rate lookup is already served by the primary key, and with 38 sessions an extra index would add write cost without measurable benefit. I would revisit that when data volume grows and an `EXPLAIN` shows a slow scan.

## 8. Limits and open questions

- **Session 40** is excluded from the seed (see above). The manager should say which of the two clashing bookings was real. This changes Mr Adjei's February count by one and Maths revenue by 70 GHS.
- **Initial rate start dates** are set to 2025-01-01 as a placeholder, because the rate log has only old and new values with no starting date.
- **Who cancelled** is not in the data, so Q3 treats every cancellation as student-side.
- **Original timestamps for imported history** are unknown; those rows are stamped "legacy import" with the import time.
- **A student being in two places at once** is not prevented. The brief asks only for the tutor rule, and enforcing it would mean copying the session time onto participants.
- **No invoice table.** Charges are derived on demand rather than stored at billing time.
- **The Java layer** covers `Guardian` and `Student`. A session-writing layer would also need to set `app.actor` in each transaction so the audit trail names the person.
- **Tested on PostgreSQL 16 (sandbox) and 18 (my machine).** The two versions report an `ON DELETE RESTRICT` refusal with different error codes (23503 and 23001), so the Java code treats both as the same refusal.