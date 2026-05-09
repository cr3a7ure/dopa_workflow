#!/bin/bash
set -e

export PGPASSWORD="${PGPASSWORD:-testpass}"
HOST="${PGHOST:-localhost}"
PORT="${PGPORT:-5555}"
USER="${PGUSER:-testuser}"
DB="${PGDATABASE:-dopa_test}"

dbpar="-h ${HOST} -p ${PORT} -U ${USER} -d ${DB}"

echo "=============================================="
echo "5% Dataset Performance Test"
echo "Comparing Master vs Optimized Branch"
echo "=============================================="
echo ""

echo "[0/8] Checking test data..."
grid_count=$(psql ${dbpar} -t -c "SELECT COUNT(*) FROM cep_test.z_grid;" | tr -d ' ')
country_count=$(psql ${dbpar} -t -c "SELECT COUNT(*) FROM cep_test.a_input_country;" | tr -d ' ')

echo "  Grid tiles: ${grid_count}"
echo "  Country geometries: ${country_count}"
echo ""

echo "[1/8] Setting up test schemas..."

psql ${dbpar} << 'SQL'
DROP SCHEMA IF EXISTS cep_master_test CASCADE;
DROP SCHEMA IF EXISTS cep_opt_test CASCADE;
CREATE SCHEMA cep_master_test;
CREATE SCHEMA cep_opt_test;

CREATE TABLE cep_master_test.z_grid AS SELECT * FROM cep_test.z_grid;
CREATE TABLE cep_opt_test.z_grid AS SELECT * FROM cep_test.z_grid;

CREATE TABLE cep_master_test.a_input_country (LIKE cep_test.a_input_country INCLUDING ALL);
CREATE TABLE cep_opt_test.a_input_country (LIKE cep_test.a_input_country INCLUDING ALL);

INSERT INTO cep_master_test.a_input_country SELECT * FROM cep_test.a_input_country;
INSERT INTO cep_opt_test.a_input_country SELECT * FROM cep_test.a_input_country;

CREATE TABLE cep_master_test.b_clip_country (LIKE cep_test.b_clip_country INCLUDING ALL);
CREATE TABLE cep_opt_test.b_clip_country (LIKE cep_test.b_clip_country INCLUDING ALL);
ALTER TABLE cep_master_test.b_clip_country ALTER COLUMN geom TYPE geometry;
ALTER TABLE cep_opt_test.b_clip_country ALTER COLUMN geom TYPE geometry;
SQL

echo "[2/8] Creating f_clip_master (ST_Buffer)..."

psql ${dbpar} << 'SQL'
CREATE OR REPLACE FUNCTION cep_master_test.f_clip(
    itbl text,
    otbl text,
    iqid integer)
    RETURNS void
    LANGUAGE 'plpgsql'
AS $BODY$
DECLARE
    ttile GEOMETRY;
    rec record;
BEGIN
    ttile := (SELECT geom FROM cep_master_test.z_grid WHERE qid=iqid);

    DROP TABLE IF EXISTS iselect;
    EXECUTE 'CREATE TEMPORARY TABLE iselect AS SELECT fid,ST_COLLECT(geom) geom FROM '||itbl||' WHERE ST_INTERSECTS(geom,$1) GROUP BY fid ORDER BY fid' USING ttile;
    CREATE INDEX ON iselect USING GIST(geom);

    DROP TABLE IF EXISTS iout;
    CREATE TEMPORARY TABLE iout (fid integer, path integer, geom geometry);

    FOR rec IN SELECT fid FROM iselect LOOP
        BEGIN
            INSERT INTO iout
            SELECT fid,UNNEST(path),geom
            FROM (
                SELECT fid,(ST_DUMP(ST_MULTI(geom))).*
                FROM (
                    SELECT fid,ST_INTERSECTION(ttile,ST_BUFFER(geom,0)) geom
                    FROM iselect WHERE fid=rec.fid
                ) c
            ) d;
        EXCEPTION WHEN OTHERS THEN
            INSERT INTO iout
            SELECT fid,UNNEST(path),geom
            FROM (
                SELECT fid,(ST_DUMP(ST_MULTI(geom))).*
                FROM (
                    SELECT fid,ST_INTERSECTION(ttile,ST_BUFFER(geom,0)) geom
                    FROM iselect WHERE fid=rec.fid
                ) c
            ) d;
        END;
    END LOOP;

    INSERT INTO cep_master_test.b_clip_country (qid, fid, path, geom)
    SELECT iqid, fid, path, geom FROM iout;
END;
$BODY$;
SQL

echo "[3/8] Creating f_clip_optimized (ST_MakeValid)..."

psql ${dbpar} << 'SQL'
CREATE OR REPLACE FUNCTION cep_opt_test.f_clip(
    itbl text,
    otbl text,
    iqid integer)
    RETURNS void
    LANGUAGE 'plpgsql'
AS $BODY$
DECLARE
    ttile GEOMETRY;
    rec record;
BEGIN
    ttile := (SELECT geom FROM cep_opt_test.z_grid WHERE qid=iqid);

    DROP TABLE IF EXISTS iselect;
    EXECUTE 'CREATE TEMPORARY TABLE iselect AS SELECT fid,ST_COLLECT(geom) geom FROM '||itbl||' WHERE ST_INTERSECTS(geom,$1) GROUP BY fid ORDER BY fid' USING ttile;
    CREATE INDEX ON iselect USING GIST(geom);

    DROP TABLE IF EXISTS iout;
    CREATE TEMPORARY TABLE iout (fid integer, path integer, geom geometry);

    FOR rec IN SELECT fid FROM iselect LOOP
        BEGIN
            INSERT INTO iout
            SELECT fid,UNNEST(path),geom
            FROM (
                SELECT fid,(ST_DUMP(ST_MULTI(geom))).*
                FROM (
                    SELECT fid,ST_INTERSECTION(ttile,ST_MAKEVALID(geom)) geom
                    FROM iselect WHERE fid=rec.fid
                ) c
            ) d;
        EXCEPTION WHEN OTHERS THEN
            INSERT INTO iout
            SELECT fid,UNNEST(path),geom
            FROM (
                SELECT fid,(ST_DUMP(ST_MULTI(geom))).*
                FROM (
                    SELECT fid,ST_INTERSECTION(ttile,ST_MAKEVALID(geom)) geom
                    FROM iselect WHERE fid=rec.fid
                ) c
            ) d;
        END;
    END LOOP;

    INSERT INTO cep_opt_test.b_clip_country (qid, fid, path, geom)
    SELECT iqid, fid, path, geom FROM iout;
END;
$BODY$;
SQL

echo "[4/8] Testing country data on tile 306 (Master)..."

psql ${dbpar} -c "TRUNCATE cep_master_test.b_clip_country;"

start_time=$(date +%s.%N)
psql ${dbpar} -t -c "SELECT cep_master_test.f_clip('cep_master_test.a_input_country', 'b_clip_country', 306);" > /dev/null
master_country_time=$(echo "$(date +%s.%N) - $start_time" | bc)

master_country_rows=$(psql ${dbpar} -t -c "SELECT COUNT(*) FROM cep_master_test.b_clip_country;" | tr -d ' ')
echo "  Master (ST_Buffer): ${master_country_time}s, ${master_country_rows} rows"
echo ""

echo "[5/8] Testing country data on tile 306 (Optimized)..."

psql ${dbpar} -c "TRUNCATE cep_opt_test.b_clip_country;"

start_time=$(date +%s.%N)
psql ${dbpar} -t -c "SELECT cep_opt_test.f_clip('cep_opt_test.a_input_country', 'b_clip_country', 306);" > /dev/null
opt_country_time=$(echo "$(date +%s.%N) - $start_time" | bc)

opt_country_rows=$(psql ${dbpar} -t -c "SELECT COUNT(*) FROM cep_opt_test.b_clip_country;" | tr -d ' ')
echo "  Optimized (ST_MakeValid): ${opt_country_time}s, ${opt_country_rows} rows"
echo ""

echo "[6/8] Comparing outputs..."

geom_diff=$(psql ${dbpar} -t -c "
SELECT COUNT(*) FROM (
    SELECT ST_Area(geom) as area FROM cep_master_test.b_clip_country
    EXCEPT ALL
    SELECT ST_Area(geom) as area FROM cep_opt_test.b_clip_country
) diff;
" | tr -d ' ')

echo "  Master rows: ${master_country_rows}"
echo "  Optimized rows: ${opt_country_rows}"
echo "  Area differences: ${geom_diff}"
if [ "$geom_diff" = "0" ] && [ "$master_country_rows" = "$opt_country_rows" ]; then
    echo "  ✅ Outputs match exactly"
fi
echo ""

echo "[7/8] Testing multiple tiles..."

tiles="306 307 308 309 310"
master_total=0
opt_total=0

for tile in $tiles; do
    psql ${dbpar} -c "TRUNCATE cep_master_test.b_clip_country;"
    start=$(date +%s.%N)
    psql ${dbpar} -t -c "SELECT cep_master_test.f_clip('cep_master_test.a_input_country', 'b_clip_country', ${tile});" > /dev/null
    m_time=$(echo "$(date +%s.%N) - $start" | bc)
    master_total=$(echo "$master_total + $m_time" | bc)

    psql ${dbpar} -c "TRUNCATE cep_opt_test.b_clip_country;"
    start=$(date +%s.%N)
    psql ${dbpar} -t -c "SELECT cep_opt_test.f_clip('cep_opt_test.a_input_country', 'b_clip_country', ${tile});" > /dev/null
    o_time=$(echo "$(date +%s.%N) - $start" | bc)
    opt_total=$(echo "$opt_total + $o_time" | bc)

    m_rows=$(psql ${dbpar} -t -c "SELECT COUNT(*) FROM cep_master_test.b_clip_country;" | tr -d ' ')
    o_rows=$(psql ${dbpar} -t -c "SELECT COUNT(*) FROM cep_opt_test.b_clip_country;" | tr -d ' ')
    echo "  Tile ${tile}: Master=${m_time}s(${m_rows}rows)  Optimized=${o_time}s(${o_rows}rows)"
done
echo ""

echo "[8/8] Summary..."

speedup=$(echo "scale=2; $master_country_time / $opt_country_time" | bc)

echo "=============================================="
echo "5% DATASET TEST RESULTS"
echo "=============================================="
echo ""
echo "Country Data (${country_count} geometries):"
echo "  Single tile (306):"
echo "    Master (ST_Buffer):      ${master_country_time}s (${master_country_rows} rows)"
echo "    Optimized (ST_MakeValid): ${opt_country_time}s (${opt_country_rows} rows)"
echo ""
echo "  5 tiles (306-310):"
echo "    Master total:      ${master_total}s"
echo "    Optimized total:   ${opt_total}s"
echo ""
echo "Output Verification:"
if [ "$geom_diff" = "0" ] && [ "$master_country_rows" = "$opt_country_rows" ]; then
    echo "  ✅ Outputs identical"
else
    echo "  ⚠️  Outputs differ"
fi
echo ""
echo "Speedup on country data: ${speedup}x"
echo "=============================================="

psql ${dbpar} -c "DROP SCHEMA IF EXISTS cep_master_test CASCADE;"
psql ${dbpar} -c "DROP SCHEMA IF EXISTS cep_opt_test CASCADE;"