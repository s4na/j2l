#!/usr/bin/env bash
# One client session keeps all writes on temporary tables.
set -euo pipefail
cd "$(dirname "$0")"
case "$J2L_DB" in
  mysql)
    export MYSQL_PWD=$J2L_DB_PASSWORD
    client=(mysql --no-defaults -h 127.0.0.1 -P "$J2L_DB_PORT" -u j2l -NB j2l_test)
    ;;
  postgres)
    export PGHOSTADDR=127.0.0.1 PGPASSWORD=$J2L_DB_PASSWORD
    client=(psql -XqAt -v ON_ERROR_STOP=1 -h 127.0.0.1 -p "$J2L_DB_PORT" -U j2l -d j2l_test)
    ;;
  *) exit 2 ;;
esac
{
  cat setup.sql integrity.sql
  echo 'START TRANSACTION; UPDATE j2l_orders SET order_no = 101 WHERE id = 2;'
  cat integrity.sql
  echo 'ROLLBACK; START TRANSACTION; UPDATE j2l_orders SET customer_id = 99 WHERE id = 2;'
  cat integrity.sql
  echo 'ROLLBACK; START TRANSACTION; INSERT INTO j2l_orders VALUES (4,104,1),(5,105,2); ROLLBACK;'
  cat integrity.sql
  # Only the second insert participates in the failed transaction.
  echo 'INSERT INTO j2l_orders VALUES (4,104,1);'
  echo 'START TRANSACTION; INSERT INTO j2l_orders VALUES (5,105,2); ROLLBACK;'
  cat integrity.sql
} | "${client[@]}"
