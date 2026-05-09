DROP TABLE IF EXISTS theme; CREATE TEMPORARY TABLE theme AS SELECT * FROM :v1.:v2;
DROP TABLE IF EXISTS grid_index; CREATE TEMPORARY TABLE grid_index AS SELECT qid,eid FROM cep.grid_vector ORDER BY qid,eid;
DROP TABLE IF EXISTS area_index; CREATE TEMPORARY TABLE area_index AS SELECT eid,cid,area_m2 FROM :v1.cid_area_by_tile ORDER BY eid,cid;

CREATE INDEX IF NOT EXISTS idx_theme_eid_cid ON theme(eid,cid);
CREATE INDEX IF NOT EXISTS idx_area_index_eid_cid ON area_index(eid,cid);
CREATE INDEX IF NOT EXISTS idx_grid_index_qid ON grid_index(qid);

DROP TABLE IF EXISTS country_land_optimized; CREATE TEMPORARY TABLE country_land_optimized AS
WITH
base AS (
    SELECT DISTINCT country,country_name,iso3,eid,cid,is_protected
    FROM cep.index_country_cep_last 
    JOIN grid_index USING (qid)
    WHERE is_marine = FALSE
),
computed AS (
    SELECT b.country,b.is_protected,b.eid,b.cid,t.min,t.max,t.mean,t.sum,a.area_m2
    FROM base b
    JOIN theme t ON b.eid = t.eid AND b.cid = t.cid
    JOIN area_index a ON b.eid = a.eid AND b.cid = a.cid
),
aggregated AS (
    SELECT country,is_protected,MIN(min),MAX(max),SUM(mean*area_m2)/SUM(area_m2),SUM(sum)
    FROM computed GROUP BY country, is_protected
)
SELECT 
    country,
    MAX(min) FILTER (WHERE is_protected IS NULL) AS min_total,
    MAX(max) FILTER (WHERE is_protected IS NULL) AS max_total,
    MAX(mean) FILTER (WHERE is_protected IS NULL) AS mean_total,
    MAX(sum) FILTER (WHERE is_protected IS NULL) AS sum_total,
    MAX(min) FILTER (WHERE is_protected = TRUE) AS min_prot,
    MAX(max) FILTER (WHERE is_protected = TRUE) AS max_prot,
    MAX(mean) FILTER (WHERE is_protected = TRUE) AS mean_prot,
    MAX(sum) FILTER (WHERE is_protected = TRUE) AS sum_prot,
    MAX(min) FILTER (WHERE is_protected = FALSE) AS min_unprot,
    MAX(max) FILTER (WHERE is_protected = FALSE) AS max_unprot,
    MAX(mean) FILTER (WHERE is_protected = FALSE) AS mean_unprot,
    MAX(sum) FILTER (WHERE is_protected = FALSE) AS sum_unprot
FROM aggregated GROUP BY country ORDER BY country;

DROP TABLE IF EXISTS eco_land_optimized; CREATE TEMPORARY TABLE eco_land_optimized AS
WITH
base AS (
    SELECT DISTINCT ecoregion,ecoregion_name,eid,cid,is_protected
    FROM cep.index_ecoregion_cep_last 
    JOIN grid_index USING (qid)
    WHERE is_marine = FALSE
),
computed AS (
    SELECT b.ecoregion,b.is_protected,b.eid,b.cid,t.min,t.max,t.mean,t.sum,a.area_m2
    FROM base b
    JOIN theme t ON b.eid = t.eid AND b.cid = t.cid
    JOIN area_index a ON b.eid = a.eid AND b.cid = a.cid
),
aggregated AS (
    SELECT ecoregion,is_protected,MIN(min),MAX(max),SUM(mean*area_m2)/SUM(area_m2),SUM(sum)
    FROM computed GROUP BY ecoregion, is_protected
)
SELECT 
    ecoregion,
    MAX(min) FILTER (WHERE is_protected IS NULL) AS min_total,
    MAX(max) FILTER (WHERE is_protected IS NULL) AS max_total,
    MAX(mean) FILTER (WHERE is_protected IS NULL) AS mean_total,
    MAX(sum) FILTER (WHERE is_protected IS NULL) AS sum_total,
    MAX(min) FILTER (WHERE is_protected = TRUE) AS min_prot,
    MAX(max) FILTER (WHERE is_protected = TRUE) AS max_prot,
    MAX(mean) FILTER (WHERE is_protected = TRUE) AS mean_prot,
    MAX(sum) FILTER (WHERE is_protected = TRUE) AS sum_prot,
    MAX(min) FILTER (WHERE is_protected = FALSE) AS min_unprot,
    MAX(max) FILTER (WHERE is_protected = FALSE) AS max_unprot,
    MAX(mean) FILTER (WHERE is_protected = FALSE) AS mean_unprot,
    MAX(sum) FILTER (WHERE is_protected = FALSE) AS sum_unprot
FROM aggregated GROUP BY ecoregion ORDER BY ecoregion;

DROP TABLE IF EXISTS pa_land_optimized; CREATE TEMPORARY TABLE pa_land_optimized AS
WITH
base AS (
    SELECT DISTINCT pa,pa_name,iso3,eid,cid
    FROM cep.index_pa_cep_last 
    JOIN grid_index USING (qid)
    WHERE marine IN (0,1)
),
computed AS (
    SELECT b.pa,b.eid,b.cid,t.min,t.max,t.mean,t.sum,a.area_m2
    FROM base b
    JOIN theme t ON b.eid = t.eid AND b.cid = t.cid
    JOIN area_index a ON b.eid = a.eid AND b.cid = a.cid
)
SELECT pa,MIN(min),MAX(max),SUM(mean*area_m2)/SUM(area_m2),SUM(sum)
FROM computed GROUP BY pa ORDER BY pa;

DROP TABLE IF EXISTS results_202009_cep_out.country_carbon_above_ground;
CREATE TABLE results_202009_cep_out.country_carbon_above_ground AS
SELECT
    country country_id,
    min_total*100 agb_min_c_mg_total,max_total*100 agb_max_c_mg_total,mean_total*100 agb_mean_c_mg_total,sum_total/1000000000 agb_tot_c_pg_total,
    min_prot*100 agb_min_c_mg_prot,max_prot*100 agb_max_c_mg_prot,mean_prot*100 agb_mean_c_mg_prot,sum_prot/1000000000 agb_tot_c_pg_prot,
    min_unprot*100 agb_min_c_mg_unprot,max_unprot*100 agb_max_c_mg_unprot,mean_unprot*100 agb_mean_c_mg_unprot,sum_unprot/1000000000 agb_tot_c_pg_unprot
FROM country_land_optimized;

DROP TABLE IF EXISTS results_202009_cep_out.ecoregion_carbon_above_ground;
CREATE TABLE results_202009_cep_out.ecoregion_carbon_above_ground AS
SELECT
    ecoregion eco_id,
    min_total*100 agb_min_c_mg_total,max_total*100 agb_max_c_mg_total,mean_total*100 agb_mean_c_mg_total,sum_total/1000000000 agb_tot_c_pg_total,
    min_prot*100 agb_min_c_mg_prot,max_prot*100 agb_max_c_mg_prot,mean_prot*100 agb_mean_c_mg_prot,sum_prot/1000000000 agb_tot_c_pg_prot,
    min_unprot*100 agb_min_c_mg_unprot,max_unprot*100 agb_max_c_mg_unprot,mean_unprot*100 agb_mean_c_mg_unprot,sum_unprot/1000000000 agb_tot_c_pg_unprot
FROM eco_land_optimized;

DROP TABLE IF EXISTS results_202009_cep_out.wdpa_carbon_above_ground;
CREATE TABLE results_202009_cep_out.wdpa_carbon_above_ground AS
SELECT pa wdpaid,min*100 agb_min_c_mg,max*100 agb_max_c_mg,mean*100 agb_mean_c_mg,sum agb_tot_c_mg FROM pa_land_optimized;
