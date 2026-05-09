# PG-Strom GPU Acceleration Compatibility

This document lists spatial operations in the DOPA workflow that are GPU-acceleratable via PG-Strom.

## PG-Strom Supported Functions (GPU Accelerated)
- ST_Contains - 100x faster on V100
- ST_Intersects - GiST-index accelerated on GPU  
- ST_Within - point-in-polygon queries up to 192x faster

## PG-Strom NOT Supported (CPU-only)
- ST_Intersection, ST_Polygonize, ST_LineMerge, ST_Buffer, ST_AsRaster

For full GPU acceleration, the hybrid architecture (PostgreSQL+PG-Strom for joins, cuSpatial for polygonize) is recommended.
