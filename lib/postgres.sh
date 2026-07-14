#!/usr/bin/env bash
# M'JIMS DB Backup — PostgreSQL driver.
# Expects the config variables (DB_HOST, DB_PORT, DB_USER, DB_PASSWORD) loaded.

pg_client_ok() {
  command -v psql >/dev/null 2>&1 && command -v pg_dump >/dev/null 2>&1
}

pg_test_connection() {
  PGPASSWORD="$DB_PASSWORD" PGCONNECT_TIMEOUT=8 psql -h "$DB_HOST" -p "$DB_PORT" \
    -U "$DB_USER" -d postgres -Atc "SELECT 1;" >/dev/null 2>&1
}

pg_list_databases() {
  PGPASSWORD="$DB_PASSWORD" psql -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" \
    -d postgres -Atc "SELECT datname FROM pg_database WHERE datistemplate = false;"
}

pg_dump_db() { # $1=database $2=output file (.sql.gz)
  local db="$1" out="$2"
  if [[ "${USE_PV:-no}" == "yes" ]] && command -v pv >/dev/null 2>&1 && [[ -t 2 ]]; then
    PGPASSWORD="$DB_PASSWORD" pg_dump -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -F p "$db" \
      | pv -N "pg_dump:${db}" \
      | gzip -c > "$out"
  else
    PGPASSWORD="$DB_PASSWORD" pg_dump -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -F p "$db" \
      | gzip -c > "$out"
  fi
}

pg_restore_db() { # $1=target database $2=dump file (.sql.gz)
  local db="$1" file="$2" exists
  exists="$(PGPASSWORD="$DB_PASSWORD" psql -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" \
    -d postgres -Atc "SELECT 1 FROM pg_database WHERE datname = '${db}';")"
  if [[ "$exists" != "1" ]]; then
    PGPASSWORD="$DB_PASSWORD" psql -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" \
      -d postgres -c "CREATE DATABASE \"${db}\";" >/dev/null
  fi
  gunzip -c "$file" \
    | PGPASSWORD="$DB_PASSWORD" psql -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" \
        -d "$db" -q -v ON_ERROR_STOP=0 >/dev/null
}
