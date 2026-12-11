package com.brightpath.model;

import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

/** Pure unit tests: no database needed. */
class ModelTest {

    @Test
    void guardianEmailIsStoredLowerCaseAndTrimmed() {
        Guardian g = new Guardian(null, "  Mr Tetteh ", null, "  TETTEH.G@Example.COM ");
        assertEquals("tetteh.g@example.com", g.email());
        assertEquals("Mr Tetteh", g.fullName());
    }

    @Test
    void guardianRejectsBlankName() {
        assertThrows(IllegalArgumentException.class, () -> new Guardian(null, "   ", null, "a@b.com"));
    }

    @Test
    void guardianRejectsEmailWithoutAtSign() {
        assertThrows(IllegalArgumentException.class, () -> new Guardian(null, "Ama", null, "not-an-email"));
        assertThrows(IllegalArgumentException.class, () -> new Guardian(null, "Ama", null, null));
    }

    @Test
    void studentRejectsBlankName() {
        assertThrows(IllegalArgumentException.class, () -> new Student(null, 1L, "", true));
        assertThrows(IllegalArgumentException.class, () -> new Student(null, 1L, null, true));
    }

    @Test
    void withIdReturnsACopyWithTheId() {
        Student s = new Student(null, 1L, "Ama", true).withId(42);
        assertEquals(42L, s.studentId());
        assertEquals("Ama", s.fullName());
    }
}
