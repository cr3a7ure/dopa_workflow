#!/bin/bash
set -e

export PGPASSWORD="${PGPASSWORD:-testpass}"
HOST="${PGHOST:-localhost}"
PORT="${PGPORT:-5555}"
USER="${PGUSER:-testuser}"
DB="${PGDATABASE:-dopa_test}"

dbpar="-h ${HOST} -p ${PORT} -U ${USER} -d ${DB}"

echo "=============================================="
echo "Flatten Pre-Aggregation Test"
echo "=============================================="
echo ""

psql ${dbpar} << 'SQL'
DROP SCHEMA IF EXISTS flatter_test CASCADE;
CREATE SCHEMA flatter_test;

CREATE TABLE flatter_test.tiled (
    qid integer,
    fid integer,
    geom geometry(Polygon, 4326),
    source text
);

INSERT INTO flatter_test.tiled (qid, fid, geom, source)
SELECT 306, (random() * 20)::int as fid,
    ST_Buffer(ST_MakeEnvelope(
        random() * 40,
        random() * 40,
        random() * 40 + 5,
        random() * 40 + 5,
        4326
    ), 0) as geom,
    CASE WHEN random() > 0.5 THEN 'country' ELSE 'ecoregion' END
FROM generate_series(1, 200);
SQL

count=$(psql ${dbpar} -t -c "SELECT COUNT(*) FROM flatter_test.tiled;" | tr -d ' ')
echo "Created ${count} geometries"
echo ""

echo "[1/5] Testing OLD method (boundary -> linemerge -> union -> node -> polygonize)..."

psql ${dbpar} << 'EOF'
CREATE TABLE flatter_test.old_result AS
WITH boundaries AS (
    SELECT ST_Boundary(geom) as geom
    FROM flatter_test.tiled
    WHERE qid = 306
),
merged AS (
    SELECT ST_LineMerge(ST_Union(geom)) as geom
    FROM boundaries
),
noded AS (
    SELECT ST_Node(geom) as geom
    FROM merged
)
SELECT (ST_Dump(ST_Polygonize(geom))).geom as geom
FROM noded;
EOF

old_count=$(psql ${dbpar} -t -c "SELECT COUNT(*) FROM flatter_test.old_result;" | tr -d ' ')
old_area=$(psql ${dbpar} -t -c "SELECT COALESCE(ROUND(SUM(ST_Area(geom))::numeric, 2), 0) FROM flatter_test.old_result;" | tr -d ' ')
echo "  OLD: ${old_count} polygons, area ${old_area}"
echo ""

echo "[2/5] Testing NEW method (pre-aggregate by fid before polygonize)..."

psql ${dbpar} << 'EOF'
CREATE TABLE flatter_test.new_result AS
WITH grouped AS (
    SELECT ST_Collect(geom) as geom
    FROM flatter_test.tiled
    WHERE qid = 306
    GROUP BY fid
),
boundaries AS (
    SELECT ST_Boundary(geom) as geom
    FROM grouped
),
merged AS (
    SELECT ST_LineMerge(ST_Union(geom)) as geom
    FROM boundaries
),
noded AS (
    SELECT ST_Node(geom) as geom
    FROM merged
)
SELECT (ST_Dump(ST_Polygonize(geom))).geom as geom
FROM noded;
EOF

new_count=$(psql ${dbpar} -t -c "SELECT COUNT(*) FROM flatter_test.new_result;" | tr -d ' ')
new_area=$(psql ${dbpar} -t -c "SELECT COALESCE(ROUND(SUM(ST_Area(geom))::numeric, 2), 0) FROM flatter_test.new_result;" | tr -d ' ')
echo "  NEW: ${new_count} polygons, area ${new_area}"
echo ""

echo "[3/5] Comparing outputs..."
if [ "$old_count" = "$new_count" ]; then
    echo "  ✅ Row counts match: ${old_count}"
else
    echo "  ⚠️  Row counts differ: OLD=${old_count}, NEW=${new_count}"
fi

area_diff=$(psql ${dbpar} -t -c "SELECT ROUND(ABS($old_area - $new_area), 4);" | tr -d ' ')
echo "  Area difference: ${area_diff}"
echo ""

echo "[4/5] Running timed comparison..."

echo "  OLD method..."
psql ${dbpar} << 'EOF'
\timing on
DROP TABLE IF EXISTS flatter_test.old_result;
WITH boundaries AS (
    SELECT ST_Boundary(geom) as geom
    FROM flatter_test.tiled
    WHERE qid = 306
),
merged AS (
    SELECT ST_LineMerge(ST_Union(geom)) as geom
    FROM boundaries
),
noded AS (
    SELECT ST_Node(geom) as geom
    FROM merged
)
SELECT (ST_Dump(ST_Polygonize(geom))).geom as geom
FROM noded
INTO flatter_test.old_result;
\timing off
EOF

echo ""
echo "  NEW method..."
psql ${dbpar} << 'EOF'
\timing on
DROP TABLE IF EXISTS flatter_test.new_result;
WITH grouped AS (
    SELECT ST_Collect(geom) as geom
    FROM flatter_test.tiled
    WHERE qid = 306
    GROUP BY fid
),
boundaries AS (
    SELECT ST_Boundary(geom) as geom
    FROM grouped
),
merged AS (
    SELECT ST_LineMerge(ST_Union(geom)) as geom
    FROM boundaries
),
noded AS (
    SELECT ST_Node(geom) as geom
    FROM merged
)
SELECT (ST_Dump(ST_Polygonize(geom))).geom as geom
FROM noded
INTO flatter_test.new_result;
\timing off
EOF

echo ""

echo "[5/5] Summary..."

psql ${dbpar} << EOF
SELECT
    'OLD rows: ${old_count}, area: ${old_area}' as old_stats,
    'NEW rows: ${new_count}, area: ${new_area}' as new_stats,
    CASE WHEN ABS($old_area - $new_area) < 0.01 THEN '✅ Outputs match' ELSE '❌ Outputs differ' END as result;
EOF

psql ${dbpar} -c "DROP SCHEMA IF EXISTS flatter_test CASCADE;"

echo ""
echo "=============================================="
echo "FLATTEN PRE-AGGREGATION TEST COMPLETE"
echo "=============================================="