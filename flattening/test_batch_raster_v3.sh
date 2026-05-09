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
echo "=============================================="
echo ""

psql ${dbpar} << 'SQL'
DROP SCHEMA IF EXISTS raster_test CASCADE;
CREATE SCHEMA raster_test;

CREATE TABLE raster_test.b_clip_country (
    qid integer,
    fid integer,
    geom geometry(Polygon, 4326),
    valid boolean DEFAULT true,
    st_geometrytype text DEFAULT 'ST_Polygon'
);

CREATE INDEX raster_test_geom_idx ON raster_test.b_clip_country USING GIST(geom);

INSERT INTO raster_test.b_clip_country (qid, fid, geom)
SELECT 306, (row_number() over ())::int as fid, ST_Buffer(ST_MakeEnvelope(
    random() * 30,
    random() * 30,
    random() * 30 + 5,
    random() * 30 + 5,
    4326
), 0) as geom
FROM generate_series(1, 100);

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

echo "[1/4] Testing CURRENT approach (cross join with template subquery)..."

psql ${dbpar} << 'EOF'
TRUNCATE raster_test.c_raster_country;

INSERT INTO raster_test.c_raster_country(qid,fid,rast)
SELECT 306,fid,rast
FROM (
    SELECT fid,ST_AsRaster(geom,rast,'1BB',1,0) rast
    FROM (
        SELECT fid,ST_COLLECT(geom) geom
        FROM raster_test.b_clip_country
        WHERE qid=306 AND valid IS NOT NULL AND st_geometrytype IS NOT NULL
        GROUP BY fid
    ) a,
    (
        SELECT ST_MakeEmptyRaster(30,30,-180,90,(1/30::double precision),(-1/30::double precision),0,0,4326) rast
    ) b
) c;

UPDATE raster_test.c_raster_country SET geom = ST_Polygon(rast) WHERE qid=306 AND rast IS NOT NULL;
EOF

current_rows=$(psql ${dbpar} -t -c "SELECT COUNT(*) FROM raster_test.c_raster_country WHERE geom IS NOT NULL;" | tr -d ' ')
current_area=$(psql ${dbpar} -t -c "SELECT ROUND(SUM(ST_Area(geom))::numeric, 2) FROM raster_test.c_raster_country WHERE geom IS NOT NULL;" | tr -d ' ')
echo "  Current: ${current_rows} rows, total area ${current_area}"
echo ""

echo "[2/4] Testing OPTIMIZED approach (pre-created template in DECLARE)..."

psql ${dbpar} << 'EOF'
TRUNCATE raster_test.c_raster_country;

DO $$
DECLARE
    rast_template raster := ST_MakeEmptyRaster(30,30,-180,90,(1/30::double precision),(-1/30::double precision),0,0,4326);
BEGIN
    INSERT INTO raster_test.c_raster_country(qid,fid,rast)
    SELECT 306, fid, ST_AsRaster(geom, rast_template, '1BB', 1, 0) as rast
    FROM (
        SELECT fid, ST_COLLECT(geom) as geom
        FROM raster_test.b_clip_country
        WHERE qid = 306
        GROUP BY fid
    ) tiles;
END $$;

UPDATE raster_test.c_raster_country SET geom = ST_Polygon(rast) WHERE qid=306 AND rast IS NOT NULL;
EOF

opt_rows=$(psql ${dbpar} -t -c "SELECT COUNT(*) FROM raster_test.c_raster_country WHERE geom IS NOT NULL;" | tr -d ' ')
opt_area=$(psql ${dbpar} -t -c "SELECT ROUND(SUM(ST_Area(geom))::numeric, 2) FROM raster_test.c_raster_country WHERE geom IS NOT NULL;" | tr -d ' ')
echo "  Optimized: ${opt_rows} rows, total area ${opt_area}"
echo ""

echo "[3/4] Running timed comparison..."

echo "  CURRENT timing..."
psql ${dbpar} << 'EOF'
\timing on
TRUNCATE raster_test.c_raster_country;
INSERT INTO raster_test.c_raster_country(qid,fid,rast)
SELECT 306,fid,rast
FROM (
    SELECT fid,ST_AsRaster(geom,rast,'1BB',1,0) rast
    FROM (
        SELECT fid,ST_COLLECT(geom) geom
        FROM raster_test.b_clip_country
        WHERE qid=306 AND valid IS NOT NULL AND st_geometrytype IS NOT NULL
        GROUP BY fid
    ) a,
    (
        SELECT ST_MakeEmptyRaster(30,30,-180,90,(1/30::double precision),(-1/30::double precision),0,0,4326) rast
    ) b
) c;
UPDATE raster_test.c_raster_country SET geom = ST_Polygon(rast) WHERE qid=306 AND rast IS NOT NULL;
\timing off
EOF

echo ""
echo "  OPTIMIZED timing..."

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
        SELECT fid, ST_COLLECT(geom) as geom
        FROM raster_test.b_clip_country
        WHERE qid = 306
        GROUP BY fid
    ) tiles;
END $$;
UPDATE raster_test.c_raster_country SET geom = ST_Polygon(rast) WHERE qid=306 AND rast IS NOT NULL;
\timing off
EOF

echo ""

echo "[4/4] Summary..."
if [ "$current_rows" = "$opt_rows" ]; then
    echo "  ✅ Row counts match: ${current_rows}"
else
    echo "  ❌ Row counts differ: Current=${current_rows}, Optimized=${opt_rows}"
fi

psql ${dbpar} -c "DROP SCHEMA IF EXISTS raster_test CASCADE;"

echo ""
echo "=============================================="
echo "BATCH RASTER TEST COMPLETE"
echo "=============================================="