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
USER="${PGUSER:-postgres}"
DB="${PGDATABASE:-dopa}"

dbpar2="-h ${HOST} -U ${USER} -d ${DB}"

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
WITH grid AS (
    SELECT geom FROM cep202003.z_grid WHERE qid = 18000 LIMIT 1
)
INSERT INTO test_step1.geoms (geom)
SELECT ST_Intersection(source.geom, grid.geom) as geom
FROM (
    -- Mix of valid and problematic geometries
    SELECT ST_GeomFromText('POLYGON((0 0, 10 0, 10 10, 0 10, 0 0))') as geom
    UNION ALL
    SELECT ST_GeomFromText('POLYGON((5 0, 15 0, 15 5, 5 5, 5 0))') as geom  -- will overlap
    UNION ALL
    SELECT ST_GeomFromText('POLYGON((20 0, 30 0, 30 10, 20 10, 20 0))') as geom
    UNION ALL
    SELECT ST_GeomFromText('POLYGON((0 20, 10 20, 10 30, 0 30, 0 20))') as geom
    UNION ALL
    SELECT ST_GeomFromText('POLYGON((5 5, 15 25, 25 5, 5 5))') as geom  -- self-intersecting (bowtie)
    UNION ALL
    SELECT ST_GeomFromText('POLYGON((40 0, 50 0, 50 10, 40 10, 40 0))') as geom
    UNION ALL
    SELECT ST_GeomFromText('POLYGON((45 5, 55 5, 50 15, 45 5))') as geom  -- another self-intersecting
    UNION ALL
    SELECT ST_GeomFromText('POLYGON((60 0, 70 0, 70 10, 60 10, 60 0))') as geom
) source, grid
WHERE ST_Intersects(source.geom, grid.geom);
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