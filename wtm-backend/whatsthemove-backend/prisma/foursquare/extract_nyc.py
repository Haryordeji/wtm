# Pull every Foursquare OS Places record inside the NYC bounding box from the two
# partitions that cover it (row-group pruning on lat/lng stats), into one parquet file.
#
# usage: python3 -I extract_nyc.py <release, e.g. 2025-02-06> <out.parquet>
# Needs the duckdb Python package; reads public files from data.source.coop (no account).
import sys, time, duckdb
REL, OUT = sys.argv[1], sys.argv[2]
con = duckdb.connect()
con.execute("INSTALL httpfs;"); con.execute("LOAD httpfs;")
con.execute("SET enable_progress_bar=false")
urls = [f'https://data.source.coop/fused/fsq-os-places/{REL}/places/{n}.parquet' for n in (16, 17)]
lst = '[' + ','.join(f"'{u}'" for u in urls) + ']'
t = time.time()
con.execute(f"""
COPY (
  SELECT fsq_place_id, name, latitude, longitude, address, locality, region, postcode, country,
         date_created, date_refreshed, date_closed, tel, website, instagram,
         fsq_category_ids, fsq_category_labels
  FROM read_parquet({lst})
  WHERE latitude BETWEEN 40.49 AND 40.92 AND longitude BETWEEN -74.27 AND -73.68
) TO '{OUT}' (FORMAT parquet, COMPRESSION zstd)
""")
print('seconds', round(time.time()-t,1))
print(con.sql(f"SELECT count(*), count(date_closed), min(date_refreshed), max(date_refreshed), max(date_created) FROM '{OUT}'"))
