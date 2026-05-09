WITH 
att_1 AS (SELECT cid,sharks_rays_chimaeras species,CARDINALITY(sharks_rays_chimaeras) richness FROM species_202001_corals.fb_atts_all),
att_2 AS (SELECT DISTINCT id_no::integer id_no FROM species.mt_species_output WHERE endemic IS TRUE AND threatened IS TRUE),
att_3 AS (SELECT ARRAY_AGG(DISTINCT id_no ORDER BY id_no) endemic_threatened FROM att_2),
att_4 AS (SELECT att_1.cid,att_1.species FROM att_1,att_3 WHERE att_3.endemic_threatened && att_1.species),
att_5 AS (SELECT DISTINCT cid,UNNEST(species) id_no FROM att_4 ORDER BY cid,id_no),
att_6 AS (SELECT * FROM att_5 WHERE id_no IN (SELECT id_no FROM att_2)),
att_7 AS (SELECT cid,ARRAY_AGG(DISTINCT id_no ORDER BY id_no) id_no FROM att_6 GROUP BY cid),
att_8 AS (SELECT cid,id_no endemic_threatened,CARDINALITY(id_no) richness_endemic_threatened FROM att_7)
SELECT att_1.cid,att_1.species,att_1.richness,att_8.endemic_threatened,att_8.richness_endemic_threatened 
FROM att_1 LEFT JOIN att_8 USING(cid) ORDER BY att_1.cid;
