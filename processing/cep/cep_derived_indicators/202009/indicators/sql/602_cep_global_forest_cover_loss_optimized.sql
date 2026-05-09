DROP TABLE IF EXISTS theme; CREATE TEMPORARY TABLE theme AS SELECT * FROM :v1.r_stats_cep_gfc_lossyear_over30;
DROP TABLE IF EXISTS country_index; CREATE TEMPORARY TABLE country_index AS SELECT country,is_marine,is_protected,cid,SUM(sqkm) sqkm FROM cep.index_country_cep_last GROUP BY country,is_marine,is_protected,cid;
DROP TABLE IF EXISTS ecoregion_index; CREATE TEMPORARY TABLE ecoregion_index AS SELECT ecoregion,is_marine,is_protected,cid,SUM(sqkm) sqkm FROM cep.index_ecoregion_cep_last GROUP BY ecoregion,is_marine,is_protected,cid;
DROP TABLE IF EXISTS pa_index; CREATE TEMPORARY TABLE pa_index AS SELECT pa,cid,marine,SUM(sqkm) sqkm FROM cep.index_pa_cep_last GROUP BY pa,cid,marine;
DROP TABLE IF EXISTS cep_theme;CREATE TEMPORARY TABLE cep_theme AS SELECT cid,cat,SUM(area_m2)/1000000 cat_sqkm FROM theme GROUP BY cid,cat ORDER BY cid,cat;

DROP TABLE IF EXISTS country_change_in_forest_cover_loss; CREATE TEMPORARY TABLE country_change_in_forest_cover_loss AS
WITH
base AS (SELECT country,cid,sqkm,is_protected FROM country_index WHERE is_marine IS FALSE),
computed AS (SELECT a.country,a.is_protected,b.cat,c.cat_sqkm FROM base a JOIN cep_theme b USING(cid) JOIN (SELECT cid,cat,SUM(cat_sqkm) cat_sqkm FROM cep_theme GROUP BY cid,cat) c USING(cid,cat)),
aggregated AS (
    SELECT country,
        SUM(sqkm) tot_sqkm,
        SUM(sqkm) FILTER (WHERE is_protected = TRUE) tot_prot_sqkm,
        SUM(cat_sqkm) FILTER (WHERE cat > 0) cat_sqkm,
        SUM(cat_sqkm) FILTER (WHERE cat > 0 AND is_protected = TRUE) cat_prot_sqkm
    FROM computed GROUP BY country
)
SELECT country country_id,cat_sqkm gfc_loss_km2,cat_prot_sqkm gfc_loss_prot_km2,cat_sqkm/tot_sqkm*100 gfc_loss_perc,cat_prot_sqkm/tot_sqkm*100 gfc_loss_prot_perc FROM aggregated;

DROP TABLE IF EXISTS ecoregion_change_in_forest_cover_loss; CREATE TEMPORARY TABLE ecoregion_change_in_forest_cover_loss AS
WITH
base AS (SELECT ecoregion,cid,sqkm,is_protected FROM ecoregion_index WHERE is_marine IS FALSE),
computed AS (SELECT a.ecoregion,a.is_protected,b.cat,c.cat_sqkm FROM base a JOIN cep_theme b USING(cid) JOIN (SELECT cid,cat,SUM(cat_sqkm) cat_sqkm FROM cep_theme GROUP BY cid,cat) c USING(cid,cat)),
aggregated AS (
    SELECT ecoregion,
        SUM(sqkm) tot_sqkm,
        SUM(sqkm) FILTER (WHERE is_protected = TRUE) tot_prot_sqkm,
        SUM(cat_sqkm) FILTER (WHERE cat > 0) cat_sqkm,
        SUM(cat_sqkm) FILTER (WHERE cat > 0 AND is_protected = TRUE) cat_prot_sqkm
    FROM computed GROUP BY ecoregion
)
SELECT ecoregion eco_id,cat_sqkm gfc_loss_km2,cat_prot_sqkm gfc_loss_prot_km2,cat_sqkm/tot_sqkm*100 gfc_loss_perc,cat_prot_sqkm/tot_sqkm*100 gfc_loss_prot_perc FROM aggregated;

DROP TABLE IF EXISTS protection_change_in_forest_cover_loss; CREATE TEMPORARY TABLE protection_change_in_forest_cover_loss AS
WITH
base AS (SELECT pa,cid,sqkm FROM pa_index WHERE marine IN (0,1)),
computed AS (SELECT a.pa,b.cat,c.cat_sqkm FROM base a JOIN cep_theme b USING(cid) JOIN (SELECT cid,cat,SUM(cat_sqkm) cat_sqkm FROM cep_theme GROUP BY cid,cat) c USING(cid,cat)),
aggregated AS (SELECT pa,SUM(sqkm) tot_sqkm,SUM(cat_sqkm) FILTER (WHERE cat > 0) cat_sqkm FROM computed GROUP BY pa)
SELECT pa wdpaid,cat_sqkm gfc_loss_km2,cat_sqkm/tot_sqkm*100 gfc_loss_perc FROM aggregated;

DROP TABLE IF EXISTS results_202009_cep_out.country_global_forest_cover_loss; CREATE TABLE results_202009_cep_out.country_global_forest_cover_loss AS SELECT * FROM country_change_in_forest_cover_loss;
DROP TABLE IF EXISTS results_202009_cep_out.ecoregion_global_forest_cover_loss; CREATE TABLE results_202009_cep_out.ecoregion_global_forest_cover_loss AS SELECT * FROM ecoregion_change_in_forest_cover_loss;
DROP TABLE IF EXISTS results_202009_cep_out.wdpa_global_forest_cover_loss; CREATE TABLE results_202009_cep_out.wdpa_global_forest_cover_loss AS SELECT * FROM protection_change_in_forest_cover_loss;
