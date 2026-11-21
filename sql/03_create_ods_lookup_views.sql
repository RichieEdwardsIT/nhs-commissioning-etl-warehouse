USE CommissioningOLTP;
GO

/*-------------------------------------------------------------------------------------------------------------------------------------------------
 * Scripts Name		: dbo.vw_ODS_Parent_Child_Hierarchy
 *
 * Parameters		: None
 * Called by		: Ad-hoc Analyst Queries, dbo.vw_Monthly_Site_Reconciliation_Summary, dbo.vw_SUS_Coding_Quarantine_Log
 * Calls to			: dbo.Ref_ODS_Providers, dbo.Ref_ODS_Sites
 *
 * Revision History	: When			: Who				: What
 *					:------------------------------------------------------------------------------------------------------------------------------
 *					: 19-Nov-2026	: Richard Edwards	: Initial coding
 *					:------------------------------------------------------------------------------------------------------------------------------
 * Notes and Definitions 
 * Resolves parent-child relationships across pre-2020 legacy and post-2020 random ANANA ODS codes.
 * Flags hybrid trusts where a legacy parent provider operates a newly registered ANANA child site.
 *-------------------------------------------------------------------------------------------------------------------------------------------------*/
CREATE OR ALTER VIEW dbo.vw_ODS_Parent_Child_Hierarchy
AS
SELECT 
    p.ODS_Provider_Code AS Parent_Provider_Code,
    p.ODS_Provider_Name AS Parent_Provider_Name,
    CASE WHEN p.Is_ANANA_Format = 1 THEN 'ANANA (Post-2020)' ELSE 'LEGACY (Pre-2020)' END AS Provider_Code_Standard,
    s.ODS_Site_Code AS Child_Site_Code,
    s.ODS_Site_Name AS Child_Site_Name,
    s.Code_Format_Type AS Site_Code_Standard,
    CASE 
        WHEN p.Is_ANANA_Format = 0 AND s.Code_Format_Type = 'ANANA' THEN 'Legacy Parent / ANANA Child Site'
        WHEN p.Is_ANANA_Format = 1 AND s.Code_Format_Type = 'ANANA' THEN 'Full ANANA Organisation'
        ELSE 'Standard Legacy Hierarchy'
    END AS Hierarchy_Classification
FROM dbo.Ref_ODS_Providers p
INNER JOIN dbo.Ref_ODS_Sites s 
    ON p.ODS_Provider_Code = s.ODS_Provider_Code;
GO

/*-------------------------------------------------------------------------------------------------------------------------------------------------
 * Scripts Name		: dbo.vw_Monthly_Site_Reconciliation_Summary
 *
 * Parameters		: None
 * Called by		: Ad-hoc Analyst Queries & Monthly Audit Scripts
 * Calls to			: dbo.Trans_SLAM_Claims, dbo.Trans_SUS_Activity, dbo.vw_ODS_Parent_Child_Hierarchy
 *
 * Revision History	: When			: Who				: What
 *					:------------------------------------------------------------------------------------------------------------------------------
 *					: 19-Nov-2026	: Richard Edwards	: Initial coding
 *					:------------------------------------------------------------------------------------------------------------------------------
 * Notes and Definitions 
 * Aggregates monthly SLAM claimed spend vs SUS validated national tariff by parent provider, child site, and reconciliation status.
 *-------------------------------------------------------------------------------------------------------------------------------------------------*/
CREATE OR ALTER VIEW dbo.vw_Monthly_Site_Reconciliation_Summary
AS
SELECT 
    slam.ReportingPeriod,
    h.Parent_Provider_Code,
    h.Parent_Provider_Name,
    h.Child_Site_Code,
    h.Child_Site_Name,
    h.Site_Code_Standard,
    slam.ReconciliationStatus,
    COUNT(slam.SlamClaimID) AS Total_Spells_Claimed,
    SUM(slam.ClaimedTariff) AS Total_SLAM_Claimed_GBP,
    SUM(ISNULL(sus.NationalTariff, 0.00)) AS Total_SUS_Validated_GBP,
    SUM(slam.VarianceAmount) AS Net_Financial_Variance_GBP
FROM dbo.Trans_SLAM_Claims slam
INNER JOIN dbo.vw_ODS_Parent_Child_Hierarchy h 
    ON slam.ODS_Site_Code = h.Child_Site_Code
LEFT JOIN dbo.Trans_SUS_Activity sus 
    ON slam.PseudoNHSNumber = sus.PseudoNHSNumber
    AND slam.ODS_Site_Code = sus.ODS_Site_Code
    AND slam.ReportingPeriod = sus.ReportingPeriod
GROUP BY 
    slam.ReportingPeriod,
    h.Parent_Provider_Code,
    h.Parent_Provider_Name,
    h.Child_Site_Code,
    h.Child_Site_Name,
    h.Site_Code_Standard,
    slam.ReconciliationStatus;
GO

/*-------------------------------------------------------------------------------------------------------------------------------------------------
 * Scripts Name		: dbo.vw_SUS_Coding_Quarantine_Log
 *
 * Parameters		: None
 * Called by		: Ad-hoc Analyst Queries & Data Quality Challenge Logs
 * Calls to			: dbo.Trans_SUS_Activity, dbo.vw_ODS_Parent_Child_Hierarchy
 *
 * Revision History	: When			: Who				: What
 *					:------------------------------------------------------------------------------------------------------------------------------
 *					: 19-Nov-2026	: Richard Edwards	: Initial coding
 *					:------------------------------------------------------------------------------------------------------------------------------
 * Notes and Definitions 
 * Surfaces quarantined SUS records failing HRG4+ validation checks alongside resolved parent-child provider and site names.
 *-------------------------------------------------------------------------------------------------------------------------------------------------*/
CREATE OR ALTER VIEW dbo.vw_SUS_Coding_Quarantine_Log
AS
SELECT 
    sus.ReportingPeriod,
    h.Parent_Provider_Code,
    h.Parent_Provider_Name,
    h.Child_Site_Code,
    h.Child_Site_Name,
    sus.PseudoNHSNumber,
    sus.PointOfDelivery,
    sus.HRGCode AS Submitted_HRG_Code,
    sus.NationalTariff AS At_Risk_Tariff_GBP,
    sus.AuditNotes,
    sus.LoadedDate
FROM dbo.Trans_SUS_Activity sus
INNER JOIN dbo.vw_ODS_Parent_Child_Hierarchy h 
    ON sus.ODS_Site_Code = h.Child_Site_Code
WHERE sus.AuditStatus = 'QUARANTINED';
GO
	