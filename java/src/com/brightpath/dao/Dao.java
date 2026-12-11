package com.brightpath.dao;

import java.util.List;
import java.util.Optional;

/** The contract every DAO follows: create, read, update, delete. */
public interface Dao<T, ID> {

    /** Inserts the entity and returns it with its generated id. */
    T create(T entity);

    Optional<T> findById(ID id);

    List<T> findAll();

    /** @return true if a row was updated, false if no row has that id. */
    boolean update(T entity);

    /** @return true if a row was deleted, false if no row has that id. */
    boolean delete(ID id);
}
