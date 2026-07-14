#!/usr/bin/env bash
# M'JIMS DB Backup — MySQL / MariaDB driver.
# Expects the config variables (DB_HOST, DB_PORT, DB_USER, DB_PASSWORD) loaded.

mysql_client_ok() {
  command -v mysql >/dev/null 2>&1 && command -v mysqldump >/dev/null 2>&1
}

mysql_test_connection() {
  MYSQL_PWD="$DB_PASSWORD" mysql -h "$DB_HOST" -P "$DB_PORT" -u "$DB_USER" \
    --connect-timeout=8 -e "SELECT 1;" >/dev/null 2>&1
}

mysql_list_databases() {
  MYSQL_PWD="$DB_PASSWORD" mysql -h "$DB_HOST" -P "$DB_PORT" -u "$DB_USER" \
    -sN -e "SHOW DATABASES;"
}

mysql_dump_db() { # $1=database $2=output file (.sql.gz)
  local db="$1" out="$2"
  if [[ "${USE_PV:-no}" == "yes" ]] && command -v pv >/dev/null 2>&1 && [[ -t 2 ]]; then
    MYSQL_PWD="$DB_PASSWORD" mysqldump --single-transaction --quick --skip-lock-tables \
      -h "$DB_HOST" -P "$DB_PORT" -u "$DB_USER" "$db" \
      | pv -N "mysqldump:${db}" \
      | gzip -c > "$out"
  else
    MYSQL_PWD="$DB_PASSWORD" mysqldump --single-transaction --quick --skip-lock-tables \
      -h "$DB_HOST" -P "$DB_PORT" -u "$DB_USER" "$db" \
      | gzip -c > "$out"
  fi
}

mysql_restore_db() { # $1=target database $2=dump file (.sql.gz)
  local db="$1" file="$2"
  MYSQL_PWD="$DB_PASSWORD" mysql -h "$DB_HOST" -P "$DB_PORT" -u "$DB_USER" \
    -e "CREATE DATABASE IF NOT EXISTS \`${db}\`;"
  gunzip -c "$file" \
    | MYSQL_PWD="$DB_PASSWORD" mysql -h "$DB_HOST" -P "$DB_PORT" -u "$DB_USER" "$db"
}
