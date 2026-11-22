"""
Database Configuration & Connection String Builder
Author: Richard Edwards (GitHub: RichieEdwardsIT)
Description: Centralises SQL Server connection strings across Staging, 3NF OLTP,
             and Data Warehouse tiers using environment variables.
"""

import os
from dotenv import load_dotenv

load_dotenv()


class DatabaseConfig:
    DRIVER = os.getenv("DB_DRIVER", "ODBC Driver 17 for SQL Server")
    SERVER = os.getenv("DB_SERVER", "(localdb)\\MSSQLLocalDB")
    TRUSTED_CONNECTION = os.getenv("DB_TRUSTED_CONNECTION", "yes")
    USERNAME = os.getenv("DB_USERNAME", "")
    PASSWORD = os.getenv("DB_PASSWORD", "")

    DB_STAGING = os.getenv("DB_NAME_STAGING", "CommissioningStaging")
    DB_OLTP = os.getenv("DB_NAME_OLTP", "CommissioningOLTP")
    DB_DW = os.getenv("DB_NAME_DW", "CommissioningDW")

    LANDING_DATA_DIR = os.path.abspath(
        os.getenv("LANDING_DATA_DIR", "../nhs-commissioning-data-ingest/data")
    )

    @classmethod
    def get_connection_string(cls, database_name: str = None) -> str:
        target_db = database_name or cls.DB_STAGING
        base_str = (
            f"Driver={{{cls.DRIVER}}};"
            f"Server={cls.SERVER};"
            f"Database={target_db};"
        )
        if cls.TRUSTED_CONNECTION.lower() == "yes":
            return base_str + "Trusted_Connection=yes;"
        return base_str + f"UID={cls.USERNAME};PWD={cls.PASSWORD};"
