DROP TABLE IF EXISTS theme; CREATE TEMPORARY TABLE theme AS SELECT * FROM :v1.r_stats_cep_gsw_transitions;
DROP TABLE IF EXISTS country_index; CREATE TEMPORARY TABLE country_index AS SELECT country,is_marine,is_protected,cid,SUM(sqkm) sqkm FROM cep.index_country_cep_last GROUP BY country,is_marine,is_protected,cid;
DROP TABLE IF EXISTS ecoregion_index; CREATE TEMPORARY TABLE ecoregion_index AS SELECT ecoregion,is_marine,is_protected,cid,SUM(sqkm) sqkm FROM cep.index_ecoregion_cep_last GROUP BY ecoregion,is_marine,is_protected,cid;
DROP TABLE IF EXISTS pa_index; CREATE TEMPORARY TABLE pa_index AS SELECT pa,cid,marine,SUM(sqkm) sqkm FROM cep.index_pa_cep_last GROUP BY pa,cid,marine;
DROP TABLE IF EXISTS cep_theme;CREATE TEMPORARY TABLE cep_theme AS SELECT cid,cat,SUM(area_m2)/1000000 cat_sqkm FROM theme GROUP BY cid,cat ORDER BY cid,cat;

DROP TABLE IF EXISTS country_gsw; CREATE TEMPORARY TABLE country_gsw AS
WITH base AS (
    SELECT country,is_protected,cid,sqkm FROM country_index WHERE is_marine IS FALSE
),
agg AS (
    SELECT b.country,b.is_protected,c.cat,SUM(b.sqkm) sqkm,SUM(c.cat_sqkm) cat_sqkm
    FROM base b JOIN cep_theme c USING(cid) GROUP BY b.country,b.is_protected,c.cat
)
SELECT country,
    MAX(sqkm) FILTER (WHERE TRUE) tot_sqkm,
    SUM(cat_sqkm) FILTER (WHERE cat IN (1,2,7)) perm2018,
    SUM(cat_sqkm) FILTER (WHERE cat IN (1,3,8)) perm1984,
    SUM(cat_sqkm) FILTER (WHERE cat IN (4,5,8)) seas2018,
    SUM(cat_sqkm) FILTER (WHERE cat IN (4,6,7)) seas1984,
    SUM(cat_sqkm) FILTER (WHERE cat IN (1,2,7) AND is_protected IS TRUE) perm2018_prot,
    SUM(cat_sqkm) FILTER (WHERE cat IN (1,3,8) AND is_protected IS TRUE) perm1984_prot,
    SUM(cat_sqkm) FILTER (WHERE cat IN (4,5,8) AND is_protected IS TRUE) seas2018_prot,
    SUM(cat_sqkm) FILTER (WHERE cat IN (4,6,7) AND is_protected IS TRUE) seas1984_prot
FROM agg GROUP BY country;

DROP TABLE IF EXISTS ecoregion_gsw; CREATE TEMPORARY TABLE ecoregion_gsw AS
WITH base AS (
    SELECT ecoregion,is_protected,cid,sqkm FROM ecoregion_index WHERE is_marine IS FALSE
),
agg AS (
    SELECT b.ecoregion,b.is_protected,c.cat,SUM(b.sqkm) sqkm,SUM(c.cat_sqkm) cat_sqkm
    FROM base b JOIN cep_theme c USING(cid) GROUP BY b.ecoregion,b.is_protected,c.cat
)
SELECT ecoregion,
    MAX(sqkm) FILTER (WHERE TRUE) tot_sqkm,
    SUM(cat_sqkm) FILTER (WHERE cat IN (1,2,7)) perm2018,
    SUM(cat_sqkm) FILTER (WHERE cat IN (1,3,8)) perm1984,
    SUM(cat_sqkm) FILTER (WHERE cat IN (4,5,8)) seas2018,
    SUM(cat_sqkm) FILTER (WHERE cat IN (4,6,7)) seas1984,
    SUM(cat_sqkm) FILTER (WHERE cat IN (1,2,7) AND is_protected IS TRUE) perm2018_prot,
    SUM(cat_sqkm) FILTER (WHERE cat IN (1,3,8) AND is_protected IS TRUE) perm1984_prot,
    SUM(cat_sqkm) FILTER (WHERE cat IN (4,5,8) AND is_protected IS TRUE) seas2018_prot,
    SUM(cat_sqkm) FILTER (WHERE cat IN (4,6,7) AND is_protected IS TRUE) seas1984_prot
FROM agg GROUP BY ecoregion;

DROP TABLE IF EXISTS pa_gsw; CREATE TEMPORARY TABLE pa_gsw AS
WITH base AS (
    SELECT pa,cid,sqkm FROM pa_index WHERE marine IN (0,1)
),
agg AS (
    SELECT b.pa,c.cat,SUM(b.sqkm) sqkm,SUM(c.cat_sqkm) cat_sqkm
    FROM base b JOIN cep_theme c USING(cid) GROUP BY b.pa,c.cat
)
SELECT pa,
    MAX(sqkm) FILTER (WHERE TRUE) tot_sqkm,
    SUM(cat_sqkm) FILTER (WHERE cat IN (1,2,7)) perm2018,
    SUM(cat_sqkm) FILTER (WHERE cat IN (1,3,8)) perm1984,
    SUM(cat_sqkm) FILTER (WHERE cat IN (4,5,8)) seas2018,
    SUM(cat_sqkm) FILTER (WHERE cat IN (4,6,7)) seas1984
FROM agg GROUP BY pa;

DROP TABLE IF EXISTS results_202009_cep_out.country_water_surface_inland; CREATE TABLE results_202009_cep_out.country_water_surface_inland AS
SELECT country country_id,
    perm2018 water_p_now_km2,perm1984 water_p_1985_km2,
    perm2018-perm1984 water_p_netchange_km2,((perm2018-perm1984)/perm1984)*100 water_p_netchange_perc,
    perm2018_prot water_p_prot_now_km2,perm1984_prot water_p_prot_1985_km2,
    perm2018_prot-perm1984_prot water_p_prot_netchange_km2,((perm2018_prot-perm1984_prot)/perm1984_prot)*100 water_p_prot_netchange_perc,
    seas2018 water_s_now_km2,seas1984 water_s_1985_km2,
    seas2018-seas1984 water_s_netchange_km2,((seas2018-seas1984)/seas1984)*100 water_s_netchange_perc,
    seas2018_prot water_s_prot_now_km2,seas1984_prot water_s_prot_1985_km2,
    seas2018_prot-seas1984_prot water_s_prot_netchange_km2,((seas2018_prot-seas1984_prot)/seas1984_prot)*100 water_s_prot_netchange_perc
FROM country_gsw;

DROP TABLE IF EXISTS results_202009_cep_out.ecoregion_water_surface_inland; CREATE TABLE results_202009_cep_out.ecoregion_water_surface_inland AS
SELECT ecoregion eco_id,
    perm2018 water_p_now_km2,perm1984 water_p_1985_km2,
    perm2018-perm1984 water_p_netchange_km2,((perm2018-perm1984)/perm1984)*100 water_p_netchange_perc,
    perm2018_prot water_p_prot_now_km2,perm1984_prot water_p_prot_1985_km2,
    perm2018_prot-perm1984_prot water_p_prot_netchange_km2,((perm2018_prot-perm1984_prot)/perm1984_prot)*100 water_p_prot_netchange_perc,
    seas2018 water_s_now_km2,seas1984 water_s_1985_km2,
    seas2018-seas1984 water_s_netchange_km2,((seas2018-seas1984)/seas1984)*100 water_s_netchange_perc,
    seas2018_prot water_s_prot_now_km2,seas1984_prot water_s_prot_1985_km2,
    seas2018_prot-seas1984_prot water_s_prot_netchange_km2,((seas2018_prot-seas1984_prot)/seas1984_prot)*100 water_s_prot_netchange_perc
FROM ecoregion_gsw WHERE ecoregion IN (SELECT ecoregion FROM ecoregion_index WHERE is_marine IS FALSE);

DROP TABLE IF EXISTS results_202009_cep_out.wdpa_water_surface_inland; CREATE TABLE results_202009_cep_out.wdpa_water_surface_inland AS
SELECT pa wdpaid,
    perm2018 water_p_now_km2,perm1984 water_p_1985_km2,
    perm2018-perm1984 water_p_netchange_km2,((perm2018-perm1984)/perm1984)*100 water_p_netchange_perc,
    seas2018 water_s_now_km2,seas1984 water_s_1985_km2,
    seas2018-seas1984 water_s_netchange_km2,((seas2018-seas1984)/seas1984)*100 water_s_netchange_perc
FROM pa_gsw;
