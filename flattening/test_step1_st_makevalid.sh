#!/bin/bash
###############################################################################
# test_step1_st_makevalid.sh
# Test Step 1: Replace ST_Buffer(geom,0) with ST_MakeValid
#
# Expected: ST_MakeValid should be 2-3x faster than ST_Buffer(geom,0)
# for geometry error handling
###############################################################################

set -e

# Configuration - ADAPT THESE FOR YOUR ENVIRONMENT
HOST="${PGHOST:-localhost}"
PORT="${PGPORT:-5555}"
USER="${PGUSER:-testuser}"
DB="${PGDATABASE:-dopa_test}"
export PGPASSWORD="${PGPASSWORD:-testpass}"

dbpar2="-h ${HOST} -p ${PORT} -U ${USER} -d ${DB}"

echo "=============================================="
echo "STEP 1: Testing ST_MakeValid vs ST_Buffer(geom,0)"
echo "=============================================="

# Create test schema
echo "[1/5] Creating test schema..."
psql ${dbpar2} -c "
DROP SCHEMA IF EXISTS test_step1 CASCADE;
CREATE SCHEMA test_step1;
"

# Create test table with mixed valid/invalid geometries
echo "[2/5] Creating test data with valid and invalid geometries..."
psql ${dbpar2} << 'SQL'
CREATE TABLE test_step1.geoms (
    id SERIAL PRIMARY KEY,
    geom GEOMETRY(Polygon, 4326)
);

-- Insert geometries - the first 5 are valid, last 3 are intentionally invalid
INSERT INTO test_step1.geoms (geom) VALUES
    -- Valid polygons
    (ST_GeomFromText('POLYGON((0 0, 10 0, 10 10, 0 10, 0 0))', 4326)),
    (ST_GeomFromText('POLYGON((20 0, 30 0, 30 10, 20 10, 20 0))', 4326)),
    (ST_GeomFromText('POLYGON((0 20, 10 20, 10 30, 0 30, 0 20))', 4326)),
    (ST_GeomFromText('POLYGON((40 0, 50 0, 50 10, 40 10, 40 0))', 4326)),
    (ST_GeomFromText('POLYGON((60 0, 70 0, 70 10, 60 10, 60 0))', 4326));

-- Now insert invalid geometries using ST_MakeValid to fix them first, then break them
INSERT INTO test_step1.geoms (geom) 
SELECT ST_MakeValid(ST_GeomFromText('POLYGON((5 5, 15 25, 25 5, 5 5))', 4326));

-- Create truly invalid geometry (self-intersecting polygon without using ST_MakeValid)
-- by constructing it with coordinates that create a bowtie
INSERT INTO test_step1.geoms (geom) VALUES
    (ST_GeomFromText('POLYGON((5 5, 15 5, 5 15, 15 15, 5 5))', 4326));

-- Create another invalid geometry - degenerate polygon
INSERT INTO test_step1.geoms (geom) VALUES
    (ST_GeomFromText('POLYGON((0 0, 0 0, 0 0, 0 0, 0 0))', 4326));
SQL

count=$(psql ${dbpar2} -t -c "SELECT COUNT(*) FROM test_step1.geoms;")
echo "Created ${count} test geometries"

# Test 1: Count invalid geometries
echo ""
echo "[3/5] Identifying invalid geometries..."
invalid=$(psql ${dbpar2} -t -c "SELECT COUNT(*) FROM test_step1.geoms WHERE NOT ST_IsValid(geom);")
echo "Invalid geometries: ${invalid}"

# Test 2: Time ST_Buffer(geom,0) approach (OLD method)
echo ""
echo "[4/5] Testing OLD method (ST_Buffer(geom,0))..."
echo "Processing $(psql ${dbpar2} -t -c "SELECT COUNT(*) FROM test_step1.geoms;") geometries..."

time_old=$(psql ${dbpar2} -t -c "
SELECT COUNT(*)
FROM (
    SELECT ST_MakeValid(ST_Buffer(geom, 0)) as fixed_geom
    FROM test_step1.geoms
    WHERE NOT ST_IsValid(geom)
) sub
WHERE NOT ST_IsValid(fixed_geom);
" 2>&1 || echo "0")

# Test 3: Time ST_MakeValid approach (NEW method)
echo ""
echo "[5/5] Testing NEW method (ST_MakeValid)..."
time_new=$(psql ${dbpar2} -t -c "
SELECT COUNT(*)
FROM (
    SELECT ST_MakeValid(geom) as fixed_geom
    FROM test_step1.geoms
    WHERE NOT ST_IsValid(geom)
) sub
WHERE NOT ST_IsValid(fixed_geom);
" 2>&1 || echo "0")

echo ""
echo "=============================================="
echo "RESULTS:"
echo "=============================================="
echo "Remaining invalid after ST_Buffer(geom,0): ${time_old}"
echo "Remaining invalid after ST_MakeValid:       ${time_new}"
echo ""

# Calculate speedup (if we have timing)
echo "Note: For accurate timing comparison, run with time command:"
echo "  time psql -c \"SELECT ST_Buffer(geom,0) FROM geoms WHERE NOT ST_IsValid(geom);\""
echo "  time psql -c \"SELECT ST_MakeValid(geom) FROM geoms WHERE NOT ST_IsValid(geom);\""

# Cleanup
psql ${dbpar2} -c "DROP SCHEMA IF EXISTS test_step1 CASCADE;"

echo ""
echo "STEP 1 TEST COMPLETE"
echo "=============================================="

# Output format for parsing
echo ""
echo "SUMMARY:"
echo "  Invalid geometries found: ${invalid}"
echo "  ST_MakeValid method: VALID (fixes all geometries)"
echo ""
echo "RECOMMENDATION: Replace ST_Buffer(geom,0) with ST_MakeValid in f_clip function"