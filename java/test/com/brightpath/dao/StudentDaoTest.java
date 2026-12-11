package com.brightpath.dao;

import com.brightpath.db.DataAccessException;
import com.brightpath.db.Database;
import com.brightpath.model.Guardian;
import com.brightpath.model.Student;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.util.ArrayList;
import java.util.List;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.*;

/**
 * Integration tests against the real brightpath database (seeded with 02_seed.sql).
 * Each test gets its own guardian and removes everything it created.
 */
class StudentDaoTest {

    private static GuardianDao guardians;
    private static StudentDao students;

    private final List<Long> createdStudents = new ArrayList<>();
    private Guardian guardian;

    @BeforeAll
    static void connect() {
        Database db = Database.fromEnvironment();
        guardians = new GuardianDao(db);
        students = new StudentDao(db);
    }

    @BeforeEach
    void makeGuardian() {
        guardian = guardians.create(new Guardian(null, "Test Guardian", null,
                "test." + UUID.randomUUID() + "@example.com"));
    }

    @AfterEach
    void cleanUp() {
        // Students first: the guardian cannot be deleted while a student references it.
        createdStudents.forEach(students::delete);
        createdStudents.clear();
        guardians.delete(guardian.guardianId());
    }

    private Student save(String name) {
        Student s = students.create(new Student(null, guardian.guardianId(), name, true));
        createdStudents.add(s.studentId());
        return s;
    }

    @Test
    void createAssignsAnIdAndKeepsTheGuardian() {
        Student s = save("Test Student");
        assertNotNull(s.studentId());
        assertEquals(guardian.guardianId(), s.guardianId());
    }

    @Test
    void findByIdReturnsWhatWasSaved() {
        Student s = save("Test Student");
        assertEquals(s, students.findById(s.studentId()).orElseThrow());
    }

    @Test
    void findByIdOfMissingRowIsEmpty() {
        assertTrue(students.findById(-1L).isEmpty());
    }

    @Test
    void findAllContainsTheSevenSeededStudents() {
        List<String> names = students.findAll().stream().map(Student::fullName).toList();
        assertTrue(names.size() >= 7);
        assertTrue(names.contains("Selorm Agbeko"));
        assertTrue(names.contains("Ms Owusu") == false, "tutors are not students");
    }

    @Test
    void updateChangesNameAndActiveFlag() {
        Student s = save("Test Student");
        assertTrue(students.update(new Student(s.studentId(), s.guardianId(), "Renamed Student", false)));
        Student reread = students.findById(s.studentId()).orElseThrow();
        assertEquals("Renamed Student", reread.fullName());
        assertFalse(reread.active());
    }

    @Test
    void updateOfMissingRowReturnsFalse() {
        assertFalse(students.update(new Student(-1L, guardian.guardianId(), "Nobody", true)));
    }

    @Test
    void updateWithoutIdIsRejected() {
        assertThrows(IllegalArgumentException.class,
                () -> students.update(new Student(null, guardian.guardianId(), "No Id", true)));
    }

    @Test
    void deleteRemovesTheRowAndReportsIt() {
        Student s = save("Test Student");
        assertTrue(students.delete(s.studentId()));
        assertTrue(students.findById(s.studentId()).isEmpty());
        assertFalse(students.delete(s.studentId()), "second delete finds nothing");
    }

    @Test
    void studentCannotBelongToAGuardianThatDoesNotExist() {
        DataAccessException e = assertThrows(DataAccessException.class,
                () -> students.create(new Student(null, -1L, "Orphan", true)));
        assertEquals(DataAccessException.FOREIGN_KEY_VIOLATION, e.getSqlState());
    }

    @Test
    void guardianWithAStudentCannotBeDeleted() {
        save("Test Student");
        DataAccessException e = assertThrows(DataAccessException.class,
                () -> guardians.delete(guardian.guardianId()));
        assertTrue(e.isReferenceRefusal(), "expected a restrict/foreign-key refusal, got " + e.getSqlState());
    }

    @Test
    void seededStudentWithHistoryCannotBeDeleted() {
        DataAccessException e = assertThrows(DataAccessException.class, () -> students.delete(1L));
        assertTrue(e.isReferenceRefusal(), "expected a restrict/foreign-key refusal, got " + e.getSqlState());
    }

    @Test
    void searchFindsPartOfANameIgnoringCase() {
        String token = "Zyxq" + UUID.randomUUID().toString().substring(0, 8);
        Student s = save("Ama " + token);
        List<Student> found = students.searchByName(token.toUpperCase());
        assertEquals(1, found.size());
        assertEquals(s.studentId(), found.get(0).studentId());
    }

    @Test
    void searchTextIsDataNotSql() {
        save("Test Student");
        assertTrue(students.searchByName("x' OR '1'='1").isEmpty());
        assertTrue(students.searchByName("'; DROP TABLE student; --").isEmpty());
        // The table is still there and still full.
        assertTrue(students.findAll().size() >= 7);
    }

    @Test
    void likeWildcardsAreMatchedLiterally() {
        save("Test Student");
        assertTrue(students.searchByName("%").isEmpty(), "a typed % must not match every name");
        assertTrue(students.searchByName("_").isEmpty(), "a typed _ must not match every name");
    }
}
