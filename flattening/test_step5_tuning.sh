#!/bin/bash
set -e

HOST="${PGHOST:-localhost}"
USER="${PGUSER:-postgres}"
DB="${PGDATABASE:-dopa}"
dbpar2="-h ${HOST} -U ${USER} -d ${DB}"

echo "=============================================="
echo "STEP 5: Testing PostgreSQL Tuning"
echo "=============================================="

echo "[1/4] Current settings..."
psql ${dbpar2} -c "SHOW shared_buffers;"
psql ${dbpar2} -c "SHOW work_mem;"
psql ${dbpar2} -c "SHOW max_parallel_workers;"

echo "[2/4] Applying tuning (test session only)..."
psql ${dbpar2} << 'SQL'
ALTER SESSION SET shared_buffers = '1GB';
ALTER SESSION SET work_mem = '256MB';
ALTER SESSION SET maintenance_work_mem = '512MB';
ALTER SESSION SET max_parallel_workers_per_gather = 4;
ALTER SESSION SET parallel_tuple_cost = 0.001;
SQL

echo "[3/4] Running benchmark query..."
time psql ${dbpar2} -t -c "
SELECT COUNT(*) FROM cep202003.dc_tiled_all WHERE qid BETWEEN 18000 AND 18050;
" > /dev/null

echo "[4/4] Restoring defaults..."
psql ${dbpar2} << 'SQL'
ALTER SESSION RESET ALL;
SQL

echo ""
echo "=============================================="
echo "STEP 5 TEST COMPLETE"
echo "=============================================="
echo ""
echo "SUMMARY:"
echo "  Memory and parallel settings affect large query performance"
echo "  Expected 1.2-1.5x speedup across all stages"
echo ""
echo "NEXT: Apply tuning to postgresql.conf for permanent effect"