package com.brightpath;

import com.brightpath.dao.GuardianDao;
import com.brightpath.dao.StudentDao;
import com.brightpath.db.DataAccessException;
import com.brightpath.db.Database;
import com.brightpath.model.Guardian;
import com.brightpath.model.Student;

/**
 * Walks through create, read, update and delete for Guardian and Student, and
 * shows the database refusing a delete that would orphan a student.
 * Leaves the database exactly as it found it.
 */
public class Demo {

    public static void main(String[] args) {
        Database db = Database.fromEnvironment();
        GuardianDao guardians = new GuardianDao(db);
        StudentDao students = new StudentDao(db);

        Long guardianId = null;
        Long studentId = null;
        try {
            System.out.println("Students already in the database: " + students.findAll().size());

            step("CREATE a guardian, then a student that belongs to them");
            // Unique email so the demo can be run again and again.
            Guardian g = guardians.create(new Guardian(null, "Demo Guardian", "0200000000",
                    "demo." + System.currentTimeMillis() + "@example.com"));
            guardianId = g.guardianId();
            System.out.println("  created " + g);
            Student s = students.create(new Student(null, guardianId, "Demo Student", true));
            studentId = s.studentId();
            System.out.println("  created " + s);

            step("READ them back by id");
            System.out.println("  " + guardians.findById(guardianId).orElseThrow());
            System.out.println("  " + students.findById(studentId).orElseThrow());

            step("UPDATE: rename the student, mark inactive, change the guardian's phone");
            students.update(new Student(studentId, guardianId, "Demo Student (renamed)", false));
            guardians.update(new Guardian(guardianId, g.fullName(), "0211111111", g.email()));
            System.out.println("  " + students.findById(studentId).orElseThrow());
            System.out.println("  " + guardians.findById(guardianId).orElseThrow());

            step("SEARCH by name (the text is a parameter, not part of the SQL)");
            System.out.println("  search 'renamed'          -> " + students.searchByName("renamed").size() + " match");
            System.out.println("  search \"x' OR '1'='1\"     -> "
                    + students.searchByName("x' OR '1'='1").size() + " matches (injection is just text)");

            step("DELETE the guardian while the student still exists: the database must refuse");
            try {
                guardians.delete(guardianId);
                System.out.println("  UNEXPECTED: the delete was allowed");
            } catch (DataAccessException e) {
                System.out.println("  refused (SQLSTATE " + e.getSqlState() + ", "
                        + (e.isReferenceRefusal() ? "the student still references this guardian: ON DELETE RESTRICT"
                                                  : "unexpected error") + ")");
            }

            step("DELETE the student first, then the guardian");
            System.out.println("  student deleted:  " + students.delete(studentId));
            System.out.println("  guardian deleted: " + guardians.delete(guardianId));
            System.out.println("  student still there?  " + students.findById(studentId).isPresent());
            System.out.println("  guardian still there? " + guardians.findById(guardianId).isPresent());
            studentId = null;
            guardianId = null;
        } finally {
            // Clean up if anything above failed half-way, so reruns start clean.
            if (studentId != null) {
                students.delete(studentId);
            }
            if (guardianId != null) {
                guardians.delete(guardianId);
            }
        }
        System.out.println("\nDone. Students in the database: " + students.findAll().size());
    }

    private static void step(String title) {
        System.out.println("\n== " + title);
    }
}
