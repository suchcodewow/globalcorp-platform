#!/bin/sh
set -eu
for db in $GLOBALCORP_DATABASES; do
  var=$(echo "$db" | tr 'a-z-' 'A-Z_')_PASSWORD
  eval "pass=\${$var}"
  echo "globalcorp: creating database and login '$db'"
  # psql variables quote the name and password safely.
  psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname postgres -v name="$db" -v pass="$pass" <<'SQL'
CREATE ROLE :"name" LOGIN PASSWORD :'pass';
CREATE DATABASE :"name" OWNER :"name";
REVOKE ALL ON DATABASE :"name" FROM PUBLIC;
SQL
done
