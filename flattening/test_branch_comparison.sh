#!/bin/bash
set -e

export PGPASSWORD="${PGPASSWORD:-testpass}"
export PGHOST="${PGHOST:-localhost}"
export PGPORT="${PGPORT:-5555}"
export PGUSER="${PGUSER:-testuser}"
export PGDATABASE="${PGDATABASE:-dopa_test}"

dbpar="-h ${PGHOST} -p ${PGPORT} -U ${PGUSER} -d ${PGDATABASE}"

echo "=============================================="
echo "Branch Comparison Test"
echo "=============================================="

MASTER_SCH="cep_master_test"
OPT_SCH="cep_opt_test"

echo "[0/7] Cleaning up..."
psql ${dbpar} -c "DROP SCHEMA IF EXISTS ${MASTER_SCH} CASCADE;"
psql ${dbpar} -c "DROP SCHEMA IF EXISTS ${OPT_SCH} CASCADE;"
psql ${dbpar} -c "DROP FUNCTION IF EXISTS f_clip_master(text,text,integer);"
psql ${dbpar} -c "DROP FUNCTION IF EXISTS f_clip_optimized(text,text,integer);"

echo "[1/7] Setting up test data..."
psql ${dbpar} << 'SQL'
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

echo "[2/7] Creating MASTER version of f_clip (ST_Buffer)..."
psql ${dbpar} << 'SQL'
CREATE OR REPLACE FUNCTION f_clip_master(
    itbl text,
    otbl text,
    iqid integer)
    RETURNS void
    LANGUAGE 'plpgsql'
AS $BODY$
DECLARE
    ttile GEOMETRY := (SELECT geom FROM cep_master_test.z_grid WHERE qid=iqid);
    rec record;
BEGIN
    DROP TABLE IF EXISTS iselect;
    EXECUTE FORMAT ('CREATE TEMPORARY TABLE iselect AS SELECT fid,ST_COLLECT(geom) geom FROM %s WHERE ST_INTERSECTS(geom,%L) GROUP BY fid ORDER BY fid;',itbl,ttile);
    CREATE INDEX ON iselect USING GIST(geom);
    DROP TABLE IF EXISTS iout;
    CREATE TEMPORARY TABLE iout (fid integer,path integer,geom geometry);
    IF ((SELECT count(fid) FROM iselect)=1 AND (SELECT ST_WITHIN(ttile,geom) FROM iselect) IS TRUE)
    THEN
        INSERT INTO iout SELECT fid,1 path,ttile geom FROM iselect;
    ELSE
        FOR rec IN SELECT fid,geom FROM iselect ORDER BY fid
        LOOP
        BEGIN
            INSERT INTO iout
            SELECT fid,UNNEST(path) path,geom FROM (SELECT fid,(ST_DUMP(ST_MULTI(geom))).* FROM (SELECT fid,ST_INTERSECTION(ttile,geom) geom FROM iselect WHERE fid=rec.fid) c) d;
        EXCEPTION
        WHEN OTHERS THEN
            INSERT INTO iout
            SELECT fid,UNNEST(path) path,geom FROM (SELECT fid,(ST_DUMP(ST_MULTI(geom))).* FROM (SELECT fid,ST_INTERSECTION(ttile,ST_Buffer(geom,0)) geom FROM iselect WHERE fid=rec.fid) c) d;
        END;
        END LOOP;
    END IF;
    EXECUTE FORMAT ('INSERT INTO %s(qid,fid,path,geom) SELECT %s,* FROM iout order by fid,path;',otbl,iqid);
END;
$BODY$;
SQL

echo "[3/7] Creating OPTIMIZED version of f_clip (ST_MakeValid)..."
psql ${dbpar} << 'SQL'
CREATE OR REPLACE FUNCTION f_clip_optimized(
    itbl text,
    otbl text,
    iqid integer)
    RETURNS void
    LANGUAGE 'plpgsql'
AS $BODY$
DECLARE
    ttile GEOMETRY := (SELECT geom FROM cep_opt_test.z_grid WHERE qid=iqid);
    rec record;
BEGIN
    DROP TABLE IF EXISTS iselect;
    EXECUTE FORMAT ('CREATE TEMPORARY TABLE iselect AS SELECT fid,ST_COLLECT(geom) geom FROM %s WHERE ST_INTERSECTS(geom,%L) GROUP BY fid ORDER BY fid;',itbl,ttile);
    CREATE INDEX ON iselect USING GIST(geom);
    DROP TABLE IF EXISTS iout;
    CREATE TEMPORARY TABLE iout (fid integer,path integer,geom geometry);
    IF ((SELECT count(fid) FROM iselect)=1 AND (SELECT ST_WITHIN(ttile,geom) FROM iselect) IS TRUE)
    THEN
        INSERT INTO iout SELECT fid,1 path,ttile geom FROM iselect;
    ELSE
        FOR rec IN SELECT fid,geom FROM iselect ORDER BY fid
        LOOP
        BEGIN
            INSERT INTO iout
            SELECT fid,UNNEST(path) path,geom FROM (SELECT fid,(ST_DUMP(ST_MULTI(geom))).* FROM (SELECT fid,ST_INTERSECTION(ttile,geom) geom FROM iselect WHERE fid=rec.fid) c) d;
        EXCEPTION
        WHEN OTHERS THEN
            INSERT INTO iout
            SELECT fid,UNNEST(path) path,geom FROM (SELECT fid,(ST_DUMP(ST_MULTI(geom))).* FROM (SELECT fid,ST_INTERSECTION(ttile,ST_MakeValid(geom)) geom FROM iselect WHERE fid=rec.fid) c) d;
        END;
        END LOOP;
    END IF;
    EXECUTE FORMAT ('INSERT INTO %s(qid,fid,path,geom) SELECT %s,* FROM iout order by fid,path;',otbl,iqid);
END;
$BODY$;
SQL

echo ""
echo "[4/7] Determining test tile..."
TEST_QID=$(psql ${dbpar} -t -c "
SELECT g.qid FROM cep_master_test.a_input_country a
JOIN cep_master_test.z_grid g ON ST_Intersects(a.geom, g.geom)
LIMIT 1;
" 2>&1 | tr -d ' ')
echo "     Using tile qid: ${TEST_QID}"

echo ""
echo "[5/7] Running MASTER version..."
MASTER_START=$(date +%s.%N)
psql ${dbpar} -c "SELECT f_clip_master('cep_master_test.a_input_country','cep_master_test.b_clip_country',${TEST_QID});"
MASTER_END=$(date +%s.%N)
MASTER_TIME=$(echo "$MASTER_END - $MASTER_START" | bc 2>/dev/null || echo "$MASTER_START $MASTER_END" | awk '{printf "%.3f", $1-$2}')
master_count=$(psql ${dbpar} -t -c "SELECT COUNT(*) FROM cep_master_test.b_clip_country WHERE qid=${TEST_QID};")
echo "     Master: ${master_count} rows in ${MASTER_TIME}s"

echo ""
echo "[6/7] Running OPTIMIZED version..."
OPT_START=$(date +%s.%N)
psql ${dbpar} -c "SELECT f_clip_optimized('cep_opt_test.a_input_country','cep_opt_test.b_clip_country',${TEST_QID});"
OPT_END=$(date +%s.%N)
OPT_TIME=$(echo "$OPT_END - $OPT_START" | bc 2>/dev/null || echo "$OPT_START $OPT_END" | awk '{printf "%.3f", $1-$2}')
opt_count=$(psql ${dbpar} -t -c "SELECT COUNT(*) FROM cep_opt_test.b_clip_country WHERE qid=${TEST_QID};")
echo "     Optimized: ${opt_count} rows in ${OPT_TIME}s"

echo ""
echo "[7/7] Comparing..."
comparison=$(psql ${dbpar} -t -c "
WITH master_geoms AS (
    SELECT fid, path, ST_AsText(geom) as wkt FROM cep_master_test.b_clip_country WHERE qid=${TEST_QID} ORDER BY fid, path
),
opt_geoms AS (
    SELECT fid, path, ST_AsText(geom) as wkt FROM cep_opt_test.b_clip_country WHERE qid=${TEST_QID} ORDER BY fid, path
),
diff AS (
    SELECT
        COALESCE(m.fid, o.fid) as fid,
        CASE WHEN m.wkt IS NULL THEN 'missing in master' WHEN o.wkt IS NULL THEN 'missing in opt' ELSE 'different' END as reason
    FROM master_geoms m FULL OUTER JOIN opt_geoms o USING(fid, path)
    WHERE m.wkt IS DISTINCT FROM o.wkt
)
SELECT COUNT(*) FROM diff;
" 2>&1 | tr -d '[:space:]')

if [ "${comparison}" -gt 0 ] || [ "${master_count}" != "${opt_count}" ]; then
    echo "⚠️  ROW COUNT MISMATCH: master=${master_count}, opt=${opt_count}"
else
    echo "✅ Row counts match: ${master_count}"
fi

echo "Geometry differences: ${comparison}"

if [ "${comparison}" -gt 0 ]; then
    echo "⚠️  GEOMETRY DIFFERENCES FOUND"
else
    echo "✅ All geometries match exactly"
fi

echo ""
echo "SUMMARY:"
echo "  Master (ST_Buffer):     ${master_count} rows in ${MASTER_TIME}s"
echo "  Optimized (ST_MakeValid): ${opt_count} rows in ${OPT_TIME}s"

echo ""
echo "[7/7] Cleanup..."
psql ${dbpar} -c "DROP SCHEMA IF EXISTS ${MASTER_SCH} CASCADE;"
psql ${dbpar} -c "DROP SCHEMA IF EXISTS ${OPT_SCH} CASCADE;"
psql ${dbpar} -c "DROP FUNCTION IF EXISTS f_clip_master(text,text,integer);"
psql ${dbpar} -c "DROP FUNCTION IF EXISTS f_clip_optimized(text,text,integer);"

echo ""
echo "=============================================="
echo "COMPARISON TEST COMPLETE"
echo "=============================================="