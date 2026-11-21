/*-------------------------------------------------------------------------------------------------------------------------------------------------
 * Scripts Name		: 01_create_staging_and_oltp.sql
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
 * Creates the volatile raw landing database (CommissioningStaging) and the normalised 3NF transactional database (CommissioningOLTP).
 * Supports both pre-2020 legacy 3-char/5-char ODS codes and post-2020 random ANANA organisation and site codes.
 *-------------------------------------------------------------------------------------------------------------------------------------------------*/

-- ============================================================================
-- 1. VOLATILE RAW LANDING DATABASE (CommissioningStaging)
-- ============================================================================
IF NOT EXISTS (SELECT * FROM sys.databases WHERE name = 'CommissioningStaging')
    CREATE DATABASE CommissioningStaging;
GO
USE CommissioningStaging;
GO

IF OBJECT_ID('dbo.Raw_SUS_Landing', 'U') IS NOT NULL DROP TABLE dbo.Raw_SUS_Landing;
CREATE TABLE dbo.Raw_SUS_Landing (
    CDS_Type VARCHAR(10),
    Pseudo_NHS_Number VARCHAR(20),
    ODS_Provider_Code VARCHAR(10),
    ODS_Provider_Name VARCHAR(150),
    ODS_Site_Code VARCHAR(10),
    ODS_Site_Name VARCHAR(150),
    Code_Format_Type VARCHAR(10), -- 'LEGACY' or 'ANANA'
    Treatment_Function_Code VARCHAR(10),
    Point_of_Delivery VARCHAR(10),
    HRG_Code VARCHAR(10),
    Sus_Activity_Count INT,
    National_Tariff DECIMAL(10,2),
    Reporting_Period VARCHAR(7),
    Extract_Date VARCHAR(20)
);

IF OBJECT_ID('dbo.Raw_SLAM_Landing', 'U') IS NOT NULL DROP TABLE dbo.Raw_SLAM_Landing;
CREATE TABLE dbo.Raw_SLAM_Landing (
    Local_Spell_ID VARCHAR(30),
    Pseudo_NHS_Number VARCHAR(20),
    ODS_Provider_Code VARCHAR(10),
    ODS_Site_Code VARCHAR(10),
    Point_of_Delivery VARCHAR(10),
    Claimed_HRG_Code VARCHAR(10),
    Slam_Activity_Count INT,
    Claimed_Tariff DECIMAL(10,2),
    Contract_Type VARCHAR(30),
    Reporting_Period VARCHAR(7)
);

IF OBJECT_ID('dbo.Raw_Drugs_Landing', 'U') IS NOT NULL DROP TABLE dbo.Raw_Drugs_Landing;
CREATE TABLE dbo.Raw_Drugs_Landing (
    Reporting_Period VARCHAR(7),
    ODS_Provider_Code VARCHAR(10),
    ODS_Site_Code VARCHAR(10),
    Pseudo_NHS_Number VARCHAR(20),
    Drug_System_Code VARCHAR(20),
    Drug_Name VARCHAR(150),
    Drug_Category VARCHAR(50),
    Quantity_Dispensed INT,
    Total_Drug_Cost DECIMAL(10,2)
);

IF OBJECT_ID('dbo.Raw_Devices_Landing', 'U') IS NOT NULL DROP TABLE dbo.Raw_Devices_Landing;
CREATE TABLE dbo.Raw_Devices_Landing (
    Reporting_Period VARCHAR(7),
    ODS_Provider_Code VARCHAR(10),
    ODS_Site_Code VARCHAR(10),
    Pseudo_NHS_Number VARCHAR(20),
    Device_System_Code VARCHAR(20),
    Device_Name VARCHAR(150),
    Device_Category VARCHAR(50),
    Quantity_Implanted INT,
    Total_Device_Cost DECIMAL(10,2)
);
GO
-- ============================================================================
-- 2. NORMALISED 3NF TRANSACTIONAL DATABASE (CommissioningOLTP)
-- ============================================================================
IF NOT EXISTS (SELECT * FROM sys.databases WHERE name = 'CommissioningOLTP')
    CREATE DATABASE CommissioningOLTP;
GO
USE CommissioningOLTP;
GO

CREATE TABLE dbo.Ref_ODS_Providers (
    ODS_Provider_Code VARCHAR(10) PRIMARY KEY,
    ODS_Provider_Name VARCHAR(150) NOT NULL,
    Is_ANANA_Format BIT NOT NULL DEFAULT 0
);

CREATE TABLE dbo.Ref_ODS_Sites (
    ODS_Site_Code VARCHAR(10) PRIMARY KEY,
    ODS_Provider_Code VARCHAR(10) NOT NULL,
    ODS_Site_Name VARCHAR(150) NOT NULL,
    Code_Format_Type VARCHAR(10) NOT NULL, -- 'LEGACY' or 'ANANA'
    CONSTRAINT FK_Site_ParentProvider FOREIGN KEY (ODS_Provider_Code) 
        REFERENCES dbo.Ref_ODS_Providers(ODS_Provider_Code)
);

CREATE TABLE dbo.Ref_HRG_Catalog (
    HRGCode VARCHAR(10) PRIMARY KEY,
    HRGDescription VARCHAR(250) NOT NULL,
    NationalBaseTariff DECIMAL(10,2) NOT NULL
);

CREATE TABLE dbo.Trans_SUS_Activity (
    SusTransactionID BIGINT IDENTITY(1,1) PRIMARY KEY,
    ReportingPeriod VARCHAR(7) NOT NULL,
    ODS_Provider_Code VARCHAR(10) NOT NULL,
    ODS_Site_Code VARCHAR(10) NOT NULL,
    HRGCode VARCHAR(10) NULL,
    CDSType VARCHAR(5) NOT NULL,
    PseudoNHSNumber VARCHAR(20) NOT NULL,
    PointOfDelivery VARCHAR(10) NOT NULL,
    TreatmentFunctionCode VARCHAR(10) NOT NULL,
    ActivityCount INT NOT NULL,
    NationalTariff DECIMAL(10,2) NOT NULL,
    AuditStatus VARCHAR(20) DEFAULT 'PENDING',
    AuditNotes VARCHAR(250) NULL,
    LoadedDate DATETIME DEFAULT GETDATE(),
    ExportedToDW BIT DEFAULT 0,
    CONSTRAINT FK_SUS_Site FOREIGN KEY (ODS_Site_Code) REFERENCES dbo.Ref_ODS_Sites(ODS_Site_Code)
);

CREATE TABLE dbo.Trans_SLAM_Claims (
    SlamClaimID BIGINT IDENTITY(1,1) PRIMARY KEY,
    LocalSpellID VARCHAR(30) NOT NULL,
    ReportingPeriod VARCHAR(7) NOT NULL,
    ODS_Provider_Code VARCHAR(10) NOT NULL,
    ODS_Site_Code VARCHAR(10) NOT NULL,
    PseudoNHSNumber VARCHAR(20) NOT NULL,
    PointOfDelivery VARCHAR(10) NOT NULL,
    ClaimedHRGCode VARCHAR(10) NULL,
    ActivityCount INT NOT NULL,
    ClaimedTariff DECIMAL(10,2) NOT NULL,
    ContractType VARCHAR(30) NOT NULL,
    ReconciliationStatus VARCHAR(25) DEFAULT 'UNRECONCILED',
    VarianceAmount DECIMAL(10,2) DEFAULT 0.00,
    LoadedDate DATETIME DEFAULT GETDATE(),
    ExportedToDW BIT DEFAULT 0,
    CONSTRAINT FK_SLAM_Site FOREIGN KEY (ODS_Site_Code) REFERENCES dbo.Ref_ODS_Sites(ODS_Site_Code)
);

CREATE TABLE dbo.Trans_PassThrough_Exclusions (
    ExclusionID BIGINT IDENTITY(1,1) PRIMARY KEY,
    ReportingPeriod VARCHAR(7) NOT NULL,
    ODS_Provider_Code VARCHAR(10) NOT NULL,
    ODS_Site_Code VARCHAR(10) NOT NULL,
    PseudoNHSNumber VARCHAR(20) NOT NULL,
    ExclusionType VARCHAR(15) NOT NULL,
    SystemCode VARCHAR(25) NOT NULL,
    ItemDescription VARCHAR(150) NOT NULL,
    ClinicalCategory VARCHAR(50) NOT NULL,
    Quantity INT NOT NULL,
    TotalCost DECIMAL(10,2) NOT NULL,
    LoadedDate DATETIME DEFAULT GETDATE(),
    ExportedToDW BIT DEFAULT 0,
    CONSTRAINT FK_Excl_Site FOREIGN KEY (ODS_Site_Code) REFERENCES dbo.Ref_ODS_Sites(ODS_Site_Code)
);
GO
/*-------------------------------------------------------------------------------------------------------------------------------------------------
 * Scripts Name		: dbo.usp_Load_And_Reconcile_OLTP
 *
 * Parameters		: None
 * Called by		: Python ETL Orchestrator (run_commissioning_etl.py)
 * Calls to			: CommissioningStaging.dbo.Raw_SUS_Landing, CommissioningStaging.dbo.Raw_SLAM_Landing,
 *					: CommissioningStaging.dbo.Raw_Drugs_Landing, CommissioningStaging.dbo.Raw_Devices_Landing,
 *					: dbo.Ref_ODS_Providers, dbo.Ref_ODS_Sites, dbo.Ref_HRG_Catalog,
 *					: dbo.Trans_SUS_Activity, dbo.Trans_SLAM_Claims, dbo.Trans_PassThrough_Exclusions
 *
 * Revision History	: When			: Who				: What
 *					:------------------------------------------------------------------------------------------------------------------------------
 *					: 19-Nov-2026	: Richard Edwards	: Initial coding
 *					:------------------------------------------------------------------------------------------------------------------------------
 * Notes and Definitions 
 * Moves raw monthly extracts from CommissioningStaging into the normalised 3NF OLTP tables.
 * Validates HRG4+ codes, reconciles SLAM billing claims against SUS national activity, and truncates volatile staging tables.
 *-------------------------------------------------------------------------------------------------------------------------------------------------*/
CREATE OR ALTER PROCEDURE dbo.usp_Load_And_Reconcile_OLTP
AS
BEGIN
    SET NOCOUNT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        -- 1. Sync Parent ODS Providers (Detecting 5-char ANANA vs 3-char Legacy)
        INSERT INTO dbo.Ref_ODS_Providers (ODS_Provider_Code, ODS_Provider_Name, Is_ANANA_Format)
        SELECT DISTINCT 
            ODS_Provider_Code, 
            ODS_Provider_Name,
            CASE WHEN LEN(ODS_Provider_Code) = 5 THEN 1 ELSE 0 END
        FROM CommissioningStaging.dbo.Raw_SUS_Landing src
        WHERE NOT EXISTS (
            SELECT 1 FROM dbo.Ref_ODS_Providers tgt WHERE tgt.ODS_Provider_Code = src.ODS_Provider_Code
        );

        -- 2. Sync Child ODS Sites with Explicit Parent Foreign Key
        INSERT INTO dbo.Ref_ODS_Sites (ODS_Site_Code, ODS_Provider_Code, ODS_Site_Name, Code_Format_Type)
        SELECT DISTINCT 
            ODS_Site_Code, ODS_Provider_Code, ODS_Site_Name, Code_Format_Type
        FROM CommissioningStaging.dbo.Raw_SUS_Landing src
        WHERE NOT EXISTS (
            SELECT 1 FROM dbo.Ref_ODS_Sites tgt WHERE tgt.ODS_Site_Code = src.ODS_Site_Code
        );

        -- 3. Load & Validate SUS Activity
        INSERT INTO dbo.Trans_SUS_Activity (
            ReportingPeriod, ODS_Provider_Code, ODS_Site_Code, HRGCode, CDSType, PseudoNHSNumber,
            PointOfDelivery, TreatmentFunctionCode, ActivityCount, NationalTariff,
            AuditStatus, AuditNotes
        )
        SELECT 
            src.Reporting_Period, src.ODS_Provider_Code, src.ODS_Site_Code, src.HRG_Code, src.CDS_Type,
            src.Pseudo_NHS_Number, src.Point_of_Delivery, src.Treatment_Function_Code,
            src.Sus_Activity_Count, src.National_Tariff,
            CASE WHEN src.HRG_Code IS NULL OR ref.HRGCode IS NULL THEN 'QUARANTINED' ELSE 'VERIFIED' END,
            CASE WHEN src.HRG_Code IS NULL THEN 'Missing HRG Code'
                 WHEN ref.HRGCode IS NULL THEN 'Invalid HRG4+ Code: ' + src.HRG_Code
                 ELSE NULL END
        FROM CommissioningStaging.dbo.Raw_SUS_Landing src
        LEFT JOIN dbo.Ref_HRG_Catalog ref ON src.HRG_Code = ref.HRGCode;

        -- 4. Load SLAM Billing Claims
        INSERT INTO dbo.Trans_SLAM_Claims (
            LocalSpellID, ReportingPeriod, ODS_Provider_Code, ODS_Site_Code, PseudoNHSNumber,
            PointOfDelivery, ClaimedHRGCode, ActivityCount, ClaimedTariff, ContractType
        )
        SELECT 
            Local_Spell_ID, Reporting_Period, ODS_Provider_Code, ODS_Site_Code, Pseudo_NHS_Number,
            Point_of_Delivery, Claimed_HRG_Code, Slam_Activity_Count, Claimed_Tariff, Contract_Type
        FROM CommissioningStaging.dbo.Raw_SLAM_Landing;

        -- 5. Load High-Cost Drugs & Devices Exclusions
        INSERT INTO dbo.Trans_PassThrough_Exclusions (
            ReportingPeriod, ODS_Provider_Code, ODS_Site_Code, PseudoNHSNumber, ExclusionType,
            SystemCode, ItemDescription, ClinicalCategory, Quantity, TotalCost
        )
        SELECT Reporting_Period, ODS_Provider_Code, ODS_Site_Code, Pseudo_NHS_Number, 'DRUG',
               Drug_System_Code, Drug_Name, Drug_Category, Quantity_Dispensed, Total_Drug_Cost
        FROM CommissioningStaging.dbo.Raw_Drugs_Landing
        UNION ALL
        SELECT Reporting_Period, ODS_Provider_Code, ODS_Site_Code, Pseudo_NHS_Number, 'DEVICE',
               Device_System_Code, Device_Name, Device_Category, Quantity_Implanted, Total_Device_Cost
        FROM CommissioningStaging.dbo.Raw_Devices_Landing;

        -- 6. Set-Based SUS vs SLAM Reconciliation Check
        UPDATE slam
        SET 
            slam.ReconciliationStatus = CASE 
                WHEN sus.SusTransactionID IS NULL THEN 'MISSING_IN_SUS'
                WHEN slam.ClaimedTariff > sus.NationalTariff THEN 'TARIFF_DISPUTE'
                ELSE 'MATCHED'
            END,
            slam.VarianceAmount = slam.ClaimedTariff - ISNULL(sus.NationalTariff, 0.00)
        FROM dbo.Trans_SLAM_Claims slam
        LEFT JOIN dbo.Trans_SUS_Activity sus 
            ON slam.PseudoNHSNumber = sus.PseudoNHSNumber
            AND slam.ODS_Site_Code = sus.ODS_Site_Code
            AND slam.ReportingPeriod = sus.ReportingPeriod
        WHERE slam.ReconciliationStatus = 'UNRECONCILED';

        -- 7. Clear Volatile Landing Tables
        TRUNCATE TABLE CommissioningStaging.dbo.Raw_SUS_Landing;
        TRUNCATE TABLE CommissioningStaging.dbo.Raw_SLAM_Landing;
        TRUNCATE TABLE CommissioningStaging.dbo.Raw_Drugs_Landing;
        TRUNCATE TABLE CommissioningStaging.dbo.Raw_Devices_Landing;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO
