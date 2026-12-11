package com.brightpath.db;

import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;

/**
 * Hands out JDBC connections. Callers own the connection and must close it
 * (the DAOs do so with try-with-resources). No credentials live in the code:
 * they come from environment variables.
 */
public final class Database {

    private final String url;
    private final String user;
    private final String password;

    public Database(String url, String user, String password) {
        this.url = url;
        this.user = user;
        this.password = password;
    }

    /** BP_DB_URL, BP_DB_USER (optional) and BP_DB_PASSWORD (required). */
    public static Database fromEnvironment() {
        String url = envOrDefault("BP_DB_URL", "jdbc:postgresql://localhost:5432/brightpath");
        String user = envOrDefault("BP_DB_USER", "postgres");
        String password = System.getenv("BP_DB_PASSWORD");
        if (password == null || password.isBlank()) {
            throw new IllegalStateException("Set the BP_DB_PASSWORD environment variable first.");
        }
        return new Database(url, user, password);
    }

    public Connection getConnection() throws SQLException {
        return DriverManager.getConnection(url, user, password);
    }

    private static String envOrDefault(String name, String fallback) {
        String value = System.getenv(name);
        return (value == null || value.isBlank()) ? fallback : value;
    }
}
