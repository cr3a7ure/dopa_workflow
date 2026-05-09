DROP TABLE IF EXISTS country_stats; CREATE TEMPORARY TABLE country_stats AS
SELECT country,
    SUM(sqkm) FILTER (WHERE TRUE) country_tot_sqkm,
    SUM(sqkm) FILTER (WHERE is_marine IS FALSE) country_land_sqkm,
    SUM(sqkm) FILTER (WHERE is_marine IS TRUE) country_marine_sqkm,
    SUM(sqkm) FILTER (WHERE is_protected IS TRUE) country_prot_sqkm,
    SUM(sqkm) FILTER (WHERE is_marine IS FALSE AND is_protected IS TRUE) country_land_prot_sqkm,
    SUM(sqkm) FILTER (WHERE is_marine IS TRUE AND is_protected IS TRUE) country_marine_prot_sqkm
FROM cep.index_country_cep_last GROUP BY country;

DROP TABLE IF EXISTS ecoregion_stats; CREATE TEMPORARY TABLE ecoregion_stats AS
SELECT ecoregion,
    SUM(sqkm) ecoregion_tot_sqkm,
    SUM(sqkm) FILTER (WHERE is_protected IS TRUE) ecoregion_prot_sqkm
FROM cep.index_ecoregion_cep_last GROUP BY ecoregion;

DROP TABLE IF EXISTS country_ecoregion_stats; CREATE TEMPORARY TABLE country_ecoregion_stats AS
WITH celmp AS (
    SELECT country,ecoregion,is_protected,SUM(sqkm) sqkm 
    FROM cep.index_country_cep_last a NATURAL JOIN cep.index_ecoregion_cep_last b
    GROUP BY country,ecoregion,is_protected
)
SELECT country,ecoregion,
    SUM(sqkm) country_eco_sqkm,
    SUM(sqkm) FILTER (WHERE is_protected IS TRUE) country_eco_prot_sqkm
FROM celmp GROUP BY country,ecoregion;

DROP TABLE IF EXISTS combined_stats; CREATE TEMPORARY TABLE combined_stats AS
SELECT a.*,b.country_eco_sqkm,b.country_eco_prot_sqkm,
    c.ecoregion_tot_sqkm,c.ecoregion_prot_sqkm
FROM country_stats a
LEFT JOIN country_ecoregion_stats b USING(country)
LEFT JOIN ecoregion_stats c USING(ecoregion);

DROP TABLE IF EXISTS output_country; CREATE TEMPORARY TABLE output_country AS
SELECT a.country country_id,a.country_name,a.iso3 country_iso3,a.iso2 country_iso2,a.un_m49 country_un_m49,a.status,
    country_tot_sqkm area_tot_km2,country_prot_sqkm area_prot_km2,ROUND((country_prot_sqkm/country_tot_sqkm*100)::numeric,3) area_prot_perc,
    country_land_sqkm area_terr_km2,ROUND((country_land_sqkm/country_tot_sqkm*100)::numeric,3) area_terr_perc,
    country_land_prot_sqkm area_prot_terr_km2,ROUND((country_land_prot_sqkm/country_land_sqkm*100)::numeric,3) area_prot_terr_perc,
    country_marine_sqkm area_mar_km2,ROUND((country_marine_sqkm/country_tot_sqkm*100)::numeric,3) area_mar_perc,
    country_marine_prot_sqkm area_prot_mar_km2,ROUND((country_marine_prot_sqkm/country_marine_sqkm*100)::numeric,3) area_prot_mar_perc
FROM cep.atts_country_last a JOIN combined_stats b USING(country);

DROP TABLE IF EXISTS output_ecoregion_in_country; CREATE TEMPORARY TABLE output_ecoregion_in_country AS
SELECT a.country country_id,a.country_name,a.iso3,a.iso2,a.un_m49,a.status,
    b.country_tot_sqkm,b.country_prot_sqkm,b.country_land_sqkm,b.country_land_prot_sqkm,
    b.country_marine_sqkm,b.country_marine_prot_sqkm,
    c.ecoregion_name ecoregion,c.ecoregion eco_id,c.source,c.is_marine,
    b.ecoregion_tot_sqkm,b.ecoregion_prot_sqkm,
    a.country||'_'||c.ecoregion country_eco_id,
    b.country_eco_sqkm,b.country_eco_prot_sqkm,
    ROUND((b.country_eco_prot_sqkm/b.country_eco_sqkm*100)::numeric,3) country_eco_prot_perc_country_eco,
    ROUND((b.country_eco_sqkm/b.ecoregion_tot_sqkm*100)::numeric,3) country_eco_perc_ecoregion_tot,
    ROUND((b.country_eco_prot_sqkm/b.ecoregion_tot_sqkm*100)::numeric,3) country_eco_prot_perc_ecoregion_tot,
    ROUND((b.country_eco_prot_sqkm/b.ecoregion_prot_sqkm*100)::numeric,3) country_eco_prot_perc_ecoregion_prot,
    ROUND((b.country_eco_sqkm/b.country_tot_sqkm*100)::numeric,3) country_eco_perc_country_tot,
    ROUND((b.country_eco_prot_sqkm/b.country_tot_sqkm*100)::numeric,3) country_eco_prot_perc_country_tot,
    ROUND((b.country_eco_prot_sqkm/b.country_prot_sqkm*100)::numeric,3) country_eco_prot_perc_country_prot,
    ROUND((b.country_eco_sqkm/b.country_land_sqkm*100)::numeric,3) country_eco_perc_country_land,
    ROUND((b.country_eco_prot_sqkm/b.country_land_sqkm*100)::numeric,3) country_eco_prot_perc_country_land,
    ROUND((b.country_eco_prot_sqkm/b.country_land_prot_sqkm*100)::numeric,3) country_eco_prot_perc_country_land_prot,
    ROUND((b.country_eco_sqkm/b.country_marine_sqkm*100)::numeric,3) country_eco_perc_country_marine,
    ROUND((b.country_eco_prot_sqkm/b.country_marine_sqkm*100)::numeric,3) country_eco_prot_perc_country_marine,
    ROUND((b.country_eco_prot_sqkm/b.country_marine_prot_sqkm*100)::numeric,3) country_eco_prot_perc_country_marine_prot
FROM cep.atts_country_last a
LEFT JOIN combined_stats b USING(country)
LEFT JOIN cep.atts_ecoregion_last c USING(ecoregion);

DROP TABLE IF EXISTS output_ecoregion; CREATE TEMPORARY TABLE output_ecoregion AS
SELECT a.ecoregion eco_id,a.ecoregion_name eco_name,a.second_level_code biome_id,a.second_level biome_name,a.third_level_code realm_id,a.third_level realm_name,a.source,a.is_marine,
    ecoregion_tot_sqkm area_tot_km2,ecoregion_prot_sqkm area_prot_km2,ROUND((ecoregion_prot_sqkm/ecoregion_tot_sqkm*100)::numeric,3) area_prot_perc
FROM cep.atts_ecoregion_last a JOIN combined_stats b USING(ecoregion);

DROP TABLE IF EXISTS results_202009_cep_out.country_conservation_coverage CASCADE;CREATE TABLE results_202009_cep_out.country_conservation_coverage AS SELECT * FROM output_country ORDER BY country_id;
DROP TABLE IF EXISTS results_202009_cep_out.country_conservation_coverage_ecoregions_stats CASCADE;CREATE TABLE results_202009_cep_out.country_conservation_coverage_ecoregions_stats AS SELECT * FROM output_ecoregion_in_country ORDER BY country_id,eco_id;
DROP TABLE IF EXISTS results_202009_cep_out.ecoregion_conservation_coverage CASCADE;CREATE TABLE results_202009_cep_out.ecoregion_conservation_coverage AS SELECT * FROM output_ecoregion ORDER BY eco_id;
DROP TABLE IF EXISTS results_202009_cep_out.wdpa_conservation_coverage CASCADE;CREATE TABLE results_202009_cep_out.wdpa_conservation_coverage AS SELECT pa wdpaid,pa_name,desig_eng,iucn_cat,marine,is_n2k,iso3,type,area_geo FROM cep.atts_pa_last ORDER BY wdpaid;
