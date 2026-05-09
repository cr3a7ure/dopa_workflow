-- PG-Strom GPU Acceleration Configuration for DOPA Workflow
-- This file enables GPU acceleration for spatial joins in PostgreSQL

-- Enable PG-Strom extension (requires pg_strom installed)
-- SET pg_strom.enabled = on;

-- GPU Configuration (adjust based on available GPU memory)
-- SET pg_strom.gpu_memory_ratio = 0.8;  -- Use 80% of GPU memory
-- SET pg_strom.gpu_devices = '0';        -- Use first GPU (multi-GPU: '0,1,2,3')

-- For multi-GPU setup:
-- SET pg_strom.gpu_devices = '0,1';
-- SET pg_strom.gpu_memory_ratio = 0.4;  -- 40% per GPU if using 2

-- Spatial Join Optimization Settings
-- These settings optimize point-in-polygon and spatial joins for PG-Strom

-- Enable batch mode for large spatial joins
-- SET pg_strom.enable_batchmode = on;

-- Optimize for point-in-polygon queries (common in f_pop_atts_tile)
-- SET pg_strom.enable_pointinpolygon_accel = on;

-- Memory settings for spatial operations (adjust based on available RAM)
-- work_mem = 1GB                      -- For large hash operations
-- maintenance_work_mem = 16GB        -- For index creation

-- Example: Enable and verify GPU detection
-- SELECT pg_stromGPUinfo();

-- Example: Force GPU for specific query
-- SET pg_strom.enabled = on;
-- EXPLAIN ANALYZE
-- SELECT ST_Contains(b.geom, a.point)
-- FROM e_flat_all a, dc_tiled_all b
-- WHERE a.qid = b.qid;

-- To disable GPU for specific query (if issues arise)
-- SET pg_strom.enabled = off;