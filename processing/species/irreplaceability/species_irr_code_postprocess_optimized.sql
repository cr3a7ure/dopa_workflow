DROP TABLE IF EXISTS species_irreplaceability.output_species_protection_combined;
CREATE TABLE species_irreplaceability.output_species_protection_combined AS
WITH get_species_areas AS (
    SELECT unique_id, qid, 
        CASE WHEN wdpa[1] = 0 THEN 0 ELSE 1 END AS protected, 
        country, ecoregion, UNNEST(mammals) AS id_no, area_km2 
    FROM species_irreplaceability.species_cep_intersection
), aggregated AS (
    SELECT 
        id_no, ecoregion, country, protected,
        SUM(area_km2) AS area_km2
    FROM get_species_areas 
    GROUP BY id_no, ecoregion, country, protected
), combined AS (
    SELECT 
        id_no, ecoregion, country,
        SUM(area_km2) FILTER (WHERE protected = 1) AS protected_area_km2,
        SUM(area_km2) FILTER (WHERE protected = 0) AS unprotected_area_km2
    FROM aggregated
    GROUP BY id_no, ecoregion, country
)
SELECT id_no, ecoregion, NULL::integer AS country, protected_area_km2, unprotected_area_km2 FROM combined
UNION ALL
SELECT id_no, NULL::integer AS ecoregion, country, protected_area_km2, unprotected_area_km2 FROM combined;

DROP TABLE IF EXISTS species_irreplaceability.output_species_protection_globally;
CREATE TABLE species_irreplaceability.output_species_protection_globally AS
SELECT id_no, 
    SUM(protected_area_km2) AS protected_area_km2, 
    SUM(unprotected_area_km2) AS unprotected_area_km2,
    SUM(protected_area_km2) + SUM(unprotected_area_km2) AS total_range_area_km2  
FROM species_irreplaceability.output_species_protection_combined 
WHERE country IS NOT NULL
GROUP BY id_no;
