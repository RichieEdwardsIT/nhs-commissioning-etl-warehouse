/*-------------------------------------------------------------------------------------------------------------------------------------------------
 * Scripts Name		: 02_create_dw_star_schema.sql
 *
 * Parameters		: None
 * Called by		: Manual DBA / Deployment Setup
 * Calls to			: None
 *
 * Revision History	: When			: Who				: What
 *					:------------------------------------------------------------------------------------------------------------------------------
 *					: 19-Nov-2026	: Richard Edwards	: Initial coding
 *					:------------------------------------------------------------------------------------------------------------------------------
 * Notes and Definitions 
 * Creates the CommissioningDW analytical database, intermediary stg schema, Star Schema Dimensions (Dim_Provider_Site, Dim_HRG),
 * and analytical Fact tables for Power BI reporting.
 *-------------------------------------------------------------------------------------------------------------------------------------------------*/

IF NOT EXISTS (SELECT * FROM sys.databases WHERE name = 'CommissioningDW')
    CREATE DATABASE CommissioningDW;
GO
USE CommissioningDW;
GO

IF NOT EXISTS (SELECT * FROM sys.schemas WHERE name = 'stg')
    EXEC('CREATE SCHEMA stg');
GO

-- Star Schema Dimension 1: Unified Parent Provider & Child Site Hierarchy (Legacy + ANANA)
CREATE TABLE dbo.Dim_Provider_Site (
    SiteKey INT IDENTITY(1,1) PRIMARY KEY,
    ODS_Site_Code VARCHAR(10) NOT NULL UNIQUE,
    ODS_Site_Name VARCHAR(150) NOT NULL,
    ODS_Provider_Code VARCHAR(10) NOT NULL,
    ODS_Provider_Name VARCHAR(150) NOT NULL,
    Code_Format_Type VARCHAR(10) NOT NULL -- 'LEGACY' or 'ANANA'
);

-- Star Schema Dimension 2: HRG4+ Clinical Groupings
CREATE TABLE dbo.Dim_HRG (
    HRGKey INT IDENTITY(1,1) PRIMARY KEY,
    HRGCode VARCHAR(10) NOT NULL UNIQUE,
    HRGDescription VARCHAR(250) NOT NULL
);

INSERT INTO dbo.Dim_HRG (HRGCode, HRGDescription) 
VALUES ('UNKNOWN', 'Validation Failure / Unmapped HRG');

-- Star Schema Fact Table 1: SUS vs SLAM Reconciliation
CREATE TABLE dbo.Fact_Commissioning_Reconciliation (
    ReconciliationFactKey BIGINT IDENTITY(1,1) PRIMARY KEY,
    SiteKey INT NOT NULL,
    HRGKey INT NOT NULL,
    ReportingPeriod VARCHAR(7) NOT NULL,
    POD VARCHAR(10) NOT NULL,
    PseudoNHSNumber VARCHAR(20) NOT NULL,
    SusNationalTariff DECIMAL(10,2) NOT NULL,
    SlamClaimedTariff DECIMAL(10,2) NOT NULL,
    FinancialVariance DECIMAL(10,2) NOT NULL,
    ReconciliationStatus VARCHAR(25) NOT NULL,
    IsSusValidated BIT NOT NULL,
    CONSTRAINT FK_FactRecon_Site FOREIGN KEY (SiteKey) REFERENCES dbo.Dim_Provider_Site(SiteKey),
    CONSTRAINT FK_FactRecon_HRG FOREIGN KEY (HRGKey) REFERENCES dbo.Dim_HRG(HRGKey)
);

-- Star Schema Fact Table 2: High-Cost Pass-Through Exclusions
CREATE TABLE dbo.Fact_PassThrough_Exclusions (
    ExclusionFactKey BIGINT IDENTITY(1,1) PRIMARY KEY,
    SiteKey INT NOT NULL,
    ReportingPeriod VARCHAR(7) NOT NULL,
    ExclusionType VARCHAR(15) NOT NULL,
    SystemCode VARCHAR(25) NOT NULL,
    ItemDescription VARCHAR(150) NOT NULL,
    ClinicalCategory VARCHAR(50) NOT NULL,
    Quantity INT NOT NULL,
    TotalCost DECIMAL(10,2) NOT NULL,
    CONSTRAINT FK_FactExcl_Site FOREIGN KEY (SiteKey) REFERENCES dbo.Dim_Provider_Site(SiteKey)
);

-- Intermediary DW Staging Table
CREATE TABLE stg.Reconciliation_PreLoad (
    SourceSlamID BIGINT,
    SourceSusID BIGINT NULL,
    SiteKey INT,
    HRGKey INT,
    ReportingPeriod VARCHAR(7),
    POD VARCHAR(10),
    PseudoNHSNumber VARCHAR(20),
    SusNationalTariff DECIMAL(10,2),
    SlamClaimedTariff DECIMAL(10,2),
    FinancialVariance DECIMAL(10,2),
    ReconciliationStatus VARCHAR(25),
    IsSusValidated BIT
);
GO

/*-------------------------------------------------------------------------------------------------------------------------------------------------
 * Scripts Name		: dbo.usp_Publish_OLTP_To_DW
 *
 * Parameters		: None
 * Called by		: Python ETL Orchestrator (run_commissioning_etl.py)
 * Calls to			: CommissioningOLTP.dbo.Ref_ODS_Sites, CommissioningOLTP.dbo.Ref_ODS_Providers,
 *					: CommissioningOLTP.dbo.Ref_HRG_Catalog, CommissioningOLTP.dbo.Trans_SLAM_Claims,
 *					: CommissioningOLTP.dbo.Trans_SUS_Activity, CommissioningOLTP.dbo.Trans_PassThrough_Exclusions,
 *					: stg.Reconciliation_PreLoad, dbo.Dim_Provider_Site, dbo.Dim_HRG,
 *					: dbo.Fact_Commissioning_Reconciliation, dbo.Fact_PassThrough_Exclusions
 *
 * Revision History	: When			: Who				: What
 *					:------------------------------------------------------------------------------------------------------------------------------
 *					: 19-Nov-2026	: Richard Edwards	: Initial coding
 *					:------------------------------------------------------------------------------------------------------------------------------
 * Notes and Definitions 
 * Synchronises Star Schema dimensions, stages newly reconciled OLTP records into stg.Reconciliation_PreLoad to resolve integer surrogate keys,
 * publishes to DW Fact tables, and flags OLTP source records as exported.
 *-------------------------------------------------------------------------------------------------------------------------------------------------*/
CREATE OR ALTER PROCEDURE dbo.usp_Publish_OLTP_To_DW
AS
BEGIN
    SET NOCOUNT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        TRUNCATE TABLE stg.Reconciliation_PreLoad;

        -- 1. Sync Unified Provider-Site Dimension from 3NF Parent-Child Lookup
        INSERT INTO dbo.Dim_Provider_Site (
            ODS_Site_Code, ODS_Site_Name, ODS_Provider_Code, ODS_Provider_Name, Code_Format_Type
        )
        SELECT 
            s.ODS_Site_Code, s.ODS_Site_Name, p.ODS_Provider_Code, p.ODS_Provider_Name, s.Code_Format_Type
        FROM CommissioningOLTP.dbo.Ref_ODS_Sites s
        JOIN CommissioningOLTP.dbo.Ref_ODS_Providers p ON s.ODS_Provider_Code = p.ODS_Provider_Code
        WHERE NOT EXISTS (
            SELECT 1 FROM dbo.Dim_Provider_Site tgt WHERE tgt.ODS_Site_Code = s.ODS_Site_Code
        );

        -- 2. Sync HRG Dimension
        INSERT INTO dbo.Dim_HRG (HRGCode, HRGDescription)
        SELECT HRGCode, HRGDescription
        FROM CommissioningOLTP.dbo.Ref_HRG_Catalog src
        WHERE NOT EXISTS (SELECT 1 FROM dbo.Dim_HRG tgt WHERE tgt.HRGCode = src.HRGCode);

        -- 3. Stage Verified & Reconciled Rows with Surrogate Keys
        INSERT INTO stg.Reconciliation_PreLoad (
            SourceSlamID, SourceSusID, SiteKey, HRGKey, ReportingPeriod, POD,
            PseudoNHSNumber, SusNationalTariff, SlamClaimedTariff, FinancialVariance,
            ReconciliationStatus, IsSusValidated
        )
        SELECT 
            slam.SlamClaimID,
            sus.SusTransactionID,
            ds.SiteKey,
            ISNULL(dh.HRGKey, (SELECT HRGKey FROM dbo.Dim_HRG WHERE HRGCode = 'UNKNOWN')),
            slam.ReportingPeriod,
            slam.PointOfDelivery,
            slam.PseudoNHSNumber,
            ISNULL(sus.NationalTariff, 0.00),
            slam.ClaimedTariff,
            slam.VarianceAmount,
            slam.ReconciliationStatus,
            CASE WHEN sus.AuditStatus = 'VERIFIED' THEN 1 ELSE 0 END
        FROM CommissioningOLTP.dbo.Trans_SLAM_Claims slam
        JOIN dbo.Dim_Provider_Site ds ON slam.ODS_Site_Code = ds.ODS_Site_Code
        LEFT JOIN CommissioningOLTP.dbo.Trans_SUS_Activity sus 
            ON slam.PseudoNHSNumber = sus.PseudoNHSNumber
            AND slam.ODS_Site_Code = sus.ODS_Site_Code
            AND slam.ReportingPeriod = sus.ReportingPeriod
        LEFT JOIN dbo.Dim_HRG dh ON ISNULL(sus.HRGCode, slam.ClaimedHRGCode) = dh.HRGCode
        WHERE slam.ExportedToDW = 0;

        -- 4. Insert into Reconciliation Fact Table
        INSERT INTO dbo.Fact_Commissioning_Reconciliation (
            SiteKey, HRGKey, ReportingPeriod, POD, PseudoNHSNumber,
            SusNationalTariff, SlamClaimedTariff, FinancialVariance,
            ReconciliationStatus, IsSusValidated
        )
        SELECT 
            SiteKey, HRGKey, ReportingPeriod, POD, PseudoNHSNumber,
            SusNationalTariff, SlamClaimedTariff, FinancialVariance,
            ReconciliationStatus, IsSusValidated
        FROM stg.Reconciliation_PreLoad;

        -- 5. Insert Exclusions into Exclusions Fact Table
        INSERT INTO dbo.Fact_PassThrough_Exclusions (
            SiteKey, ReportingPeriod, ExclusionType, SystemCode,
            ItemDescription, ClinicalCategory, Quantity, TotalCost
        )
        SELECT 
            ds.SiteKey, excl.ReportingPeriod, excl.ExclusionType, excl.SystemCode,
            excl.ItemDescription, excl.ClinicalCategory, excl.Quantity, excl.TotalCost
        FROM CommissioningOLTP.dbo.Trans_PassThrough_Exclusions excl
        JOIN dbo.Dim_Provider_Site ds ON excl.ODS_Site_Code = ds.ODS_Site_Code
        WHERE excl.ExportedToDW = 0;

        -- 6. Mark OLTP Records as Exported
        UPDATE slam
        SET slam.ExportedToDW = 1
        FROM CommissioningOLTP.dbo.Trans_SLAM_Claims slam
        JOIN stg.Reconciliation_PreLoad stg ON slam.SlamClaimID = stg.SourceSlamID;

        UPDATE sus
        SET sus.ExportedToDW = 1
        FROM CommissioningOLTP.dbo.Trans_SUS_Activity sus
        JOIN stg.Reconciliation_PreLoad stg ON sus.SusTransactionID = stg.SourceSusID;

        UPDATE CommissioningOLTP.dbo.Trans_PassThrough_Exclusions
        SET ExportedToDW = 1
        WHERE ExportedToDW = 0;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO
