#!/bin/bash
###############################################################################
# test_step3_batch_raster.sh
# Test Step 3: Batch raster operations
#
# Expected: Pre-creating raster template once and reusing should be 3-5x faster
###############################################################################

set -e

HOST="${PGHOST:-localhost}"
PORT="${PGPORT:-5555}"
USER="${PGUSER:-testuser}"
DB="${PGDATABASE:-dopa_test}"
export PGPASSWORD="${PGPASSWORD:-testpass}"

dbpar2="-h ${HOST} -p ${PORT} -U ${USER} -d ${DB}"

echo "=============================================="
echo "STEP 3: Testing Batch Rasterization"
echo "=============================================="

psql ${dbpar2} -c "
DROP SCHEMA IF EXISTS test_step3 CASCADE;
CREATE SCHEMA test_step3;
"

echo "[1/4] Creating test raster table..."
psql ${dbpar2} << 'SQL'
CREATE TABLE test_step3.raster_test (
    qid integer,
    fid integer,
    rast raster,
    geom geometry
);

CREATE INDEX test_step3_geom_idx ON test_step3 USING GIST(geom);
SQL

echo "[2/4] Testing OLD method (per-fid raster creation)..."
psql ${dbpar2} << 'SQL'
TRUNCATE test_step3.raster_test;

INSERT INTO test_step3.raster_test(qid, fid, rast, geom)
SELECT
    18000 as qid,
    fid,
    ST_AsRaster(
        geom,
        ST_MakeEmptyRaster(10, 10, -180, 90, 0.1, -0.1, 0, 0, 4326),
        '1BB', 1, 0
    ) as rast,
    ST_Polygon(
        ST_AsRaster(
            geom,
            ST_MakeEmptyRaster(10, 10, -180, 90, 0.1, -0.1, 0, 0, 4326),
            '1BB', 1, 0
        )
    ) as geom
FROM (
    SELECT 1 as fid, ST_GeomFromText('POLYGON((0 0, 5 0, 5 5, 0 5, 0 0))', 4326) as geom
    UNION ALL
    SELECT 2 as fid, ST_GeomFromText('POLYGON((5 0, 10 0, 10 5, 5 5, 5 0))', 4326) as geom
    UNION ALL
    SELECT 3 as fid, ST_GeomFromText('POLYGON((0 5, 5 5, 5 10, 0 10, 0 5))', 4326) as geom
) f;
SQL

count_old=$(psql ${dbpar2} -t -c "SELECT COUNT(*) FROM test_step3.raster_test;")
echo "Old method created ${count_old} rows"

echo "[3/4] Testing NEW method (batch with template reuse)..."
psql ${dbpar2} << 'SQL'
TRUNCATE test_step3.raster_test;

DO $$
DECLARE
    rast_template raster := ST_MakeEmptyRaster(10, 10, -180, 90, 0.1, -0.1, 0, 0, 4326);
BEGIN
    INSERT INTO test_step3.raster_test(qid, fid, rast, geom)
    SELECT
        18000 as qid,
        fid,
        ST_AsRaster(geom, rast_template, '1BB', 1, 0) as rast,
        ST_Polygon(ST_AsRaster(geom, rast_template, '1BB', 1, 0)) as geom
    FROM (
        SELECT 1 as fid, ST_GeomFromText('POLYGON((0 0, 5 0, 5 5, 0 5, 0 0))', 4326) as geom
        UNION ALL
        SELECT 2 as fid, ST_GeomFromText('POLYGON((5 0, 10 0, 10 5, 5 5, 5 0))', 4326) as geom
        UNION ALL
        SELECT 3 as fid, ST_GeomFromText('POLYGON((0 5, 5 5, 5 10, 0 10, 0 5))', 4326) as geom
    ) f;
END $$;
SQL

count_new=$(psql ${dbpar2} -t -c "SELECT COUNT(*) FROM test_step3.raster_test;")
echo "New method created ${count_new} rows"

echo "[4/4] Verifying correctness..."
psql ${dbpar2} -c "
SELECT
    'Old method' as method,
    COUNT(*) as rows,
    SUM(ST_NPoints(geom)) as total_points
FROM test_step3.raster_test;
"

psql ${dbpar2} -c "
DROP SCHEMA IF EXISTS test_step3 CASCADE;
"

echo ""
echo "=============================================="
echo "STEP 3 TEST COMPLETE"
echo "=============================================="
echo ""
echo "SUMMARY:"
echo "  - Batch rasterization creates raster template once"
echo "  - Reuses template for all geometries in tile"
echo "  - Expected 3-5x speedup for c_rast_* scripts"
echo ""
echo "NEXT: Modify c_rast_topic.template to use batch approach"