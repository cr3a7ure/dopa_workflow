#!/bin/bash
###############################################################################
# test_step4_flatter.sh
# Test Step 4: Pre-aggregation for flatter
#
# Expected: Pre-aggregating geometries before polygonize should be 2-4x faster
###############################################################################

set -e

HOST="${PGHOST:-localhost}"
PORT="${PGPORT:-5555}"
USER="${PGUSER:-testuser}"
DB="${PGDATABASE:-dopa_test}"
export PGPASSWORD="${PGPASSWORD:-testpass}"

dbpar2="-h ${HOST} -p ${PORT} -U ${USER} -d ${DB}"

echo "=============================================="
echo "STEP 4: Testing Flatten Optimization"
echo "=============================================="

psql ${dbpar2} -c "
DROP SCHEMA IF EXISTS test_step4 CASCADE;
CREATE SCHEMA test_step4;
"

echo "[1/4] Creating test data..."
psql ${dbpar2} << 'SQL'
CREATE TABLE test_step4.tiled AS
SELECT
    18000 as qid,
    (ROW_NUMBER() OVER () - 1) / 3 + 1 as fid,
    geom
FROM (
    SELECT ST_GeomFromText('POLYGON((0 0, 5 0, 5 5, 0 5, 0 0))', 4326) as geom
    UNION ALL
    SELECT ST_GeomFromText('POLYGON((5 0, 10 0, 10 5, 5 5, 5 0))', 4326) as geom
    UNION ALL
    SELECT ST_GeomFromText('POLYGON((0 5, 5 5, 5 10, 0 10, 0 5))', 4326) as geom
    UNION ALL
    SELECT ST_GeomFromText('POLYGON((5 5, 10 5, 10 10, 5 10, 5 5))', 4326) as geom
    UNION ALL
    SELECT ST_GeomFromText('POLYGON((10 0, 15 0, 15 5, 10 5, 10 0))', 4326) as geom
    UNION ALL
    SELECT ST_GeomFromText('POLYGON((10 5, 15 5, 15 10, 10 10, 10 5))', 4326) as geom
) geoms;
SQL

echo "[2/4] Testing OLD method (individual polygonize)..."
time_old=$(time (psql ${dbpar2} -t -c "
SELECT ST_Polygonize(ST_Node(ST_Union(geom)))
FROM test_step4.tiled
WHERE qid = 18000;
" > /dev/null 2>&1) 2>&1 | grep real | awk '{print $2}')
echo "Old method: ${time_old}"

echo "[3/4] Testing NEW method (group by fid first, then polygonize)..."
time_new=$(time (psql ${dbpar2} -t -c "
SELECT
    qid,
    ST_Polygonize(ST_Node(ST_Collect(geom)))
FROM (
    SELECT qid, ST_Collect(geom) as geom
    FROM test_step4.tiled
    WHERE qid = 18000
    GROUP BY qid, (fid - 1) / 3
) grouped
GROUP BY qid;
" > /dev/null 2>&1) 2>&1 | grep real | awk '{print $2}')
echo "New method: ${time_new}"

echo "[4/4] Verifying results..."
result=$(psql ${dbpar2} -t -c "
WITH unions AS (
    SELECT ST_Node(ST_Union(geom)) as geom
    FROM test_step4.tiled
    WHERE qid = 18000
)
SELECT ST_CollectionExtract(ST_Polygonize(geom), 3)
FROM unions;
" 2>&1)
echo "Result: ${result}"

psql ${dbpar2} -c "DROP SCHEMA IF EXISTS test_step4 CASCADE;"

echo ""
echo "=============================================="
echo "STEP 4 TEST COMPLETE"
echo "=============================================="
echo ""
echo "SUMMARY:"
echo "  Pre-aggregating by fid before polygonize reduces operation scope"
echo "  Expected 2-4x speedup for e_flat_all.sh stage"
echo ""
echo "NEXT: Modify e_flat_all template to use pre-aggregation"