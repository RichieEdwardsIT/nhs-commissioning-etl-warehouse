"""
NHS Commissioning Multi-Tiered ETL Orchestrator
Author: Richard Edwards
Description: Bulk-loads raw SUS, SLAM, High-Cost Drugs, and Medical Devices extracts
             into SQL Server Staging, then executes set-based T-SQL Stored Procedures
             to reconcile claims in the 3NF OLTP DB and publish to the Star Schema DW.
"""

import os
import glob
import logging
import pyodbc
import pandas as pd
from db_config import DatabaseConfig

logging.basicConfig(level=logging.INFO, format='%(asctime)s - %(levelname)s - %(message)s')

class CommissioningOrchestrator:
    def __init__(self):
        self.landing_dir = DatabaseConfig.LANDING_DATA_DIR
        self.conn_str = DatabaseConfig.get_connection_string(DatabaseConfig.DB_STAGING)

    def _bulk_insert_csv(self, cursor, file_path, table_name, column_count):
        """Helper method to bulk-insert a CSV into a staging table cleanly."""
        df = pd.read_csv(file_path)
        df = df.astype(object).where(pd.notnull(df), None)
        rows = [tuple(x) for x in df.to_numpy()]

        if not rows:
            return

        placeholders = ",".join(["?"] * column_count)
        sql = f"INSERT INTO {table_name} VALUES ({placeholders})"
        cursor.executemany(sql, rows)
        logging.info(f"Loaded {len(rows)} rows from {os.path.basename(file_path)} into {table_name}")
    def seed_hrg_reference_catalog(self, cursor):
        """Ensures core HRG4+ national reference codes exist in the 3NF OLTP lookup table."""
        hrgs = [
            ("AA22Z", "Cerebrovascular Disorders without Interventions", 1450.00),
            ("DZ22A", "Complex Respiratory Infections with Interventions", 3200.00),
            ("DZ22B", "Respiratory Infections without Interventions", 1150.00),
            ("EB03Z", "Heart Failure or Shock", 2100.00),
            ("FZ12Z", "Large Intestine Procedures", 4500.00),
            ("HC22C", "Major Hip Procedures for Non-Trauma without CC", 5800.00)
        ]
        for code, desc, tariff in hrgs:
            cursor.execute(
                """IF NOT EXISTS (SELECT 1 FROM CommissioningOLTP.dbo.Ref_HRG_Catalog WHERE HRGCode = ?)
                   INSERT INTO CommissioningOLTP.dbo.Ref_HRG_Catalog (HRGCode, HRGDescription, NationalBaseTariff)
                   VALUES (?, ?, ?)""",
                (code, code, desc, tariff)
            )

    def execute_monthly_cycle(self):
        sus_files = sorted(glob.glob(os.path.join(self.landing_dir, "SUS_Extract_*.csv")))
        if not sus_files:
            logging.warning("No monthly SUS extracts found in landing folder. Run Project 1 generator first.")
            return

        conn = pyodbc.connect(self.conn_str)
        cursor = conn.cursor()
        cursor.fast_executemany = True
        try:
            self.seed_hrg_reference_catalog(cursor)
            conn.commit()

            for sus_file in sus_files:
                period_tag = os.path.basename(sus_file).replace("SUS_Extract_", "").replace(".csv", "")
                logging.info(f"=== Processing Monthly Commissioning Cycle: {period_tag} ===")

                slam_file = os.path.join(self.landing_dir, f"SLAM_Return_{period_tag}.csv")
                drugs_file = os.path.join(self.landing_dir, f"HighCostDrugs_{period_tag}.csv")
                devices_file = os.path.join(self.landing_dir, f"MedicalDevices_{period_tag}.csv")

                # Phase 1: Bulk Load Raw Landing Tables
                self._bulk_insert_csv(cursor, sus_file, "CommissioningStaging.dbo.Raw_SUS_Landing", 14)
                if os.path.exists(slam_file):
                    self._bulk_insert_csv(cursor, slam_file, "CommissioningStaging.dbo.Raw_SLAM_Landing", 10)
                if os.path.exists(drugs_file):
                    self._bulk_insert_csv(cursor, drugs_file, "CommissioningStaging.dbo.Raw_Drugs_Landing", 9)
                if os.path.exists(devices_file):
                    self._bulk_insert_csv(cursor, devices_file, "CommissioningStaging.dbo.Raw_Devices_Landing", 9)
                conn.commit()

                # Phase 2: Execute Stored Procedure to Validate & Reconcile into 3NF OLTP
                logging.info("Triggering T-SQL Stored Procedure: usp_Load_And_Reconcile_OLTP...")
                cursor.execute("EXEC CommissioningOLTP.dbo.usp_Load_And_Reconcile_OLTP;")
                conn.commit()

                # Phase 3: Execute Stored Procedure to Stage & Publish into Star Schema DW
                logging.info("Triggering T-SQL Stored Procedure: usp_Publish_OLTP_To_DW...")
                cursor.execute("EXEC CommissioningDW.dbo.usp_Publish_OLTP_To_DW;")
                conn.commit()

                # Remove processed raw files from landing directory
                for f in [sus_file, slam_file, drugs_file, devices_file]:
                    if os.path.exists(f):
                        os.remove(f)

                logging.info(f"=== Cycle {period_tag} committed cleanly across all tiers ===")

        except Exception as e:
            conn.rollback()
            logging.error(f"Pipeline halted due to database error. Transaction rolled back: {e}")
            raise
        finally:
            cursor.close()
            conn.close()

if __name__ == "__main__":
    orchestrator = CommissioningOrchestrator()
    orchestrator.execute_monthly_cycle()
