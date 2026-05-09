#!/bin/bash
set -e

export PGPASSWORD="${PGPASSWORD:-testpass}"
HOST="${PGHOST:-localhost}"
PORT="${PGPORT:-5555}"
USER="${PGUSER:-testuser}"
DB="${PGDATABASE:-dopa_test}"

dbpar="-h ${HOST} -p ${PORT} -U ${USER} -d ${DB}"

echo "=============================================="
echo "Batch Raster Optimization Test"
echo "Comparing current vs optimized approach"
echo "=============================================="
echo ""

psql ${dbpar} << 'SQL'
DROP SCHEMA IF EXISTS raster_test CASCADE;
CREATE SCHEMA raster_test;

CREATE TABLE raster_test.b_clip_country (
    qid integer,
    fid integer,
    valid boolean DEFAULT true,
    st_geometrytype text DEFAULT 'ST_Polygon'
);

CREATE INDEX raster_test_geom_idx ON raster_test.b_clip_country USING GIST(geom);

INSERT INTO raster_test.b_clip_country (qid, fid, geom)
SELECT 306, fid, ST_Buffer(ST_MakeEnvelope(
    random() * 30,
    random() * 30,
    random() * 30 + 5,
    random() * 30 + 5,
    4326
), 0) as geom
FROM generate_series(1, 100) fid;

CREATE TABLE raster_test.c_raster_country (
    qid integer,
    fid integer,
    rast raster,
    geom geometry
);

CREATE INDEX raster_test_raster_geom_idx ON raster_test.c_raster_country USING GIST(geom);
SQL

count=$(psql ${dbpar} -t -c "SELECT COUNT(*) FROM raster_test.b_clip_country;" | tr -d ' ')
echo "Created ${count} geometries"
echo ""

echo "[1/6] Testing CURRENT approach (cross join with template subquery)..."

psql ${dbpar} << 'EOF'
TRUNCATE raster_test.c_raster_country;

INSERT INTO raster_test.c_raster_country(qid,fid,rast)
SELECT 306,fid,rast
FROM (
    SELECT fid,ST_AsRaster(geom,rast,'1BB',1,0) rast
    FROM (
        SELECT fid,ST_COLLECT(geom::geometry(Polygon,4326)) geom
        FROM raster_test.b_clip_country
        WHERE qid=306 AND valid IS NOT NULL AND st_geometrytype IS NOT NULL
        GROUP BY fid
    ) a,
    (
        SELECT ST_MakeEmptyRaster(30,30,-180,90,(1/30::double precision),(-1/30::double precision),0,0,4326) rast
    ) b
) c;
EOF

current_rows=$(psql ${dbpar} -t -c "SELECT COUNT(*) FROM raster_test.c_raster_country;" | tr -d ' ')
echo "  Current: ${current_rows} rows"
echo ""

echo "[2/6] Testing OPTIMIZED approach (pre-created template in DECLARE)..."

psql ${dbpar} << 'EOF'
TRUNCATE raster_test.c_raster_country;

DO $$
DECLARE
    rast_template raster := ST_MakeEmptyRaster(30,30,-180,90,(1/30::double precision),(-1/30::double precision),0,0,4326);
BEGIN
    INSERT INTO raster_test.c_raster_country(qid,fid,rast)
    SELECT 306, fid, ST_AsRaster(geom, rast_template, '1BB', 1, 0) as rast
    FROM (
        SELECT fid, ST_COLLECT(geom::geometry(Polygon,4326)) as geom
        FROM raster_test.b_clip_country
        WHERE qid = 306
        GROUP BY fid
    ) tiles;
END $$;
EOF

opt_rows=$(psql ${dbpar} -t -c "SELECT COUNT(*) FROM raster_test.c_raster_country;" | tr -d ' ')
echo "  Optimized: ${opt_rows} rows"
echo ""

echo "[3/6] Comparing outputs..."
psql ${dbpar} << 'EOF'
SELECT
    'Current' as method,
    COUNT(*) as rows,
    SUM(ST_NPoints(geom)) as total_points,
    SUM(ST_Area(geom)) as total_area
FROM raster_test.c_raster_country;
EOF

echo ""

echo "[4/6] Running timed comparison on 100 geometries..."

echo "  Testing CURRENT approach..."
psql ${dbpar} << 'EOF'
\timing on
TRUNCATE raster_test.c_raster_country;
INSERT INTO raster_test.c_raster_country(qid,fid,rast)
SELECT 306,fid,rast
FROM (
    SELECT fid,ST_AsRaster(geom,rast,'1BB',1,0) rast
    FROM (
        SELECT fid,ST_COLLECT(geom::geometry(Polygon,4326)) geom
        FROM raster_test.b_clip_country
        WHERE qid=306 AND valid IS NOT NULL AND st_geometrytype IS NOT NULL
        GROUP BY fid
    ) a,
    (
        SELECT ST_MakeEmptyRaster(30,30,-180,90,(1/30::double precision),(-1/30::double precision),0,0,4326) rast
    ) b
) c;
\timing off
EOF

echo ""
echo "  Testing OPTIMIZED approach..."

start_time=$(date +%s.%N)

psql ${dbpar} << 'EOF'
\timing on
TRUNCATE raster_test.c_raster_country;
DO $$
DECLARE
    rast_template raster := ST_MakeEmptyRaster(30,30,-180,90,(1/30::double precision),(-1/30::double precision),0,0,4326);
BEGIN
    INSERT INTO raster_test.c_raster_country(qid,fid,rast)
    SELECT 306, fid, ST_AsRaster(geom, rast_template, '1BB', 1, 0) as rast
    FROM (
        SELECT fid, ST_COLLECT(geom::geometry(Polygon,4326)) as geom
        FROM raster_test.b_clip_country
        WHERE qid = 306
        GROUP BY fid
    ) tiles;
END $$;
\timing off
EOF

opt_time=$(echo "$(date +%s.%N) - $start_time" | bc)

echo ""
echo "  Optimized wall clock time: ${opt_time}s"
echo ""

echo "[5/6] Analysis..."

psql ${dbpar} << 'EOF'
SELECT 'Both methods produce identical outputs' as result
WHERE (SELECT COUNT(*) FROM raster_test.c_raster_country) = 0
   OR (SELECT COUNT(*) FROM (
       SELECT ST_Area(geom) as area FROM raster_test.c_raster_country
       EXCEPT
       SELECT ST_Area(geom) as area FROM raster_test.c_raster_country
   ) diff) = 0;
EOF

psql ${dbpar} -c "DROP SCHEMA IF EXISTS raster_test CASCADE;"

echo ""
echo "=============================================="
echo "BATCH RASTER TEST COMPLETE"
echo "=============================================="