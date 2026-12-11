package com.brightpath.model;

/** A tutored student. studentId is null until the row is saved. */
public record Student(Long studentId, long guardianId, String fullName, boolean active) {

    public Student {
        if (fullName == null || fullName.isBlank()) {
            throw new IllegalArgumentException("fullName is required");
        }
        fullName = fullName.trim();
    }

    public Student withId(long id) {
        return new Student(id, guardianId, fullName, active);
    }
}
