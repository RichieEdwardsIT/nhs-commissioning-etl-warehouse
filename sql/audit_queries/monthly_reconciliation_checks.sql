/*-------------------------------------------------------------------------------------------------------------------------------------------------
 * Scripts Name		: monthly_reconciliation_checks.sql
 *
 * Parameters		: None
 * Called by		: Manual Analyst Execution (SSMS / Azure Data Studio)
 * Calls to			: CommissioningOLTP.dbo.vw_ODS_Parent_Child_Hierarchy,
 *					: CommissioningOLTP.dbo.vw_Monthly_Site_Reconciliation_Summary,
 *					: CommissioningOLTP.dbo.vw_SUS_Coding_Quarantine_Log
 *
 * Revision History	: When			: Who				: What
 *					:------------------------------------------------------------------------------------------------------------------------------
 *					: 19-Nov-2026	: Richard Edwards	: Initial coding
 *					:------------------------------------------------------------------------------------------------------------------------------
 * Notes and Definitions 
 * Provides quick analyst queries for resolving ANANA parent-child codes, auditing quarantined HRG submissions,
 * and reviewing monthly SLAM vs SUS financial variances.
 *-------------------------------------------------------------------------------------------------------------------------------------------------*/

USE CommissioningOLTP;
GO

-- 1. Resolve Parent Organisation for a Random Post-2020 ANANA Site Code
SELECT * 
FROM dbo.vw_ODS_Parent_Child_Hierarchy 
WHERE Child_Site_Code = 'K9P4T';

-- 2. List All Child Sites (Legacy & ANANA) Belonging to a Parent Trust
SELECT * 
FROM dbo.vw_ODS_Parent_Child_Hierarchy 
WHERE Parent_Provider_Code = 'R1H';
-- 3. Review Disputed SLAM Claims & Financial Variances by Site
SELECT * 
FROM dbo.vw_Monthly_Site_Reconciliation_Summary 
WHERE ReconciliationStatus <> 'MATCHED'
ORDER BY ReportingPeriod DESC, Net_Financial_Variance_GBP DESC;

-- 4. Export Quarantined Clinical Coding Exceptions for Trust Data Quality Challenge
SELECT * 
FROM dbo.vw_SUS_Coding_Quarantine_Log
ORDER BY ReportingPeriod DESC, At_Risk_Tariff_GBP DESC;
