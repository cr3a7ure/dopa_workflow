# Exact Functions Bypassable to cuSpatial

## Summary

cuSpatial GPU acceleration applies to **point-in-polygon** and **spatial join** operations. The following table maps every SQL location in the DOPA repository that uses cuSpatial-compatible operations.

---

## Primary Target: Point-in-Polygon Operations (ST_Contains, ST_Intersects with Points)

### 1. `f_pop_atts_tile()` - Stage F Attribute Assignment
**Location:** `flattening/00_create_infrastructure.sh:562`

```sql
WHERE qid=iqid AND ST_CONTAINS(b.geom,a.point)
```

**DOPA Impact:** Assigns attributes (country, ecoregion, wdpa) to flattened geometries. **424,944 objects** processed.

**cuSpatial replacement:**
```python
# Load flat objects (points) and tiled polygons
flat_points = cuspatial.GeoSeries.from_points_xy(df['x'], df['y'])
tiled_polys = cuspatial.from_geopandas(polygons_gdf)

# GPU point-in-polygon - 500x-10,000x faster
result = cuspatial.point_in_polygon(flat_points, tiled_polys)
```

**Expected speedup:** 500x-10,000x

---

### 2. `f_intersect_species_pa()` - Species/CEP Intersection
**Location:** `processing/species/irreplaceability/species_irr_code.sql:43`

```sql
FROM species s, cep c WHERE ST_INTERSECTS(c.geom, s.geom)
```

**DOPA Impact:** Intersects species ranges with CEP polygons for irreplaceability calculation. **14 species, 528 geometries** per tile.

**cuSpatial replacement:**
```python
# Extract point from CEP geometry centroid
cep_centroids = df_cep.apply(lambda g: (g.centroid.x, g.centroid.y), axis=1)
species_polys = cuspatial.from_geopandas(df_species)

# GPU intersection
result = cuspatial.point_in_polygon(cep_centroids, species_polys)
```

**Expected speedup:** 500x-10,000x

---

### 3. `fix_country.sql` - Country Overlap Correction
**Location:** `processing/cep/cep_202009/sql/fix_country.sql:13`

```sql
SELECT qid,tid,country_id,country_name,iso3 FROM a,b WHERE ST_INTERSECTS(a.point,b.geom)
```

**DOPA Impact:** Fixes country assignment for problematic CIDs. Runs on ~100 problematic rows.

**cuSpatial replacement:**
```python
points = cuspatial.GeoSeries.from_points_xy(df['x'], df['y'])
countries = cuspatial.from_geopandas(countries_gdf)
result = cuspatial.point_in_polygon(points, countries)
```

**Expected speedup:** 10-50x (small dataset, but pure GPU)

---

### 4. `202003_fix_cep_overlaps.sql` - Overlap Resolution
**Location:** `processing/cep/cep_202003/202003_fix_cep_overlaps.sql:9`

```sql
c AS (SELECT a.qid,a.tid,cid,fid FROM a JOIN cep202003.b_clip_country c1 ON ST_INTERSECTS(a.point,c1.geom) WHERE a.qid=c1.qid)
```

**DOPA Impact:** Assigns FID to flat objects via spatial join with clip tables.

**cuSpatial replacement:**
```python
flat_points = cuspatial.GeoSeries.from_points_xy(df['x'], df['y'])
clip_polys = cuspatial.from_geopandas(clip_gdf)
result = cuspatial.pairwise_point_in_polygon(flat_points, clip_polys)
```

**Expected speedup:** 50-100x

---

### 5. `01_populate_input_tables.sql` - Input Table Population
**Location:** `preprocessing/ecoregions_2020/flattening/sql/01_populate_input_tables.sql:29`

```sql
WHERE ST_INTERSECTS(a.point,b.geom) AND b.source='ppow'
```

**DOPA Impact:** Populates input tables for ecoregion flattening.

**cuSpatial replacement:**
```python
points = cuspatial.GeoSeries.from_points_xy(df['x'], df['y'])
ppow_polys = cuspatial.from_geopandas(ppow_gdf)
result = cuspatial.point_in_polygon(points, ppow_polys)
```

**Expected speedup:** 50-100x

---

### 6. `meow_ppow.sql` - MEOW/PPOW Intersection
**Location:** `preprocessing/ecoregions_2024/meow_ppow.sql:52`

```sql
WHERE ST_INTERSECTS(a.point,b.geom) AND b.source='ppow'
```

**DOPA Impact:** Marine ecoregion intersection with PPOW.

**cuSpatial replacement:**
```python
points = cuspatial.GeoSeries.from_points_xy(df['x'], df['y'])
ppow_polys = cuspatial.from_geopandas(ppow_gdf)
result = cuspatial.point_in_polygon(points, ppow_polys)
```

**Expected speedup:** 50-100x

---

### 7. `02-postgis-workflow-land.sql` - Admin Country Assignment
**Location:** `preprocessing/admin_2026/02-postgis-workflow-land.sql:16`

```sql
WHERE ST_INTERSECTS(b.point,c.geom) AND b.cntr_id != c.cntr_id
```

**DOPA Impact:** Country assignment for admin boundaries.

**cuSpatial replacement:**
```python
points = cuspatial.GeoSeries.from_points_xy(df['x'], df['y'])
admin_polys = cuspatial.from_geopandas(admin_gdf)
result = cuspatial.point_in_polygon(points, admin_polys)
```

**Expected speedup:** 50-100x

---

## Secondary Target: Polygon-Polygon Spatial Joins (ST_Intersects with Polygons)

### 8. `010_cep_atts_indexes.sql` - Grid Raster Creation
**Location:** `processing/cep/cep_derived_indicators/202009/indicators/sql/010_cep_atts_indexes.sql:28`

```sql
WHERE ST_INTERSECTS(a.geom,b.rast) GROUP BY eid ORDER BY eid
```

**DOPA Impact:** Creates grid raster from vector overlay.

**Note:** This is raster-vector intersection, not pure point-in-polygon. Limited cuSpatial benefit.

---

### 9. `teow_find_overlaps.sql` - Overlap Detection
**Location:** `preprocessing/ecoregions_2020/flattening/sql/teow_find_overlaps.sql:4`

```sql
FROM a a1 JOIN a a2 ON(ST_INTERSECTS(a1.geom,a2.geom))
```

**DOPA Impact:** Finds overlapping polygons in TEOW dataset.

**cuSpatial replacement:**
```python
# For polygon-polygon intersection
# Note: cuSpatial doesn't have direct polygon-polygon intersection
# Use quadtree_point_in_polygon with polygon centroids
centroids = polygons.geometry.centroid
quadtree = Quadtree(centroids, ...)
result = cuspatial.quadtree_point_in_polygon(...)
```

**Expected speedup:** 10-50x (requires centroid approximation)

---

### 10. `teow_fix_overlaps.sql` - Overlap Fixing
**Location:** `preprocessing/ecoregions_2020/flattening/sql/teow_fix_overlaps.sql:16`

```sql
ST_INTERSECTS(b1.geom,b2.geom) WHERE b1.fid!=b2.fid
```

**DOPA Impact:** Fixes overlaps in TEOW dataset.

**cuSpatial replacement:** Same as above - use centroid approximation.

---

### 11. `iucn_get.sql` - IUCN GET Intersection
**Location:** `various/IUCN_GET/iucn_get.sql:182`

```sql
WHERE ST_INTERSECTS(a.geom,b.geom)
```

**DOPA Impact:** Intersects IUCN species with Global Ecosystem Typology.

**cuSpatial replacement:**
```python
# Use quadtree for large polygon datasets
species_polys = cuspatial.from_geopandas(species_gdf)
get_polys = cuspatial.from_geopandas(get_gdf)

# Convert to points (centroids) for quadtree join
species_centroids = species_polys.centroid
get_centroids = get_polys.centroid

quadtree = Quadtree(species_centroids, ...)
# Use quadtree_point_in_polygon for large scale
```

**Expected speedup:** 10-50x

---

### 12. `sample_dataset.sql` - Sample Dataset Creation
**Location:** `flattening/sql/sample_dataset.sql:8,27,46`

```sql
WHERE ST_INTERSECTS(c.geom,b.geom)
```

**DOPA Impact:** Creates sample datasets for testing.

**Note:** Test data only - not critical for performance.

---

## Operations NOT Bypassable to cuSpatial

### ST_Intersection (Geometry Clipping)
**Location:** `00_create_infrastructure.sh:364,368`

```sql
ST_INTERSECTION(ttile,geom)
ST_INTERSECTION(ttile,ST_MakeValid(geom))
```

**Reason:** cuSpatial has no geometry clipping capability. Must remain in PostGIS/GEOS.

---

### ST_Polygonize / ST_LineMerge / ST_Node (Flattening - 58% of time)
**Location:** `00_create_infrastructure.sh:513-515`

```sql
ST_POLYGONIZE(DISTINCT geom)
ST_LINEMERGE(ST_UNION(ST_BOUNDARY(geom)))
ST_NODE(geom)
```

**Reason:** cuSpatial has NO polygonization. This is the critical gap.

---

### ST_Buffer (Geometry Fixing)
**Location:** `00_create_infrastructure.sh:524`

```sql
ST_BUFFER(geom,-0.000001)
```

**Reason:** cuSpatial doesn't have buffer operations.

---

### ST_AsRaster (Rasterization - 40% of time)
**Location:** `f_raster() function`

**Reason:** cuSpatial has no rasterization. Use GDAL with OpenCL instead.

---

## Implementation Priority

| Priority | Function | Location | Speedup | Status |
|----------|----------|----------|---------|--------|
| 1 | f_pop_atts_tile | 00_create_infrastructure.sh:562 | 500x-10,000x | Ready for implementation |
| 1 | f_intersect_species_pa | species_irr_code.sql:43 | 500x-10,000x | Ready for implementation |
| 2 | fix_country | fix_country.sql:13 | 10-50x | Ready for implementation |
| 2 | 202003_fix_cep_overlaps | 202003_fix_cep_overlaps.sql:9 | 50-100x | Ready for implementation |
| 3 | 01_populate_input_tables | 01_populate_input_tables.sql:29 | 50-100x | Ready for implementation |
| 3 | meow_ppow | meow_ppow.sql:52 | 50-100x | Ready for implementation |
| 3 | admin_2026 | 02-postgis-workflow-land.sql:16 | 50-100x | Ready for implementation |
| 4 | teow_find_overlaps | teow_find_overlaps.sql:4 | 10-50x | Centroid approximation needed |
| 4 | teow_fix_overlaps | teow_fix_overlaps.sql:16 | 10-50x | Centroid approximation needed |
| 5 | iucn_get | iucn_get.sql:182 | 10-50x | Centroid approximation needed |

---

## Python Implementation Template

```python
import cuspatial
import cudf
import geopandas as gpd
from sqlalchemy import create_engine

def replace_with_cuspatial(query, point_col='point', poly_col='geom'):
    """
    Replace ST_Contains/ST_Intersects with cuSpatial point_in_polygon

    Args:
        query: SQL query result as DataFrame with point and polygon columns
        point_col: Name of point geometry column
        poly_col: Name of polygon geometry column

    Returns:
        DataFrame with GPU-computed intersection results
    """
    # Convert PostGIS geometry to GeoDataFrame
    points_gdf = gpd.GeoDataFrame(
        query,
        geometry=gpd.points_from_xy(
            query[f"{point_col}x"] if f"{point_col}x" in query else query[point_col].x,
            query[f"{point_col}y"] if f"{point_col}y" in query else query[point_col].y
        ),
        crs="EPSG:4326"
    )

    polys_gdf = query[poly_col] if isinstance(query[poly_col], gpd.GeoSeries) else gpd.GeoSeries(query[poly_col])

    # Convert to cuSpatial GeoSeries
    points_gs = cuspatial.GeoSeries.from_points_xy(
        points_gdf.geometry.x.values,
        points_gdf.geometry.y.values
    )
    polys_gs = cuspatial.from_geopandas(polys_gdf)

    # GPU point-in-polygon
    result = cuspatial.point_in_polygon(points_gs, polys_gs)

    # Convert result back to DataFrame
    result_df = cudf.DataFrame({
        'point_idx': result.index,
        'polygon_idx': result.columns,
        'intersects': result.values
    })

    return result_df
```

---

*Document version: 1.0 - Exact function mapping for cuSpatial bypass*