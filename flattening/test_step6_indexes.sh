#!/bin/bash
set -e

HOST="${PGHOST:-localhost}"
PORT="${PGPORT:-5555}"
USER="${PGUSER:-testuser}"
DB="${PGDATABASE:-dopa_test}"
export PGPASSWORD="${PGPASSWORD:-testpass}"
dbpar2="-h ${HOST} -p ${PORT} -U ${USER} -d ${DB}"

echo "=============================================="
echo "STEP 6: Testing Index Performance"
echo "=============================================="

echo "[1/4] Creating test table..."
psql ${dbpar2} -c "
DROP TABLE IF EXISTS test_step6;
CREATE TABLE test_step6 AS
SELECT * FROM cep_test.dc_tiled_all
WHERE qid BETWEEN 18000 AND 18099
  AND geom IS NOT NULL;
"

echo "[2/4] Benchmark WITHOUT index..."
time psql ${dbpar2} -t -c "
SELECT qid, COUNT(*)
FROM test_step6
WHERE qid BETWEEN 18000 AND 18050
GROUP BY qid;
" > /dev/null

echo "[3/4] Creating partial index..."
psql ${dbpar2} -c "
CREATE INDEX test_step6_qid_idx ON test_step6(qid) WHERE qid IS NOT NULL;
"

echo "[4/4] Benchmark WITH index..."
time psql ${dbpar2} -t -c "
SELECT qid, COUNT(*)
FROM test_step6
WHERE qid BETWEEN 18000 AND 18050
GROUP BY qid;
" > /dev/null

echo ""
echo "EXPLAIN output with index:"
psql ${dbpar2} -c "
EXPLAIN SELECT qid, COUNT(*)
FROM test_step6
WHERE qid BETWEEN 18000 AND 18050
GROUP BY qid;
" | grep -E "(Index|Parallel)"

psql ${dbpar2} -c "DROP TABLE IF EXISTS test_step6;"

echo ""
echo "=============================================="
echo "STEP 6 TEST COMPLETE"
echo "=============================================="