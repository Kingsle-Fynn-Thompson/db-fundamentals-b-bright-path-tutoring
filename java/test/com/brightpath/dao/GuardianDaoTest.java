package com.brightpath.dao;

import com.brightpath.db.DataAccessException;
import com.brightpath.db.Database;
import com.brightpath.model.Guardian;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

import java.util.ArrayList;
import java.util.List;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.*;

/**
 * Integration tests against the real brightpath database (seeded with 02_seed.sql).
 * Every test creates its own rows with unique emails and removes them afterwards.
 */
class GuardianDaoTest {

    private static GuardianDao guardians;
    private final List<Long> created = new ArrayList<>();

    @BeforeAll
    static void connect() {
        guardians = new GuardianDao(Database.fromEnvironment());
    }

    @AfterEach

    void cleanUp() {
        created.forEach(guardians::delete);
        created.clear();
    }

    private Guardian save(String name, String email) {
        Guardian g = guardians.create(new Guardian(null, name, "0240000000", email));
        created.add(g.guardianId());
        return g;
    }

    private static String uniqueEmail() {
        return "test." + UUID.randomUUID() + "@example.com";
    }

    @Test
    void createAssignsAnIdAndReturnsTheSavedValues() {
        Guardian g = save("Test Guardian", uniqueEmail());
        assertNotNull(g.guardianId());
        assertEquals("Test Guardian", g.fullName());
    }

    @Test
    void findByIdReturnsWhatWasSaved() {
        Guardian g = save("Test Guardian", uniqueEmail());
        assertEquals(g, guardians.findById(g.guardianId()).orElseThrow());
    }

    @Test
    void findByIdOfMissingRowIsEmpty() {
        assertTrue(guardians.findById(-1L).isEmpty());
    }

    @Test
    void findAllIncludesSeedDataAndNewRows() {
        Guardian g = save("Test Guardian", uniqueEmail());
        List<Guardian> all = guardians.findAll();
        assertTrue(all.size() >= 8, "7 seeded guardians plus the new one");
        assertTrue(all.stream().anyMatch(x -> x.guardianId().equals(g.guardianId())));
    }

    @Test
    void updateChangesTheStoredRow() {
        Guardian g = save("Test Guardian", uniqueEmail());
        boolean changed = guardians.update(new Guardian(g.guardianId(), "Renamed", "0201112222", g.email()));
        assertTrue(changed);
        Guardian reread = guardians.findById(g.guardianId()).orElseThrow();
        assertEquals("Renamed", reread.fullName());
        assertEquals("0201112222", reread.phone());
    }

    @Test
    void updateOfMissingRowReturnsFalse() {
        assertFalse(guardians.update(new Guardian(-1L, "Nobody", null, uniqueEmail())));
    }

    @Test
    void updateWithoutIdIsRejected() {
        assertThrows(IllegalArgumentException.class,
                () -> guardians.update(new Guardian(null, "No Id", null, uniqueEmail())));
    }

    @Test
    void deleteRemovesTheRow() {
        Guardian g = save("Test Guardian", uniqueEmail());
        assertTrue(guardians.delete(g.guardianId()));
        assertTrue(guardians.findById(g.guardianId()).isEmpty());
    }

    @Test
    void deleteOfMissingRowReturnsFalse() {
        assertFalse(guardians.delete(-1L));
    }

    @Test
    void duplicateEmailIsRefusedWhateverTheCase() {
        String email = uniqueEmail();
        save("First", email);
        // The record lower-cases emails, so an upper-case copy is the same address.
        DataAccessException e = assertThrows(DataAccessException.class,
                () -> guardians.create(new Guardian(null, "Second", null, email.toUpperCase())));
        assertEquals(DataAccessException.UNIQUE_VIOLATION, e.getSqlState());
    }

    @Test
    void seededGuardianWithStudentsCannotBeDeleted() {
        DataAccessException e = assertThrows(DataAccessException.class, () -> guardians.delete(1L));
        assertTrue(e.isReferenceRefusal(), "expected a restrict/foreign-key refusal, got " + e.getSqlState());
        assertTrue(guardians.findById(1L).isPresent());
    }
}
