# Databricks notebook source
# MAGIC %md
# MAGIC # 02 · Export and bronze ingestion
# MAGIC 1. Simulate the Synapse export (`CETAS` / Data Factory to Parquet) by writing each legacy table to the landing volume.
# MAGIC 2. Ingest the Parquet files into bronze Delta tables with Auto Loader, adding load metadata.

# COMMAND ----------

CATALOG = "migration_lab"
VOLUME_PATH = f"/Volumes/{CATALOG}/landing/synapse_export"
TABLES = ["dbo_DimRegion", "dbo_DimNation", "dbo_DimCustomer", "dbo_FactOrders", "dbo_FactOrderLines"]

# COMMAND ----------

# Export: one Parquet folder per table
for t in TABLES:
    (spark.table(f"{CATALOG}.legacy_synapse.{t}")
          .write.mode("overwrite")
          .parquet(f"{VOLUME_PATH}/{t}/"))
    print("exported", t)

# COMMAND ----------

display(dbutils.fs.ls(VOLUME_PATH))

# COMMAND ----------

# Auto Loader -> bronze. availableNow processes all new files, then stops.
from pyspark.sql import functions as F

for t in TABLES:
    target = f"{CATALOG}.bronze.{t.replace('dbo_', '').lower()}"
    (spark.readStream.format("cloudFiles")
          .option("cloudFiles.format", "parquet")
          .option("cloudFiles.schemaLocation", f"{VOLUME_PATH}/_schemas/{t}")
          .load(f"{VOLUME_PATH}/{t}/")
          .withColumn("_source_file", F.col("_metadata.file_path"))
          .withColumn("_ingested_at", F.current_timestamp())
          .writeStream
          .option("checkpointLocation", f"{VOLUME_PATH}/_checkpoints/{t}")
          .trigger(availableNow=True)
          .toTable(target)
          .awaitTermination())
    print("loaded", target)

# COMMAND ----------

# MAGIC %sql
# MAGIC SELECT * FROM migration_lab.bronze.dimcustomer LIMIT 10;

# COMMAND ----------

# MAGIC %md
# MAGIC Re-running the ingestion cell loads nothing new: the checkpoint tracks processed files, so ingestion is incremental.
