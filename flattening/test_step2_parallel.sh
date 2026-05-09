#!/bin/bash
###############################################################################
# test_step2_parallel.sh
# Test Step 2: PARALLEL SAFE function declarations
#
# Expected: PostgreSQL parallel query execution should utilize multiple cores
###############################################################################

set -e

HOST="${PGHOST:-localhost}"
PORT="${PGPORT:-5555}"
USER="${PGUSER:-testuser}"
DB="${PGDATABASE:-dopa_test}"
export PGPASSWORD="${PGPASSWORD:-testpass}"

dbpar2="-h ${HOST} -p ${PORT} -U ${USER} -d ${DB}"
export PGPASSWORD

echo "=============================================="
echo "STEP 2: Testing Parallel Execution"
echo "=============================================="

# Check current parallel settings
echo "[1/6] Current parallel settings:"
psql ${dbpar2} -c "SHOW max_parallel_workers_per_gather;"
psql ${dbpar2} -c "SHOW parallel_tuple_cost;"

# Create test schema
echo "[2/6] Creating test schema..."
psql ${dbpar2} -c "
DROP SCHEMA IF EXISTS test_step2 CASCADE;
CREATE SCHEMA test_step2;
"

# Create larger test table
echo "[3/6] Creating test data..."
psql ${dbpar2} << 'SQL'
CREATE TABLE test_step2.large_table AS
SELECT
    qid,
    fid,
    geom,
    ST_NPoints(geom) as npoints
FROM cep_test.a_input_country
WHERE qid BETWEEN 18000 AND 18100
  AND geom IS NOT NULL;

CREATE INDEX test_step2_qid_idx ON test_step2.large_table(qid);
CREATE INDEX test_step2_geom_idx ON test_step2.large_table USING GIST(geom);
SQL

count=$(psql ${dbpar2} -t -c "SELECT COUNT(*) FROM test_step2.large_table;")
echo "Created ${count} test rows"

# Test 1: Sequential execution
echo ""
echo "[4/6] Testing SEQUENTIAL execution..."
psql ${dbpar2} -c "SET max_parallel_workers_per_gather = 0;"
time psql ${dbpar2} -t -c "
SELECT qid, COUNT(*), SUM(npoints)
FROM test_step2.large_table
GROUP BY qid
ORDER BY qid;
" > /dev/null

# Test 2: Parallel execution
echo ""
echo "[5/6] Testing PARALLEL execution..."
psql ${dbpar2} -c "SET max_parallel_workers_per_gather = 4;"
psql ${dbpar2} -c "SET parallel_tuple_cost = 0.001;"

echo "Parallel plan:"
psql ${dbpar2} -c "
EXPLAIN (COSTS OFF)
SELECT qid, COUNT(*), SUM(npoints)
FROM test_step2.large_table
GROUP BY qid;
" | grep -E "(Parallel|Group|Hash)"

time psql ${dbpar2} -t -c "
SELECT qid, COUNT(*), SUM(npoints)
FROM test_step2.large_table
GROUP BY qid
ORDER BY qid;
" > /dev/null

# Check if parallel was actually used
echo ""
echo "[6/6] Checking parallel execution..."
psql ${dbpar2} -c "
EXPLAIN (ANALYZE, BUFFERS)
SELECT COUNT(*) FROM test_step2.large_table WHERE qid = 18050;
" | grep -i "parallel" || echo "Note: Parallel may not show for single-row queries"

# Cleanup
psql ${dbpar2} -c "DROP SCHEMA IF EXISTS test_step2 CASCADE;"

echo ""
echo "=============================================="
echo "STEP 2 TEST COMPLETE"
echo "=============================================="
echo ""
echo "SUMMARY:"
echo "  - Check EXPLAIN output for 'Parallel' keywords"
echo "  - If Parallel Seq Scan appears, parallel is working"
echo "  - Speedup typically 1.5-2x for aggregation queries"
echo ""
echo "NEXT: After confirming parallel works, add PARALLEL SAFE"
echo "      to PL/pgSQL function declarations"