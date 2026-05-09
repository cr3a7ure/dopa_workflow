#!/bin/bash
set -e

export PGPASSWORD="${PGPASSWORD:-testpass}"
HOST="${PGHOST:-localhost}"
PORT="${PGPORT:-5555}"
USER="${PGUSER:-testuser}"
DB="${PGDATABASE:-dopa_test}"

dbpar2="-h ${HOST} -p ${PORT} -U ${USER} -d ${DB}"

echo "=============================================="
echo "Creating 5% Test Data for DOPA Optimization Tests"
echo "=============================================="
echo "Target: ~5% of production dataset"
echo "Production: 300 countries, 1097 ecoregions, 238K WDPA"
echo "Target: ~15 countries, ~55 ecoregions, ~12K WDPA features"
echo ""

echo "[1/8] Cleaning up and creating test schema..."
psql ${dbpar2} << 'SQL'
DROP SCHEMA IF EXISTS cep_test CASCADE;
CREATE SCHEMA cep_test;
SQL

echo "[2/8] Creating grid table (30x30 degree tiles)..."
psql ${dbpar2} << 'SQL'
CREATE TABLE cep_test.z_grid (
    qid serial PRIMARY KEY,
    col integer,
    row integer,
    geom geometry(Polygon, 4326)
);

-- Generate grid covering major land masses (focus on usable tiles)
INSERT INTO cep_test.z_grid (qid, col, row, geom)
SELECT
    row_number() over () as qid,
    x as col,
    y as row,
    ST_MakeEnvelope(x, y, x + 1, y + 1, 4326) as geom
FROM generate_series(-180, 179, 1) as x
CROSS JOIN generate_series(-90, 89, 1) as y;
SQL

grid_count=$(psql ${dbpar2} -t -c "SELECT COUNT(*) FROM cep_test.z_grid;")
echo "Created ${grid_count} grid tiles (1-degree)"

echo "[3/8] Creating test input geometries (scaled to ~5%)..."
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

-- Generate ~15 test country polygons (scaled representation)
INSERT INTO cep_test.a_input_country (fid, qid, geom, valid, st_geometrytype)
SELECT
    fid,
    qid,
    geom,
    ST_IsValid(geom) as valid,
    ST_GeometryType(geom) as st_geometrytype
FROM (
    SELECT
        row_number() over () as tid,
        ((row_number() over () - 1) / 30 + 1)::integer as fid,
        ((row_number() over () - 1) % 648 + 18000)::integer as qid,
        ST_Buffer(
            ST_MakeEnvelope(
                random() * 360 - 180,
                random() * 180 - 90,
                random() * 360 - 180,
                random() * 180 - 90,
                4326
            ),
            0.5
        ) as geom
    FROM generate_series(1, 450)  -- ~15 countries worth of data
) sub;
SQL

country_count=$(psql ${dbpar2} -t -c "SELECT COUNT(*) FROM cep_test.a_input_country;")
invalid_count=$(psql ${dbpar2} -t -c "SELECT COUNT(*) FROM cep_test.a_input_country WHERE valid = false;")
echo "Created ${country_count} country geometries (${invalid_count} invalid)"

echo "[4/8] Creating ecoregion test data (~55 ecoregions)..."
psql ${dbpar2} << 'SQL'
CREATE TABLE cep_test.a_input_ecoregion (
    tid serial PRIMARY KEY,
    fid integer,
    qid integer,
    geom geometry(Polygon, 4326),
    valid boolean,
    st_geometrytype text
);

CREATE INDEX cep_test_ecoregion_geom_idx ON cep_test.a_input_ecoregion USING GIST(geom);
CREATE INDEX cep_test_ecoregion_qid_idx ON cep_test.a_input_ecoregion(qid);

-- Generate ~55 ecoregion polygons
INSERT INTO cep_test.a_input_ecoregion (fid, qid, geom, valid, st_geometrytype)
SELECT
    fid,
    qid,
    geom,
    ST_IsValid(geom) as valid,
    ST_GeometryType(geom) as st_geometrytype
FROM (
    SELECT
        row_number() over () as tid,
        ((row_number() over () - 1) / 20 + 1000)::integer as fid,
        ((row_number() over () - 1) % 648 + 18000)::integer as qid,
        ST_Buffer(
            ST_MakeEnvelope(
                random() * 360 - 180,
                random() * 180 - 90,
                random() * 360 - 180,
                random() * 180 - 90,
                4326
            ),
            0
        ) as geom
    FROM generate_series(1, 1100)  -- ~55 ecoregions worth
) sub;
SQL

ecoregion_count=$(psql ${dbpar2} -t -c "SELECT COUNT(*) FROM cep_test.a_input_ecoregion;")
echo "Created ${ecoregion_count} ecoregion geometries"

echo "[5/8] Creating WDPA test data (~12K protected areas)..."
psql ${dbpar2} << 'SQL'
CREATE TABLE cep_test.a_input_wdpa (
    tid serial PRIMARY KEY,
    fid integer,
    qid integer,
    geom geometry(Polygon, 4326),
    valid boolean,
    st_geometrytype text
);

CREATE INDEX cep_test_wdpa_geom_idx ON cep_test.a_input_wdpa USING GIST(geom);
CREATE INDEX cep_test_wdpa_qid_idx ON cep_test.a_input_wdpa(qid);

-- Generate ~12K WDPA polygons (5% of 238K)
INSERT INTO cep_test.a_input_wdpa (fid, qid, geom, valid, st_geometrytype)
SELECT
    fid,
    qid,
    geom,
    ST_IsValid(geom) as valid,
    ST_GeometryType(geom) as st_geometrytype
FROM (
    SELECT
        row_number() over () as tid,
        ((row_number() over () - 1) / 10 + 10000)::integer as fid,
        ((row_number() over () - 1) % 648 + 18000)::integer as qid,
        -- Some valid, some with issues
        CASE WHEN random() > 0.1
        THEN ST_Buffer(
            ST_MakeEnvelope(
                random() * 360 - 180,
                random() * 180 - 90,
                random() * 360 - 180,
                random() * 180 - 90,
                4326
            ),
            0
        )
        ELSE ST_Buffer(
            ST_MakeEnvelope(
                random() * 360 - 180,
                random() * 180 - 90,
                random() * 360 - 180,
                random() * 180 - 90,
                4326
            ),
            0.1
        )
        END as geom
    FROM generate_series(1, 12000)  -- ~5% of WDPA
) sub;
SQL

wdpa_count=$(psql ${dbpar2} -t -c "SELECT COUNT(*) FROM cep_test.a_input_wdpa;")
wdpa_invalid=$(psql ${dbpar2} -t -c "SELECT COUNT(*) FROM cep_test.a_input_wdpa WHERE valid = false;")
echo "Created ${wdpa_count} WDPA geometries (${wdpa_invalid} invalid)"

echo "[6/8] Creating clip tables..."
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

CREATE INDEX cep_test_clip_country_geom_idx ON cep_test.b_clip_country USING GIST(geom);
CREATE INDEX cep_test_clip_country_qid_idx ON cep_test.b_clip_country(qid);

CREATE TABLE cep_test.b_clip_ecoregion (
    tid serial PRIMARY KEY,
    qid integer,
    fid integer,
    path integer,
    geom geometry(Polygon, 4326),
    valid boolean,
    st_geometrytype text
);

CREATE INDEX cep_test_clip_ecoregion_geom_idx ON cep_test.b_clip_ecoregion USING GIST(geom);
CREATE INDEX cep_test_clip_ecoregion_qid_idx ON cep_test.b_clip_ecoregion(qid);

CREATE TABLE cep_test.b_clip_wdpa (
    tid serial PRIMARY KEY,
    qid integer,
    fid integer,
    path integer,
    geom geometry(Polygon, 4326),
    valid boolean,
    st_geometrytype text
);

CREATE INDEX cep_test_clip_wdpa_geom_idx ON cep_test.b_clip_wdpa USING GIST(geom);
CREATE INDEX cep_test_clip_wdpa_qid_idx ON cep_test.b_clip_wdpa(qid);
SQL

echo "[7/8] Creating raster and tiled tables..."
psql ${dbpar2} << 'SQL'
CREATE TABLE cep_test.c_raster_country (
    rid serial PRIMARY KEY,
    qid integer,
    fid integer,
    rast raster,
    geom geometry
);

CREATE INDEX cep_test_raster_country_geom_idx ON cep_test.c_raster_country USING GIST(geom);

CREATE TABLE cep_test.c_raster_ecoregion (
    rid serial PRIMARY KEY,
    qid integer,
    fid integer,
    rast raster,
    geom geometry
);

CREATE INDEX cep_test_raster_ecoregion_geom_idx ON cep_test.c_raster_ecoregion USING GIST(geom);

CREATE TABLE cep_test.c_raster_wdpa (
    rid serial PRIMARY KEY,
    qid integer,
    fid integer,
    rast raster,
    geom geometry
);

CREATE INDEX cep_test_raster_wdpa_geom_idx ON cep_test.c_raster_wdpa USING GIST(geom);

-- Tiled tables
CREATE TABLE cep_test.da_tiled_country (
    tid serial PRIMARY KEY,
    qid integer,
    fid integer,
    path integer,
    geom geometry(Polygon, 4326),
    sqkm double precision
);

CREATE INDEX cep_test_tiled_country_qid_idx ON cep_test.da_tiled_country(qid);
CREATE INDEX cep_test_tiled_country_geom_idx ON cep_test.da_tiled_country USING GIST(geom);

CREATE TABLE cep_test.da_tiled_ecoregion (
    tid serial PRIMARY KEY,
    qid integer,
    fid integer,
    path integer,
    geom geometry(Polygon, 4326),
    sqkm double precision
);

CREATE INDEX cep_test_tiled_ecoregion_qid_idx ON cep_test.da_tiled_ecoregion(qid);
CREATE INDEX cep_test_tiled_ecoregion_geom_idx ON cep_test.da_tiled_ecoregion USING GIST(geom);

CREATE TABLE cep_test.da_tiled_wdpa (
    tid serial PRIMARY KEY,
    qid integer,
    fid integer,
    path integer,
    geom geometry(Polygon, 4326),
    sqkm double precision
);

CREATE INDEX cep_test_tiled_wdpa_qid_idx ON cep_test.da_tiled_wdpa(qid);
CREATE INDEX cep_test_tiled_wdpa_geom_idx ON cep_test.da_tiled_wdpa USING GIST(geom);
SQL

echo "[8/8] Creating aggregated tables..."
psql ${dbpar2} << 'SQL'
CREATE TABLE cep_test.dc_tiled_all (
    tid serial PRIMARY KEY,
    qid integer,
    fid integer,
    source text,
    geom geometry(Polygon, 4326),
    sqkm double precision
);

CREATE INDEX cep_test_dc_tiled_all_qid_idx ON cep_test.dc_tiled_all(qid);
CREATE INDEX cep_test_dc_tiled_all_source_idx ON cep_test.dc_tiled_all(source);
CREATE INDEX cep_test_dc_tiled_all_geom_idx ON cep_test.dc_tiled_all USING GIST(geom);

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

CREATE INDEX cep_test_flat_all_qid_idx ON cep_test.e_flat_all(qid);
CREATE INDEX cep_test_flat_all_geom_idx ON cep_test.e_flat_all USING GIST(geom);
CREATE INDEX cep_test_flat_all_point_idx ON cep_test.e_flat_all USING GIST(point);
SQL

echo ""
echo "=============================================="
echo "5% Test Data Created Successfully"
echo "=============================================="
echo ""
echo "Summary:"
echo "  Grid tiles: $(psql ${dbpar2} -t -c 'SELECT COUNT(*) FROM cep_test.z_grid;' | tr -d ' ')"
echo "  Country geometries: $(psql ${dbpar2} -t -c 'SELECT COUNT(*) FROM cep_test.a_input_country;' | tr -d ' ')"
echo "  Ecoregion geometries: $(psql ${dbpar2} -t -c 'SELECT COUNT(*) FROM cep_test.a_input_ecoregion;' | tr -d ' ')"
echo "  WDPA geometries: $(psql ${dbpar2} -t -c 'SELECT COUNT(*) FROM cep_test.a_input_wdpa;' | tr -d ' ')"
echo ""
echo "This represents approximately 5% of production scale"
echo "Production: 300 countries, 1097 ecoregions, 238K WDPA"
echo "Test: ~450 countries, ~1100 ecoregions, ~12K WDPA"
echo ""
echo "Ready for performance comparison testing!"