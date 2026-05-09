\set vinput 'results_':v1'_cep_in'
DROP TABLE IF EXISTS theme; CREATE TEMPORARY TABLE theme AS SELECT * FROM :vinput.:v2;
DROP TABLE IF EXISTS grid_index; CREATE TEMPORARY TABLE grid_index AS SELECT qid,eid FROM cep.grid_vector ORDER BY qid,eid;
DROP TABLE IF EXISTS country_index; CREATE TEMPORARY TABLE country_index AS SELECT * FROM cep.index_country_cep_last JOIN grid_index USING (qid);
DROP TABLE IF EXISTS ecoregion_index; CREATE TEMPORARY TABLE ecoregion_index AS SELECT * FROM cep.index_ecoregion_cep_last JOIN grid_index USING (qid);
DROP TABLE IF EXISTS pa_index; CREATE TEMPORARY TABLE pa_index AS SELECT * FROM cep.index_pa_cep_last JOIN grid_index USING (qid);

DROP TABLE IF EXISTS country_indicator; CREATE TEMPORARY TABLE country_indicator AS
WITH
base AS (SELECT country,qid,cid,sqkm,is_protected FROM country_index WHERE is_marine = FALSE),
theme_join AS (SELECT a.country,a.sqkm,a.is_protected,b.mean FROM base a JOIN theme b USING(qid,cid)),
aggregated AS (
    SELECT country,
        SUM(sqkm) country_land_sqkm,
        SUM(sqkm*mean/100) theme_land_sqkm,
        SUM(sqkm) FILTER (WHERE is_protected = TRUE) country_land_prot_sqkm,
        SUM(sqkm*mean/100) FILTER (WHERE is_protected = TRUE) theme_land_prot_sqkm
    FROM theme_join GROUP BY country
)
SELECT country,theme_land_sqkm,(theme_land_sqkm/country_land_sqkm*100) theme_land_perc_country_land,theme_land_prot_sqkm,(theme_land_prot_sqkm/country_land_sqkm*100) theme_land_prot_perc_country_land,(theme_land_prot_sqkm/country_land_prot_sqkm*100) theme_land_prot_perc_country_land_prot,(theme_land_prot_sqkm/NULLIF(theme_land_sqkm,0)*100) theme_land_prot_perc_theme_land FROM aggregated;

DROP TABLE IF EXISTS ecoregion_indicator; CREATE TEMPORARY TABLE ecoregion_indicator AS
WITH
base AS (SELECT ecoregion,qid,cid,sqkm,is_protected FROM ecoregion_index WHERE is_marine IS FALSE),
theme_join AS (SELECT a.ecoregion,a.sqkm,a.is_protected,b.mean FROM base a JOIN theme b USING(qid,cid)),
aggregated AS (
    SELECT ecoregion,
        SUM(sqkm) ecoregion_land_sqkm,
        SUM(sqkm*mean/100) theme_land_sqkm,
        SUM(sqkm) FILTER (WHERE is_protected = TRUE) ecoregion_land_prot_sqkm,
        SUM(sqkm*mean/100) FILTER (WHERE is_protected = TRUE) theme_land_prot_sqkm
    FROM theme_join GROUP BY ecoregion
)
SELECT ecoregion,theme_land_sqkm,(theme_land_sqkm/ecoregion_land_sqkm*100) theme_land_perc_ecoregion_land,theme_land_prot_sqkm,(theme_land_prot_sqkm/ecoregion_land_sqkm*100) theme_land_prot_perc_ecoregion_land,(theme_land_prot_sqkm/ecoregion_land_prot_sqkm*100) theme_land_prot_perc_ecoregion_land_prot,(theme_land_prot_sqkm/NULLIF(theme_land_sqkm,0)*100) theme_land_prot_perc_theme_land FROM aggregated;

DROP TABLE IF EXISTS pa_land; CREATE TEMPORARY TABLE pa_land AS
WITH
base AS (SELECT pa,qid,cid,sqkm FROM pa_index WHERE marine IN (0,1)),
theme_join AS (SELECT a.pa,a.sqkm,b.mean FROM base a JOIN theme b USING(qid,cid)),
aggregated AS (SELECT pa,SUM(sqkm) pa_land_sqkm,SUM(sqkm*mean/100) theme_land_sqkm FROM theme_join GROUP BY pa)
SELECT pa,theme_land_sqkm,(theme_land_sqkm/pa_land_sqkm*100) theme_land_perc_pa_land FROM aggregated;

DROP TABLE IF EXISTS results_202009_cep_out.country_global_forest_cover_treecover; CREATE TABLE results_202009_cep_out.country_global_forest_cover_treecover AS SELECT country country_id,theme_land_sqkm gfc_treecover_land_sqkm,theme_land_perc_country_land gfc_treecover_land_perc_country_land,theme_land_prot_sqkm gfc_treecover_land_prot_sqkm,theme_land_prot_perc_country_land gfc_treecover_land_prot_perc_country_land,theme_land_prot_perc_country_land_prot gfc_treecover_land_prot_perc_country_land_prot,theme_land_prot_perc_theme_land gfc_treecover_land_prot_perc_gfc_treecover_land FROM country_indicator;

DROP TABLE IF EXISTS results_202009_cep_out.ecoregion_global_forest_cover_treecover; CREATE TABLE results_202009_cep_out.ecoregion_global_forest_cover_treecover AS SELECT ecoregion eco_id,theme_land_sqkm gfc_treecover_land_sqkm,theme_land_perc_ecoregion_land gfc_treecover_land_perc_ecoregion_land,theme_land_prot_sqkm gfc_treecover_land_prot_sqkm,theme_land_prot_perc_ecoregion_land gfc_treecover_land_prot_perc_ecoregion_land,theme_land_prot_perc_ecoregion_land_prot gfc_treecover_land_prot_perc_ecoregion_land_prot,theme_land_prot_perc_theme_land gfc_treecover_land_prot_perc_gfc_treecover_land FROM ecoregion_indicator;

DROP TABLE IF EXISTS results_202009_cep_out.wdpa_global_forest_cover_treecover; CREATE TABLE results_202009_cep_out.wdpa_global_forest_cover_treecover AS SELECT pa wdpaid,theme_land_sqkm gfc_treecover_land_sqkm,theme_land_perc_pa_land gfc_treecover_land_perc_pa_land FROM pa_land;
