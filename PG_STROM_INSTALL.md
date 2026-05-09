# PG-Strom Installation and Configuration Guide

## Requirements
- PostgreSQL 15+ (tested with 16)
- NVIDIA GPU with CUDA 12.2+ (Compute Capability 7.0+)
- pg_strom extension installed

## Installation

### Debian/Ubuntu
```bash
# Add PG-Strom repository
sudo apt-get install gnupg curl
curl -fsSL https://download.postgresql.org/pub/repos/apt/keys/ACCC4CF8.asc | gpg --dearmor -o /usr/share/keyrings/pgstrom-keyring.gpg
echo "deb [signed-by=/usr/share/keyrings/pgstrom-keyring.gpg] https://download.postgresql.org/pub/repos/apt $(lsb_release -cs)-pgdg main" | sudo tee /etc/apt/sources.list.d/pgstrom.list

# Install pg-strom
sudo apt-get update
sudo apt-get install pg-strom

# Restart PostgreSQL
sudo systemctl restart postgresql
```

### From Source
```bash
git clone https://github.com/heterodb/pg-strom.git
cd pg-strom
make
sudo make install
```

## Configuration

### Enable Extension
```sql
CREATE EXTENSION pg_strom;
SELECT pg_stromGPUinfo();
```

### Apply DOPA-Specific Settings
```bash
# Run the DOPA config file
psql -d your_database -f flattening/sql/pg_strom_config.sql
```

## Verification

```sql
-- Check GPU detection
SELECT pg_stromGPUinfo();

-- Verify spatial joins can use GPU
SET pg_strom.enabled = on;
EXPLAIN ANALYZE
SELECT ST_Contains(b.geom, a.point)
FROM e_flat_all a, dc_tiled_all b
WHERE a.qid = b.qid;
```

## Benchmarking

Compare GPU vs CPU for your data:
```bash
cd flattening
./test_branch_comparison.sh  # Compare ST_Buffer vs ST_MakeValid
```

Expected speedup: 10-100x for ST_Contains/ST_Intersects operations.