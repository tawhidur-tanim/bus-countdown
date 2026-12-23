#!/usr/bin/env bash
# Usage: bash run.sh sql/02_visits.sql [database]
set -euo pipefail
cd "$(dirname "$0")"
docker compose exec -T sqlserver bash -c \
    "/opt/mssql-tools18/bin/sqlcmd -C -I -b -W -S localhost -U sa -P \"\$MSSQL_SA_PASSWORD\" -v db=${2:-BusTimes} -i /$1"
