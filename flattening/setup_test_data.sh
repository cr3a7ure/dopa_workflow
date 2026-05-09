#!/bin/bash
set -e

export PGPASSWORD="${PGPASSWORD:-testpass}"
HOST="${PGHOST:-localhost}"
PORT="${PGPORT:-5555}"
USER="${PGUSER:-testuser}"
DB="${PGDATABASE:-dopa_test}"

dbpar2="-h ${HOST} -p ${PORT} -U ${USER} -d ${DB}"

echo "=============================================="
echo "Creating Test Data for DOPA Optimization Tests"
echo "=============================================="

echo "[1/7] Creating test schema and grid..."
psql ${dbpar2} << 'SQL'
DROP SCHEMA IF EXISTS cep_test CASCADE;
CREATE SCHEMA cep_test;

-- Create grid table (10x10 degree tiles for testing)
CREATE TABLE cep_test.z_grid (
    qid serial PRIMARY KEY,
    col integer,
    row integer,
    geom geometry(Polygon, 4326)
);

-- Generate 10x10 grid tiles (simplified)
INSERT INTO cep_test.z_grid (qid, col, row, geom)
SELECT
    row_number() over () as qid,
    x as col,
    y as row,
    ST_MakeEnvelope(x, y, x + 10, y + 10, 4326) as geom
FROM generate_series(-180, 170, 10) as x
CROSS JOIN generate_series(-90, 80, 10) as y;
SQL

grid_count=$(psql ${dbpar2} -t -c "SELECT COUNT(*) FROM cep_test.z_grid;")
echo "Created ${grid_count} grid tiles"

echo "[2/7] Creating test input table with geometries..."
psql ${dbpar2} << 'SQL'
CREATE TABLE cep_test.a_input_country (
    tid serial PRIMARY KEY,
    fid integer,
    qid integer,
    geom geometry(Polygon, 4326),
    valid boolean,
    st_geometrytype text
);

CREATE INDEX cep_test_country_geom_idx ON cep_test.a_input_country USING GIST(geom);
CREATE INDEX cep_test_country_qid_idx ON cep_test.a_input_country(qid);

-- Insert test geometries (some overlapping, some valid, some invalid)
INSERT INTO cep_test.a_input_country (fid, qid, geom, valid, st_geometrytype)
SELECT
    row_number() over () as fid,
    18000 + (row_number() over () / 10)::integer as qid,
    geom,
    ST_IsValid(geom) as valid,
    ST_GeometryType(geom) as st_geometrytype
FROM (
    -- Tile 18000: 6 polygons (some will overlap)
    SELECT ST_GeomFromText('POLYGON((0 0, 5 0, 5 5, 0 5, 0 0))') as geom
    UNION ALL
    SELECT ST_GeomFromText('POLYGON((3 0, 8 0, 8 5, 3 5, 3 0))') as geom  -- overlaps with first
    UNION ALL
    SELECT ST_GeomFromText('POLYGON((0 5, 5 5, 5 10, 0 10, 0 5))') as geom
    UNION ALL
    SELECT ST_GeomFromText('POLYGON((5 5, 10 5, 10 10, 5 10, 5 5))') as geom
    UNION ALL
    SELECT ST_GeomFromText('POLYGON((10 0, 15 0, 15 5, 10 5, 10 0))') as geom
    UNION ALL
    SELECT ST_GeomFromText('POLYGON((7 3, 12 3, 12 8, 7 8, 7 3))') as geom  -- overlaps
    -- Tile 18001
    UNION ALL
    SELECT ST_GeomFromText('POLYGON((0 10, 5 10, 5 15, 0 15, 0 10))') as geom
    UNION ALL
    SELECT ST_GeomFromText('POLYGON((5 10, 10 10, 10 15, 5 15, 5 10))') as geom
    UNION ALL
    SELECT ST_GeomFromText('POLYGON((10 10, 15 10, 15 15, 10 15, 10 10))') as geom
    -- Tile 18002
    UNION ALL
    SELECT ST_GeomFromText('POLYGON((0 20, 5 20, 5 25, 0 25, 0 20))') as geom
    UNION ALL
    SELECT ST_GeomFromText('POLYGON((5 20, 10 20, 10 25, 5 25, 5 20))') as geom
    -- Add self-intersecting (bowtie) geometry
    UNION ALL
    SELECT ST_GeomFromText('POLYGON((20 0, 25 5, 20 5, 25 0, 20 0))') as geom  -- self-intersecting
) geometries;
SQL

count=$(psql ${dbpar2} -t -c "SELECT COUNT(*) FROM cep_test.a_input_country;")
invalid=$(psql ${dbpar2} -t -c "SELECT COUNT(*) FROM cep_test.a_input_country WHERE valid = false;")
echo "Created ${count} geometries (${invalid} invalid)"

echo "[3/7] Creating clip table..."
psql ${dbpar2} << 'SQL'
CREATE TABLE cep_test.b_clip_country (
    tid serial PRIMARY KEY,
    qid integer,
    fid integer,
    path integer,
    geom geometry(Polygon, 4326),
    valid boolean,
    st_geometrytype text
);

CREATE INDEX cep_test_clip_geom_idx ON cep_test.b_clip_country USING GIST(geom);
CREATE INDEX cep_test_clip_qid_idx ON cep_test.b_clip_country(qid);
SQL

echo "[4/7] Creating raster table..."
psql ${dbpar2} << 'SQL'
CREATE TABLE cep_test.c_raster_country (
    rid serial PRIMARY KEY,
    qid integer,
    fid integer,
    rast raster,
    geom geometry
);

CREATE INDEX cep_test_raster_geom_idx ON cep_test.c_raster_country USING GIST(geom);
CREATE INDEX cep_test_raster_rast_idx ON cep_test.c_raster_country USING GIST(ST_ConvexHull(rast));
SQL

echo "[5/7] Creating tiled table..."
psql ${dbpar2} << 'SQL'
CREATE TABLE cep_test.da_tiled_country (
    tid serial PRIMARY KEY,
    qid integer,
    fid integer,
    path integer,
    geom geometry(Polygon, 4326),
    sqkm double precision
);

CREATE INDEX cep_test_tiled_geom_idx ON cep_test.da_tiled_country USING GIST(geom);
CREATE INDEX cep_test_tiled_qid_idx ON cep_test.da_tiled_country(qid);
SQL

echo "[6/7] Creating aggregated tiled table..."
psql ${dbpar2} << 'SQL'
CREATE TABLE cep_test.dc_tiled_all (
    tid serial PRIMARY KEY,
    qid integer,
    fid integer,
    source text,
    geom geometry(Polygon, 4326),
    sqkm double precision
);

CREATE INDEX cep_test_dc_tiled_geom_idx ON cep_test.dc_tiled_all USING GIST(geom);
CREATE INDEX cep_test_dc_tiled_qid_idx ON cep_test.dc_tiled_all(qid);
CREATE INDEX cep_test_dc_tiled_source_idx ON cep_test.dc_tiled_all(source);
SQL

echo "[7/7] Creating flat table..."
psql ${dbpar2} << 'SQL'
CREATE TABLE cep_test.e_flat_all (
    qid integer NOT NULL,
    tid bigint NOT NULL,
    cid bigint,
    geom geometry,
    point geometry,
    valid boolean,
    st_geometrytype text,
    CONSTRAINT flat_all_pkey PRIMARY KEY (qid, tid)
);

CREATE INDEX cep_test_flat_geom_idx ON cep_test.e_flat_all USING GIST(geom);
CREATE INDEX cep_test_flat_point_idx ON cep_test.e_flat_all USING GIST(point);
SQL

echo ""
echo "=============================================="
echo "Test Data Created Successfully"
echo "=============================================="
echo ""
echo "Summary:"
echo "  Grid tiles: $(psql ${dbpar2} -t -c 'SELECT COUNT(*) FROM cep_test.z_grid;' | tr -d ' ')"
echo "  Input geometries: $(psql ${dbpar2} -t -c 'SELECT COUNT(*) FROM cep_test.a_input_country;' | tr -d ' ')"
echo "  Invalid geometries: $(psql ${dbpar2} -t -c 'SELECT COUNT(*) FROM cep_test.a_input_country WHERE valid = false;' | tr -d ' ')"
echo ""
echo "Database is ready for optimization tests!"
echo ""
echo "Run tests with:"
echo "  export PGHOST=localhost PGPORT=5555 PGUSER=postgres PGDATABASE=dopa_test"
echo "  ./test_step1_st_makevalid.sh"