DROP TABLE IF EXISTS tfilter; CREATE TEMPORARY TABLE tfilter AS SELECT DISTINCT qid FROM cep.cep_last;
DROP TABLE IF EXISTS theme; CREATE TEMPORARY TABLE theme AS SELECT * FROM results_202009_cep_in.cid_area_cep202009_ghs_pop_9as_2015 NATURAL JOIN tfilter;
DROP TABLE IF EXISTS pa_index; CREATE TEMPORARY TABLE pa_index AS SELECT * FROM cep.index_pa_cep_last NATURAL JOIN tfilter;

DROP TABLE IF EXISTS area_pas; CREATE TEMPORARY TABLE area_pas AS
SELECT pa wdpaid,pa_name,iso3,marine,SUM(area_m2)/1000000 pa_tot_area_km2
FROM pa_index NATURAL JOIN theme GROUP BY pa,pa_name,iso3,marine;

DROP TABLE IF EXISTS combined_density; CREATE TEMPORARY TABLE combined_density AS
WITH
first AS (
    SELECT wdpaid, pa_pressure_population_first_epoch_sum, pa_tot_area_km2,
        ROUND(pa_pressure_population_first_epoch_sum::numeric/NULLIF(pa_tot_area_km2::numeric,0),2) pa_pressure_population_density_first_epoch
    FROM results_202009_cep_out.wdpa_pressure_population_first_epoch JOIN area_pas USING(wdpaid)
),
last AS (
    SELECT wdpaid, pa_pressure_population_last_epoch_sum, pa_tot_area_km2,
        ROUND(pa_pressure_population_last_epoch_sum::numeric/NULLIF(pa_tot_area_km2::numeric,0),2) pa_pressure_population_density_last_epoch
    FROM results_202009_cep_out.wdpa_pressure_population_last_epoch JOIN area_pas USING(wdpaid)
)
SELECT a.wdpaid,
    a.pa_pressure_population_last_epoch_sum,
    a.pa_pressure_population_density_last_epoch,
    a.pa_pressure_population_density_last_epoch - b.pa_pressure_population_density_first_epoch pa_pressure_population_density_change,
    CASE WHEN b.pa_pressure_population_first_epoch_sum > 0 
        THEN ((a.pa_pressure_population_last_epoch_sum - b.pa_pressure_population_first_epoch_sum) / b.pa_pressure_population_first_epoch_sum * 100)
        ELSE NULL END pa_pressure_population_change_perc
FROM last a LEFT JOIN first b USING(wdpaid);

DROP TABLE IF EXISTS results_202009_cep_out.wdpa_pressure_population_pa; 
CREATE TABLE results_202009_cep_out.wdpa_pressure_population_pa AS
SELECT wdpaid,pa_pressure_population_last_epoch_sum,pa_pressure_population_density_last_epoch,pa_pressure_population_density_change,pa_pressure_population_change_perc FROM combined_density ORDER BY wdpaid;
