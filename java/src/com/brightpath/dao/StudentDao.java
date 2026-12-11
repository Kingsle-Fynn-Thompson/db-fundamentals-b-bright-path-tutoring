package com.brightpath.dao;

import com.brightpath.db.DataAccessException;
import com.brightpath.db.Database;
import com.brightpath.model.Student;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;

/** JDBC data access for students. Every statement is a PreparedStatement with ? placeholders. */
public class StudentDao implements Dao<Student, Long> {

    private static final String INSERT =
            "INSERT INTO student (guardian_id, full_name, active) VALUES (?, ?, ?) RETURNING student_id";
    private static final String SELECT_BY_ID =
            "SELECT student_id, guardian_id, full_name, active FROM student WHERE student_id = ?";
    private static final String SELECT_ALL =
            "SELECT student_id, guardian_id, full_name, active FROM student ORDER BY student_id";
    private static final String SEARCH_BY_NAME =
            "SELECT student_id, guardian_id, full_name, active FROM student "
            + "WHERE lower(full_name) LIKE lower(?) ESCAPE '\\' ORDER BY full_name";
    private static final String UPDATE =
            "UPDATE student SET guardian_id = ?, full_name = ?, active = ? WHERE student_id = ?";
    private static final String DELETE =
            "DELETE FROM student WHERE student_id = ?";

    private final Database db;

    public StudentDao(Database db) {
        this.db = db;
    }

    @Override
    public Student create(Student s) {
        try (Connection c = db.getConnection();
             PreparedStatement ps = c.prepareStatement(INSERT)) {
            ps.setLong(1, s.guardianId());
            ps.setString(2, s.fullName());
            ps.setBoolean(3, s.active());
            try (ResultSet rs = ps.executeQuery()) {
                rs.next();
                return s.withId(rs.getLong(1));
            }
        } catch (SQLException e) {
            throw new DataAccessException("Could not create student", e);
        }
    }

    @Override
    public Optional<Student> findById(Long id) {
        try (Connection c = db.getConnection();
             PreparedStatement ps = c.prepareStatement(SELECT_BY_ID)) {
            ps.setLong(1, id);
            try (ResultSet rs = ps.executeQuery()) {
                return rs.next() ? Optional.of(map(rs)) : Optional.empty();
            }
        } catch (SQLException e) {
            throw new DataAccessException("Could not read student " + id, e);
        }
    }

    @Override
    public List<Student> findAll() {
        try (Connection c = db.getConnection();
             PreparedStatement ps = c.prepareStatement(SELECT_ALL);
             ResultSet rs = ps.executeQuery()) {
            return mapAll(rs);
        } catch (SQLException e) {
            throw new DataAccessException("Could not list students", e);
        }
    }

    /**
     * Case-insensitive "name contains" search. The search text travels as a
     * parameter, never as part of the SQL, so input like  x' OR '1'='1  is
     * just text that matches nothing. LIKE wildcards typed by the user are
     * escaped so they match literally.
     */
    public List<Student> searchByName(String text) {
        String escaped = text.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_");
        try (Connection c = db.getConnection();
             PreparedStatement ps = c.prepareStatement(SEARCH_BY_NAME)) {
            ps.setString(1, "%" + escaped + "%");
            try (ResultSet rs = ps.executeQuery()) {
                return mapAll(rs);
            }
        } catch (SQLException e) {
            throw new DataAccessException("Could not search students", e);
        }
    }

    @Override
    public boolean update(Student s) {
        if (s.studentId() == null) {
            throw new IllegalArgumentException("Cannot update a student that has no id");
        }
        try (Connection c = db.getConnection();
             PreparedStatement ps = c.prepareStatement(UPDATE)) {
            ps.setLong(1, s.guardianId());
            ps.setString(2, s.fullName());
            ps.setBoolean(3, s.active());
            ps.setLong(4, s.studentId());
            return ps.executeUpdate() > 0;
        } catch (SQLException e) {
            throw new DataAccessException("Could not update student " + s.studentId(), e);
        }
    }

    @Override
    public boolean delete(Long id) {
        try (Connection c = db.getConnection();
             PreparedStatement ps = c.prepareStatement(DELETE)) {
            ps.setLong(1, id);
            return ps.executeUpdate() > 0;
        } catch (SQLException e) {
            throw new DataAccessException("Could not delete student " + id, e);
        }
    }

    private static List<Student> mapAll(ResultSet rs) throws SQLException {
        List<Student> result = new ArrayList<>();
        while (rs.next()) {
            result.add(map(rs));
        }
        return result;
    }

    private static Student map(ResultSet rs) throws SQLException {
        return new Student(rs.getLong("student_id"), rs.getLong("guardian_id"),
                rs.getString("full_name"), rs.getBoolean("active"));
    }
}
