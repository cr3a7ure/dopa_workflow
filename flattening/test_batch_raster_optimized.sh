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

echo "[0/6] Setting up test data..."

psql ${dbpar} << 'SQL'
DROP SCHEMA IF EXISTS raster_test CASCADE;
CREATE SCHEMA raster_test;

CREATE TABLE raster_test.b_clip_country (
    qid integer,
    fid integer,
    geom geometry(Polygon, 4326)
);

CREATE INDEX raster_test_geom_idx ON raster_test.b_clip_country USING GIST(geom);

INSERT INTO raster_test.b_clip_country (qid, fid, geom)
SELECT 306, fid, geom FROM (
    SELECT 1 as fid, ST_GeomFromText('POLYGON((0 0, 5 0, 5 5, 0 5, 0 0))', 4326) as geom
    UNION ALL
    SELECT 2 as fid, ST_GeomFromText('POLYGON((5 0, 10 0, 10 5, 5 5, 5 0))', 4326) as geom
    UNION ALL
    SELECT 3 as fid, ST_GeomFromText('POLYGON((0 5, 5 5, 5 10, 0 10, 0 5))', 4326) as geom
    UNION ALL
    SELECT 4 as fid, ST_GeomFromText('POLYGON((10 0, 15 0, 15 5, 10 5, 10 0))', 4326) as geom
    UNION ALL
    SELECT 5 as fid, ST_GeomFromText('POLYGON((15 0, 20 0, 20 5, 15 5, 15 0))', 4326) as geom
) f;

CREATE TABLE raster_test.c_raster_country (
    qid integer,
    fid integer,
    rast raster,
    geom geometry
);
SQL

count=$(psql ${dbpar} -t -c "SELECT COUNT(*) FROM raster_test.b_clip_country;" | tr -d ' ')
echo "  Created ${count} geometries for rasterization"
echo ""

echo "[1/6] Testing CURRENT implementation (per-fid raster creation)..."

psql ${dbpar} << 'EOF'
DROP TABLE IF EXISTS raster_test.c_raster_country;
CREATE TABLE raster_test.c_raster_country (
    qid integer,
    fid integer,
    rast raster,
    geom geometry
);

\timing on
INSERT INTO raster_test.c_raster_country(qid,fid,rast)
SELECT 306,fid,rast
FROM (
    SELECT fid,ST_AsRaster(geom,rast,'1BB',1,0) rast
    FROM (
        SELECT fid,ST_COLLECT(geom::geometry(Polygon,4326)) geom
        FROM raster_test.b_clip_country
        WHERE qid=306 AND true IS NULL and true IS NULL
        GROUP BY fid ORDER BY fid
    ) a,
    (
        SELECT ST_MakeEmptyRaster(30,30,-180,90,(1/30::double precision),(-1/30::double precision),0,0,4326) rast
    ) b
    ORDER BY fid
) c;

UPDATE raster_test.c_raster_country SET geom = (SELECT ST_Polygon(rast) geom) WHERE qid=306;
\timing off
EOF

current_rows=$(psql ${dbpar} -t -c "SELECT COUNT(*) FROM raster_test.c_raster_country;" | tr -d ' ')
echo "  Current: ${current_rows} rows created"
echo ""

echo "[2/6] Testing OPTIMIZED (batch with pre-created template)..."

start_time=$(date +%s.%N)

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

UPDATE raster_test.c_raster_country SET geom = ST_Polygon(rast) WHERE qid=306;
EOF

opt_time=$(echo "$(date +%s.%N) - $start_time" | bc)
opt_rows=$(psql ${dbpar} -t -c "SELECT COUNT(*) FROM raster_test.c_raster_country;" | tr -d ' ')
echo "  Optimized: ${opt_rows} rows in ${opt_time}s"
echo ""

echo "[3/6] Verifying outputs match..."

result=$(psql ${dbpar} -t -c "
SELECT CASE WHEN COUNT(*) = 0 THEN 'MATCH' ELSE 'DIFFER' END
FROM (
    SELECT ST_Area(geom) as area FROM raster_test.c_raster_country WHERE fid = 1
    EXCEPT
    SELECT ST_Area(ST_Polygon(ST_AsRaster(
        (SELECT geom FROM raster_test.b_clip_country WHERE fid = 1),
        ST_MakeEmptyRaster(30,30,-180,90,(1/30::double precision),(-1/30::double precision),0,0,4326),
        '1BB', 1, 0
    ))) as area
) diff;
" | tr -d ' ')

echo "  Output comparison: ${result}"
echo ""

echo "[4/6] Testing with larger dataset (100 geometries)..."

psql ${dbpar} << 'SQL'
TRUNCATE raster_test.b_clip_country;
INSERT INTO raster_test.b_clip_country (qid, fid, geom)
SELECT 306, (random() * 100)::int as fid,
    ST_Buffer(ST_MakeEnvelope(
        random() * 360 - 180,
        random() * 180 - 90,
        random() * 360 - 180,
        random() * 180 - 90,
        4326
    ), 0.5) as geom
FROM generate_series(1, 100);
SQL

count=$(psql ${dbpar} -t -c "SELECT COUNT(*) FROM raster_test.b_clip_country;" | tr -d ' ')
echo "  Created ${count} random geometries"
echo ""

echo "[5/6] Benchmark: CURRENT approach..."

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
        WHERE qid=306 AND true IS NULL and true IS NULL
        GROUP BY fid ORDER BY fid
    ) a,
    (
        SELECT ST_MakeEmptyRaster(30,30,-180,90,(1/30::double precision),(-1/30::double precision),0,0,4326) rast
    ) b
    ORDER BY fid
) c;

UPDATE raster_test.c_raster_country SET geom = (SELECT ST_Polygon(rast) geom) WHERE qid=306;
\timing off
EOF

echo ""

echo "[6/6] Benchmark: OPTIMIZED approach..."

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

UPDATE raster_test.c_raster_country SET geom = ST_Polygon(rast) WHERE qid=306;
\timing off
EOF

opt_time=$(echo "$(date +%s.%N) - $start_time" | bc)
opt_rows=$(psql ${dbpar} -t -c "SELECT COUNT(*) FROM raster_test.c_raster_country;" | tr -d ' ')
echo "  Optimized: ${opt_rows} rows in ${opt_time}s"
echo ""

psql ${dbpar} -c "DROP SCHEMA IF EXISTS raster_test CASCADE;"

echo "=============================================="
echo "BATCH RASTER TEST COMPLETE"
echo "=============================================="