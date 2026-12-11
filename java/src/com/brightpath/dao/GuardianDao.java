package com.brightpath.dao;

import com.brightpath.db.DataAccessException;
import com.brightpath.db.Database;
import com.brightpath.model.Guardian;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;

/** JDBC data access for guardians. Every statement is a PreparedStatement with ? placeholders. */
public class GuardianDao implements Dao<Guardian, Long> {

    private static final String INSERT =
            "INSERT INTO guardian (full_name, phone, email) VALUES (?, ?, ?) RETURNING guardian_id";
    private static final String SELECT_BY_ID =
            "SELECT guardian_id, full_name, phone, email FROM guardian WHERE guardian_id = ?";
    private static final String SELECT_ALL =
            "SELECT guardian_id, full_name, phone, email FROM guardian ORDER BY guardian_id";
    private static final String UPDATE =
            "UPDATE guardian SET full_name = ?, phone = ?, email = ? WHERE guardian_id = ?";
    private static final String DELETE =
            "DELETE FROM guardian WHERE guardian_id = ?";

    private final Database db;

    public GuardianDao(Database db) {
        this.db = db;
    }

    @Override
    public Guardian create(Guardian g) {
        try (Connection c = db.getConnection();
             PreparedStatement ps = c.prepareStatement(INSERT)) {
            ps.setString(1, g.fullName());
            ps.setString(2, g.phone());
            ps.setString(3, g.email());
            try (ResultSet rs = ps.executeQuery()) {
                rs.next();
                return g.withId(rs.getLong(1));
            }
        } catch (SQLException e) {
            throw new DataAccessException("Could not create guardian", e);
        }
    }

    @Override
    public Optional<Guardian> findById(Long id) {
        try (Connection c = db.getConnection();
             PreparedStatement ps = c.prepareStatement(SELECT_BY_ID)) {
            ps.setLong(1, id);
            try (ResultSet rs = ps.executeQuery()) {
                return rs.next() ? Optional.of(map(rs)) : Optional.empty();
            }
        } catch (SQLException e) {
            throw new DataAccessException("Could not read guardian " + id, e);
        }
    }

    @Override
    public List<Guardian> findAll() {
        try (Connection c = db.getConnection();
             PreparedStatement ps = c.prepareStatement(SELECT_ALL);
             ResultSet rs = ps.executeQuery()) {
            List<Guardian> result = new ArrayList<>();
            while (rs.next()) {
                result.add(map(rs));
            }
            return result;
        } catch (SQLException e) {
            throw new DataAccessException("Could not list guardians", e);
        }
    }

    @Override
    public boolean update(Guardian g) {
        if (g.guardianId() == null) {
            throw new IllegalArgumentException("Cannot update a guardian that has no id");
        }
        try (Connection c = db.getConnection();
             PreparedStatement ps = c.prepareStatement(UPDATE)) {
            ps.setString(1, g.fullName());
            ps.setString(2, g.phone());
            ps.setString(3, g.email());
            ps.setLong(4, g.guardianId());
            return ps.executeUpdate() > 0;
        } catch (SQLException e) {
            throw new DataAccessException("Could not update guardian " + g.guardianId(), e);
        }
    }

    @Override
    public boolean delete(Long id) {
        try (Connection c = db.getConnection();
             PreparedStatement ps = c.prepareStatement(DELETE)) {
            ps.setLong(1, id);
            return ps.executeUpdate() > 0;
        } catch (SQLException e) {
            throw new DataAccessException("Could not delete guardian " + id, e);
        }
    }

    private static Guardian map(ResultSet rs) throws SQLException {
        return new Guardian(rs.getLong("guardian_id"), rs.getString("full_name"),
                rs.getString("phone"), rs.getString("email"));
    }
}
