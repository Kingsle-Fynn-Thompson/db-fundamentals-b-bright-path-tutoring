package com.brightpath.db;

import java.sql.SQLException;

/** Unchecked wrapper so callers are not forced to handle SQLException everywhere. Keeps the SQLSTATE. */
public class DataAccessException extends RuntimeException {

    /** SQLSTATE for a foreign key violation (e.g. deleting a row that is still referenced). */
    public static final String FOREIGN_KEY_VIOLATION = "23503";
    /** SQLSTATE for ON DELETE RESTRICT. PostgreSQL reports 23001 or 23503 depending on version. */
    public static final String RESTRICT_VIOLATION = "23001";
    /** SQLSTATE for a unique violation (e.g. duplicate guardian email). */
    public static final String UNIQUE_VIOLATION = "23505";

    private final String sqlState;

    public DataAccessException(String message, SQLException cause) {
        super(message, cause);
        this.sqlState = cause.getSQLState();
    }

    public String getSqlState() {
        return sqlState;
    }

    /** True when the database refused because other rows still reference this one. */
    public boolean isReferenceRefusal() {
        return FOREIGN_KEY_VIOLATION.equals(sqlState) || RESTRICT_VIOLATION.equals(sqlState);
    }
}
