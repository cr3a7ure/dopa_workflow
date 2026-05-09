CREATE OR REPLACE FUNCTION fix_invalid_geometries(input_schema text, input_table text, geom_column text)
RETURNS void AS $$
DECLARE
    sql text;
    fixed_count integer;
BEGIN
    sql := format('
        UPDATE %I.%I 
        SET %I = ST_MakeValid(%I)
        WHERE NOT ST_IsValid(%I)',
        input_schema, input_table, geom_column, geom_column, geom_column);
    EXECUTE sql;
    GET DIAGNOSTICS fixed_count = ROW_COUNT;
    RAISE NOTICE 'Fixed % invalid geometries in %.%', fixed_count, input_schema, input_table;
END;
$$ LANGUAGE plpgsql PARALLEL SAFE;

CREATE OR REPLACE FUNCTION delete_with_indexed_list(
    target_schema text,
    target_table text,
    target_column text,
    allowed_values integer[]
)
RETURNS void AS $$
BEGIN
    CREATE TEMPORARY TABLE allowed_ids AS
    SELECT unnest(allowed_values) AS id;
    CREATE INDEX ON allowed_ids(id);

    EXECUTE format(
        'DELETE FROM %I.%I t WHERE NOT EXISTS (SELECT 1 FROM allowed_ids a WHERE a.id = t.%I)',
        target_schema, target_table, target_column
    );

    DROP TABLE IF EXISTS allowed_ids;
END;
$$ LANGUAGE plpgsql PARALLEL SAFE;

SET max_parallel_workers = 8;
SET parallel_tuple_cost = 0.01;
SET parallel_setup_cost = 100;

CREATE OR REPLACE FUNCTION batch_validate_geometries(input_schema text, input_table text)
RETURNS TABLE(geom geometry, valid boolean, reason text, location geometry) AS $$
BEGIN
    RETURN QUERY
    SELECT geom, valid, reason, location
    FROM (
        SELECT (ST_IsValidDetail(geom)).*
        FROM input_schema.input_table
        WHERE NOT ST_IsValid(geom)
    ) sub;
END;
$$ LANGUAGE plpgsql PARALLEL SAFE;

CREATE OR REPLACE FUNCTION pre_aggregate_geometries(input_schema text, input_table text, fid_column text)
RETURNS void AS $$
BEGIN
    EXECUTE format('
        CREATE TEMPORARY TABLE pre_agged AS
        SELECT %I, ST_Collect(geom) geom
        FROM %I.%I
        GROUP BY %I',
        fid_column, input_schema, input_table, fid_column);
END;
$$ LANGUAGE plpgsql PARALLEL SAFE;

CREATE OR REPLACE FUNCTION create_preprocessing_indexes(target_schema text, target_table text)
RETURNS void AS $$
BEGIN
    EXECUTE format('CREATE INDEX IF NOT EXISTS idx_%I_%I_qid ON %I.%I(qid)', 
        target_schema, target_table, target_schema, target_table);
    EXECUTE format('CREATE INDEX IF NOT EXISTS idx_%I_%I_geom ON %I.%I USING GIST(geom)', 
        target_schema, target_table, target_schema, target_table);
    EXECUTE format('CREATE INDEX IF NOT EXISTS idx_%I_%I_fid ON %I.%I(fid)', 
        target_schema, target_table, target_schema, target_table);
END;
$$ LANGUAGE plpgsql PARALLEL SAFE;
