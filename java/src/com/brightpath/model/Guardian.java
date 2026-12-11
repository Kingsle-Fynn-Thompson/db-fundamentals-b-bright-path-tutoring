package com.brightpath.model;

import java.util.Locale;

/** The person billed for a student. guardianId is null until the row is saved. */
public record Guardian(Long guardianId, String fullName, String phone, String email) {

    public Guardian {
        if (fullName == null || fullName.isBlank()) {
            throw new IllegalArgumentException("fullName is required");
        }
        if (email == null || !email.contains("@")) {
            throw new IllegalArgumentException("a valid email is required");
        }
        fullName = fullName.trim();
        // Emails are stored lower-case so "A@x.com" and "a@x.com" are one guardian.
        email = email.trim().toLowerCase(Locale.ROOT);
    }

    public Guardian withId(long id) {
        return new Guardian(id, fullName, phone, email);
    }
}
