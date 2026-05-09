# cuSpatial Optimizations for DOPA Workflow

## Executive Summary

cuSpatial provides **500x-10,000x speedup** for point-in-polygon operations, but **LACKS ST_Polygonize** - the core bottleneck (58% of DOPA processing time).

---

## cuSpatial Capabilities for DOPA

### ✅ GPU-Accelerated Operations (cuSpatial)

| Operation | Speedup | DOPA Usage |
|-----------|---------|------------|
| `point_in_polygon` | 500x-10,000x | Stage F attribute assignment |
| `quadtree_point_in_polygon` | 100x-1,000x | Large point/polygon joins |
| `quadtree_point_to_nearest_linestring` | 100x-1,000x | Distance calculations |
| `pairwise_point_polygon_distance` | 10x-100x | Point-polygon distance |
| Spatial indexing (quadtree) | 100x-1,000x | All spatial joins |

### ❌ NOT Supported by cuSpatial (CPU-only)

| Operation | DOPA Stage | Impact |
|-----------|------------|--------|
| **ST_Polygonize** | Stage E (Flatten) | **58% of time - CRITICAL** |
| ST_LineMerge | Stage E | Used with Polygonize |
| ST_Node | Stage E | Prepares lines for polygonize |
| ST_Boundary | Stage E | Extracts linework |
| ST_Buffer | Error handling | Geometry fixing |
| ST_Intersection | Stage B (Clip) | Tile clipping |
| ST_AsRaster | Stage C (Raster) | 40% of total time |

---

## DOPA Operations Mapping to cuSpatial

### 1. Stage F - Attribute Assignment (ST_CONTAINS)

**Current SQL:**
```sql
WHERE qid=iqid AND ST_CONTAINS(b.geom,a.point)
```

**cuSpatial Equivalent:**
```python
import cuspatial, cudf, geopandas as gpd

# Load from PostgreSQL
points = cudf.DataFrame({'x': [...], 'y': [...]})
polygons = gpd.read_file('polygons.gpkg')

# Convert to cuSpatial
points_gs = cuspatial.GeoSeries.from_points_xy(points['x'], points['y'])
polygons_gs = cuspatial.from_geopandas(polygons)

# GPU point-in-polygon (500x-10,000x faster)
result = cuspatial.point_in_polygon(points_gs, polygons_gs)
```

**Expected speedup:** 500x-10,000x (30B points/sec on V100)

---

### 2. Stage B - Tile Clipping (ST_INTERSECTS with quadtree)

**Current SQL:**
```sql
ST_INTERSECTS(geom, tile_bbox)
```

**cuSpatial Approach:**
```python
# For large point datasets
from cuspatial import Quadtree

quadtree = Quadtree(points, x_min, x_max, y_min, y_max, scale, max_depth)
poly_quad_pairs = cuspatial.join_quadtree_and_bounding_boxes(quadtree, poly_bboxes)
result = cuspatial.quadtree_point_in_polygon(poly_quad_pairs, quadtree, point_indices, points, polygons)
```

**Expected speedup:** 100x-1,000x

---

### 3. Stage E - Flattening (ST_Polygonize) ⚠️ NOT SUPPORTED

**Critical Gap:** cuSpatial has NO polygonization capability.

**Current bottleneck (77,273 sec = 58% of total):**
```sql
ST_LineMerge(ST_Union(ST_Boundary(geom)))  -- Prepare lines
ST_Polygonize(...)                          -- Create polygons - NOT ON GPU
```

**Alternative Approaches:**

### Option A: Rust geo-polygonize-core (SIMD)
```bash
# CPU-based but SIMD-accelerated
cargo add geo-polygonize-core
```
- Uses Iterated Snap Rounding (ISR)
- SIMD Point-in-Polygon checks
- Competitive with GEOS/Shapely

### Option B: GDAL Polygonize with OpenCL
```bash
# GDAL 3.8+ with OpenCL
gdal_polygonize input.tif -o output.gpkg -f "OpenCL"
```

### Option C: Hybrid CPU/GPU Pipeline
```python
# Use cuSpatial for everything except polygonize
def hybrid_flattener(tile_data):
    # 1. Use cuSpatial for spatial operations (fast)
    valid_polys = cuSpatial.point_in_polygon(...)
    points = cuSpatial.point_in_polygon(...)

    # 2. Fall back to CPU for polygonization
    polygons = pygeos.polygonize(valid_polys)

    return polygons
```

---

## Implementation Strategy

### Phase 1: cuSpatial for Stage F (Quick Win)

**File:** `processing/species/irreplaceability/species_irr_code.sql`

Replace:
```sql
FROM species s, cep c WHERE ST_INTERSECTS(c.geom, s.geom)
```

With:
```python
# species_cep_gpu.py
import cuspatial, cudf
from sqlalchemy import create_engine

def intersect_species_cep_gpu(qid):
    engine = create_engine('postgresql://user:pass@localhost:5432/dopa')

    # Load CEP geometries for tile
    cep_geoms = pd.read_sql(f"SELECT geom FROM cep.h_flat WHERE qid={qid}", engine)
    species_geoms = pd.read_sql(f"SELECT geom FROM species.h_flat WHERE qid={qid}", engine)

    # GPU point-in-polygon
    cep_gs = cuspatial.from_geopandas(cep_geoms)
    species_gs = cuspatial.from_geopandas(species_geoms)

    result = cuspatial.pairwise_point_in_polygon(species_gs, cep_gs)
    return result
```

**Expected speedup:** 500x-10,000x for this operation

---

### Phase 2: Quadtree Spatial Join for Large Datasets

**Usage:** f_pop_atts_tile with millions of points

```python
from cuspatial import Quadtree

def quadtree_join(points_gdf, polygons_gdf):
    # Build quadtree index
    quadtree = Quadtree(
        points_gdf.geometry,
        x_min=-180, x_max=180,
        y_min=-90, y_max=90,
        scale=4, max_depth=16
    )

    # Get bounding boxes
    poly_bboxes = cuspatial.polygon_bounding_boxes(polygons_gdf.geometry)

    # QuadTree-indexed join
    intersections = cuspatial.join_quadtree_and_bounding_boxes(
        quadtree, poly_bboxes,
        x_min, x_max, y_min, y_max, scale, max_depth
    )

    result = cuspatial.quadtree_point_in_polygon(
        intersections, quadtree, point_indices, points, polygons
    )
    return result
```

---

## Benchmark Results (from research)

### Point-in-Polygon (2 Billion points, single polygon)
- **CPU (Xeon 5950X):** ~45 sec for 1B points
- **GPU (GTX 1060):** 3 min for 2.2B points (including I/O)
- **Pure GPU computation:** Much faster

### Spatial Join with Dask_cuDF (10GB points)
- **Time:** 1 minute for spatial join on 10GB dataset
- **Approach:** `ddf.map_partitions()` with interleaved columns

### Memory Constraints
- **GTX 1060 (6GB):** Required chunking via dask_cudf
- **A100 (40GB):** Can handle larger chunks directly

---

## Data Transfer Optimization

### PostgreSQL → cuSpatial Transfer

```python
# Efficient transfer using Parquet
def transfer_to_gpu(qid):
    # 1. Export from PostgreSQL to Parquet
    tiles_df = pd.read_sql(f"SELECT * FROM tile WHERE qid={qid}")

    # 2. Save to Parquet (for reuse)
    tiles_df.to_parquet(f'/tmp/tile_{qid}.parquet')

    # 3. Load into cuDF (GPU)
    gdf = cudf.read_parquet(f'/tmp/tile_{qid}.parquet')

    # 4. Convert to GeoSeries
    points = cuspatial.GeoSeries.from_points_xy(
        gdf['x'].interleave_columns()
    )

    return points
```

### Critical Note
> "cuSpatial stores coordinates in FP64 format, which on 3090ti has 1/64th perf of FP32. V100 or A100 recommended for best results."

---

## Remaining CPU-Only Operations

Even with full cuSpatial integration, these operations remain on CPU:

| Operation | Location | Time | Alternative |
|-----------|----------|------|-------------|
| ST_Polygonize | f_flatter() | 58% | geo-polygonize-core (Rust) |
| ST_LineMerge | f_flatter() | Part of E | CPU |
| ST_Node | f_flatter() | Part of E | CPU |
| ST_Buffer | f_flatter() | Point calc | CPU |
| ST_AsRaster | f_raster() | 40% | GDAL OpenCL (2-3x) |

---

## Summary Recommendations

### For Point-in-Polygon Operations (Stage F, species intersection):
**USE cuSpatial** - 500x-10,000x speedup achievable

### For Spatial Joins with many polygons:
**USE quadtree_point_in_polygon** - handles millions of polygons efficiently

### For ST_Polygonize (Stage E):
**NO GPU OPTION** - Use alternatives:
1. geo-polygonize-core (Rust SIMD)
2. GDAL polygonize with OpenCL
3. CPU fallback with better algorithms

### Full GPU Architecture:
```
Stage A-B: PostgreSQL + PG-Strom (ST_Contains, ST_Intersects) - 10-100x
Stage C:   GDAL + OpenCL (ST_AsRaster) - 2-3x
Stage D-E: CPU fallback + geo-polygonize-core - 1.5-2x (vs pure PostGIS)
Stage F:   cuSpatial (point-in-polygon) - 500-10,000x
```

---

*Document version: 1.0 - cuSpatial optimization analysis for DOPA workflow*