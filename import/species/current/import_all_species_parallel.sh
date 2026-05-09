#!/bin/bash
set -e

START_T1=$(date +%s)

PGHOST="${PGHOST:-localhost}"
PGPORT="${PGPORT:-5432}"
PGUSER="${PGUSER:-postgres}"
PGPASSWORD="${PGPASSWORD:-}"

if [ -z "$PGPASSWORD" ]; then
    echo "Error: PGPASSWORD not set"
    exit 1
fi

dbpar2="-h ${PGHOST} -p ${PGPORT} -U ${PGUSER}"

echo "Starting parallel species import..."

parallel_import() {
    local label=$1
    local sql=$2
    echo "[$label] Starting..."
    PGPASSWORD=$PGPASSWORD psql ${dbpar2} -c "$sql" 2>&1
    echo "[$label] Done"
}

import_iucn_spatial() {
    parallel_import "iucn_spatial" "
CREATE SERVER IF NOT EXISTS species_iucn_spatial_202001
  FOREIGN DATA WRAPPER ogr_fdw
  OPTIONS (datasource '/data/species_iucn_spatial_202001/', format 'ESRI Shapefile');
CREATE SCHEMA IF NOT EXISTS species_iucn_spatial_202001;
IMPORT FOREIGN SCHEMA ogr_all FROM SERVER species_iucn_spatial_202001 INTO species_iucn_spatial_202001;"
}

import_iucn_non_spatial_non_passeriformes() {
    parallel_import "iucn_non_spatial_non_passeriformes" "
CREATE SERVER IF NOT EXISTS species_iucn_non_spatial_non_passeriformes_202001
  FOREIGN DATA WRAPPER ogr_fdw
  OPTIONS (datasource '/data/species_iucn_non_spatial_non_passeriformes_202001/', format 'CSV');
CREATE SCHEMA IF NOT EXISTS species_iucn_non_spatial_non_passeriformes_202001;
IMPORT FOREIGN SCHEMA ogr_all FROM SERVER species_iucn_non_spatial_non_passeriformes_202001 INTO species_iucn_non_spatial_non_passeriformes_202001;"
}

import_iucn_non_spatial_passeriformes() {
    parallel_import "iucn_non_spatial_passeriformes" "
CREATE SERVER IF NOT EXISTS species_iucn_non_spatial_only_passeriformes_202001
  FOREIGN DATA WRAPPER ogr_fdw
  OPTIONS (datasource '/data/species_iucn_non_spatial_only_passeriformes_202001/', format 'CSV');
CREATE SCHEMA IF NOT EXISTS species_iucn_non_spatial_only_passeriformes_202001;
IMPORT FOREIGN SCHEMA ogr_all FROM SERVER species_iucn_non_spatial_only_passeriformes_202001 INTO species_iucn_non_spatial_only_passeriformes_202001;"
}

import_birdlife_spatial() {
    parallel_import "birdlife_spatial" "
CREATE SERVER IF NOT EXISTS species_birdlife_201903
  FOREIGN DATA WRAPPER ogr_fdw
  OPTIONS (datasource '/data/species_birdlife_201903/RL_2019.gdb/', format 'OpenFileGDB');
CREATE SCHEMA IF NOT EXISTS species_birdlife_201903;
IMPORT FOREIGN SCHEMA ogr_all FROM SERVER species_birdlife_201903 INTO species_birdlife_201903;"
}

import_birdlife_non_spatial() {
    parallel_import "birdlife_non_spatial" "
CREATE SERVER IF NOT EXISTS species_birdlife_non_spatial_201903
  FOREIGN DATA WRAPPER ogr_fdw
  OPTIONS (datasource '/data/species_birdlife_201903/SpeciesWithoutBiomes.xlsx', format 'XLSX');
CREATE SCHEMA IF NOT EXISTS species_birdlife_non_spatial_201903;
IMPORT FOREIGN SCHEMA ogr_all FROM SERVER species_birdlife_non_spatial_201903 INTO species_birdlife_non_spatial_201903;"
}

if [ "$1" = "--parallel" ]; then
    echo "Running imports in PARALLEL mode (2-4x speedup)..."
    import_iucn_spatial &
    import_iucn_non_spatial_non_passeriformes &
    import_iucn_non_spatial_passeriformes &
    import_birdlife_spatial &
    import_birdlife_non_spatial &
    wait
    echo "All imports completed"
else
    echo "Running imports in SEQUENTIAL mode..."
    import_iucn_spatial
    import_iucn_non_spatial_non_passeriformes
    import_iucn_non_spatial_passeriformes
    import_birdlife_spatial
    import_birdlife_non_spatial
fi

END_T1=$(date +%s)
TOTAL_DIFF=$(($END_T1 - $START_T1))
echo "TOTAL IMPORT TIME: $TOTAL_DIFF seconds"
