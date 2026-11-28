-- =========================================================

-- Helios Platform: Master Schema & Stored Procedures DDL

-- Target Catalog: helios

-- =========================================================


-- ---------- START: 00_catalog_setup.sql ----------

-- =====================================================================
-- Helios Platform - Catalog and Schema Initialization
-- Unity Catalog Setup for Multi-Tenant Medallion Architecture
-- =====================================================================

-- 1. Create Catalog
-- Creates the top-level Unity Catalog namespace for Helios platform
CREATE CATALOG IF NOT EXISTS helios
COMMENT 'Helios Multi-Tenant Enterprise Data Platform Catalog';

USE CATALOG helios;

-- 2. Create Platform Schema
-- Stores tenant organizations, users, connectors, security, and pipeline state
CREATE SCHEMA IF NOT EXISTS helios.platform
COMMENT 'Platform metadata, tenant registry, authentication, and pipeline orchestration';

-- 3. Create Meta Schema
-- Stores ETL execution audit logs, data quality telemetry, and rejection history
CREATE SCHEMA IF NOT EXISTS helios.meta
COMMENT 'Data quality audit logs, pipeline telemetry, and ingestion monitoring';

-- 4. Create Bronze Layer Schema
-- Stores raw, immutable, append-only ingested payloads
CREATE SCHEMA IF NOT EXISTS helios.bronze
COMMENT 'Raw immutable landing zone for uploads and database streams';

-- 5. Create Silver Layer Schema
-- Stores cleansed, validated, filtered, and conforming domain records
CREATE SCHEMA IF NOT EXISTS helios.silver
COMMENT 'Cleansed, validated, and normalized transactional tables';

-- 6. Create Gold Layer Schema
-- Stores dimensional star-schema models and business intelligence aggregates
CREATE SCHEMA IF NOT EXISTS helios.gold
COMMENT 'Star-schema dimensional models, facts, and business KPI aggregates';

-- ---------- END: 00_catalog_setup.sql ----------


-- ---------- START: platform/01_tenants.sql ----------

-- =====================================================================
-- Helios Platform Layer: Tenants Registry
-- =====================================================================

USE CATALOG helios;
USE SCHEMA platform;

CREATE TABLE IF NOT EXISTS helios.platform.tenants (
  tenant_id BIGINT GENERATED ALWAYS AS IDENTITY,
  business_name STRING NOT NULL COMMENT 'Legal or trading name of the customer business/organization',
  industry STRING COMMENT 'Industry vertical (e.g., Apparel, Electronics, Health & Beauty)',
  contact_email STRING NOT NULL COMMENT 'Primary administrative point-of-contact email address',
  created_by BIGINT COMMENT 'Reference to user_id of Admin or Team Member who provisioned this tenant',
  created_at TIMESTAMP NOT NULL DEFAULT current_timestamp() COMMENT 'Timestamp when tenant was onboarded',
  is_active BOOLEAN NOT NULL DEFAULT true COMMENT 'Flag indicating if tenant subscription and access is active',
  CONSTRAINT pk_tenants PRIMARY KEY (tenant_id)
)
USING DELTA
TBLPROPERTIES (
  'delta.feature.allowColumnDefaults' = 'supported',
  'delta.autoOptimize.optimizeWrite' = 'true',
  'delta.autoOptimize.autoCompact' = 'true'
)
COMMENT 'Tenant directory tracking organizations onboarded onto the Helios platform';

-- ---------- END: platform/01_tenants.sql ----------


-- ---------- START: platform/02_users.sql ----------

-- =====================================================================
-- Helios Platform Layer: Users & RBAC
-- =====================================================================

USE CATALOG helios;
USE SCHEMA platform;

CREATE TABLE IF NOT EXISTS helios.platform.users (
  user_id BIGINT GENERATED ALWAYS AS IDENTITY,
  tenant_id BIGINT COMMENT 'Foreign key to platform.tenants (NULL for global Admin users)',
  name STRING NOT NULL COMMENT 'Full display name of the user',
  email STRING NOT NULL COMMENT 'Unique user email address for portal authentication',
  password_hash STRING NOT NULL COMMENT 'Bcrypt-hashed password string',
  role STRING NOT NULL COMMENT 'Role-based access level: smb_owner, team_member, admin',
  is_active BOOLEAN NOT NULL DEFAULT true COMMENT 'Flag indicating if user account is currently permitted to log in',
  created_at TIMESTAMP NOT NULL DEFAULT current_timestamp() COMMENT 'Account registration timestamp',
  CONSTRAINT pk_users PRIMARY KEY (user_id)
)
USING DELTA
TBLPROPERTIES (
  'delta.feature.allowColumnDefaults' = 'supported',
  'delta.autoOptimize.optimizeWrite' = 'true',
  'delta.autoOptimize.autoCompact' = 'true'
)
COMMENT 'User accounts with credentials and role-based permissions (roles: smb_owner, team_member, admin)';

-- ---------- END: platform/02_users.sql ----------


-- ---------- START: platform/03_team_assignments.sql ----------

-- =====================================================================
-- Helios Platform Layer: Team Member to Tenant Assignments
-- =====================================================================

USE CATALOG helios;
USE SCHEMA platform;

CREATE TABLE IF NOT EXISTS helios.platform.team_assignments (
  assignment_id BIGINT GENERATED ALWAYS AS IDENTITY,
  user_id BIGINT NOT NULL COMMENT 'Foreign key to platform.users (team_member or admin)',
  tenant_id BIGINT NOT NULL COMMENT 'Foreign key to platform.tenants being managed by this user',
  assigned_at TIMESTAMP NOT NULL DEFAULT current_timestamp() COMMENT 'Timestamp when assignment was granted',
  CONSTRAINT pk_team_assignments PRIMARY KEY (assignment_id)
)
USING DELTA
TBLPROPERTIES (
  'delta.feature.allowColumnDefaults' = 'supported',
  'delta.autoOptimize.optimizeWrite' = 'true',
  'delta.autoOptimize.autoCompact' = 'true'
)
COMMENT 'Associates Helios internal team members with customer tenants they support';

-- ---------- END: platform/03_team_assignments.sql ----------


-- ---------- START: platform/04_pending_uploads.sql ----------

-- =====================================================================
-- Helios Platform Layer: Pending Uploads Tracking
-- =====================================================================

USE CATALOG helios;
USE SCHEMA platform;

CREATE TABLE IF NOT EXISTS helios.platform.pending_uploads (
  upload_id BIGINT GENERATED ALWAYS AS IDENTITY,
  tenant_id BIGINT NOT NULL COMMENT 'Foreign key to platform.tenants representing the tenant owner',
  source_type STRING NOT NULL COMMENT 'Ingestion method (upload, db_connection)',
  file_name STRING NOT NULL COMMENT 'Original file name uploaded by the tenant',
  file_path STRING NOT NULL COMMENT 'Cloud object storage URI (dbfs:/, s3://) holding the raw file',
  uploaded_by BIGINT COMMENT 'Foreign key to platform.users who triggered or authorized the upload',
  uploaded_at TIMESTAMP NOT NULL DEFAULT current_timestamp() COMMENT 'Timestamp when upload was received',
  status STRING NOT NULL DEFAULT 'pending' COMMENT 'Upload lifecycle status: pending, approved, rejected, processing, completed',
  CONSTRAINT pk_pending_uploads PRIMARY KEY (upload_id)
)
USING DELTA
TBLPROPERTIES (
  'delta.feature.allowColumnDefaults' = 'supported',
  'delta.autoOptimize.optimizeWrite' = 'true',
  'delta.autoOptimize.autoCompact' = 'true'
)
COMMENT 'Tracks files uploaded by tenants awaiting validation and approval';

-- ---------- END: platform/04_pending_uploads.sql ----------


-- ---------- START: platform/05_db_connections.sql ----------

-- =====================================================================
-- Helios Platform Layer: Managed Database Connections
-- =====================================================================

USE CATALOG helios;
USE SCHEMA platform;

CREATE TABLE IF NOT EXISTS helios.platform.db_connections (
  connection_id BIGINT GENERATED ALWAYS AS IDENTITY,
  tenant_id BIGINT NOT NULL COMMENT 'Foreign key to platform.tenants representing the tenant owner',
  db_type STRING NOT NULL COMMENT 'Target RDBMS engine type: mysql, postgresql, or sqlserver',
  host STRING NOT NULL COMMENT 'Database server hostname or IP address',
  port INT NOT NULL COMMENT 'Database listener port number',
  database_name STRING NOT NULL COMMENT 'Target database/catalog name',
  username STRING NOT NULL COMMENT 'Database service user identifier',
  encrypted_credential_ref STRING NOT NULL COMMENT 'Reference key into Databricks Secrets (e.g. scope:key). NEVER store raw passwords',
  table_or_query STRING NOT NULL COMMENT 'Table name, view name, or custom SELECT query to extract',
  last_synced_at TIMESTAMP COMMENT 'Timestamp of last successful data extraction sync',
  created_at TIMESTAMP NOT NULL DEFAULT current_timestamp() COMMENT 'Creation timestamp of connection configuration',
  is_active BOOLEAN NOT NULL DEFAULT true COMMENT 'Flag controlling whether scheduled connector sync is active',
  CONSTRAINT pk_db_connections PRIMARY KEY (connection_id)
)
USING DELTA
TBLPROPERTIES (
  'delta.feature.allowColumnDefaults' = 'supported',
  'delta.autoOptimize.optimizeWrite' = 'true',
  'delta.autoOptimize.autoCompact' = 'true'
)
COMMENT 'Managed database connector definitions storing connection parameters and Databricks Secret references (db_type: mysql, postgresql, sqlserver)';

-- ---------- END: platform/05_db_connections.sql ----------


-- ---------- START: platform/07_pipeline_status.sql ----------

-- =====================================================================
-- Helios Platform Layer: Pipeline Execution Status
-- =====================================================================

USE CATALOG helios;
USE SCHEMA platform;

CREATE TABLE IF NOT EXISTS helios.platform.pipeline_status (
  batch_id STRING NOT NULL COMMENT 'Unique pipeline execution batch UUID',
  tenant_id BIGINT NOT NULL COMMENT 'Foreign key to platform.tenants representing the tenant owner',
  upload_id BIGINT COMMENT 'Optional foreign key to platform.pending_uploads if triggered by file upload',
  stage STRING NOT NULL COMMENT 'Current pipeline step: bronze_ingest, schema_inference, silver_clean, gold_transform',
  status STRING NOT NULL COMMENT 'Processing state: ingested, schema_inference_running, awaiting_confirmation, silver_running, gold_running, success, failed',
  error_message STRING COMMENT 'Detailed error stack trace or message if execution failed',
  created_at TIMESTAMP NOT NULL DEFAULT current_timestamp() COMMENT 'Batch initiation timestamp',
  updated_at TIMESTAMP NOT NULL DEFAULT current_timestamp() COMMENT 'Timestamp of last state modification',
  CONSTRAINT pk_pipeline_status PRIMARY KEY (batch_id)
)
USING DELTA
TBLPROPERTIES (
  'delta.feature.allowColumnDefaults' = 'supported',
  'delta.autoOptimize.optimizeWrite' = 'true',
  'delta.autoOptimize.autoCompact' = 'true'
)
COMMENT 'Tracks state and stage progression for Medallion ETL batches across tenants';

-- ---------- END: platform/07_pipeline_status.sql ----------


-- ---------- START: platform/08_inferred_schema.sql ----------

-- =====================================================================
-- Helios Platform Layer: Inferred Schema Registry
-- =====================================================================

USE CATALOG helios;
USE SCHEMA platform;

CREATE TABLE IF NOT EXISTS helios.platform.inferred_schema (
  inference_id BIGINT GENERATED ALWAYS AS IDENTITY,
  batch_id STRING NOT NULL COMMENT 'Foreign key to platform.pipeline_status batch UUID',
  detected_template STRING COMMENT 'Identified standard schema pattern (shopify_orders, stripe_charges, custom)',
  column_mapping_json STRING NOT NULL COMMENT 'JSON string describing source-to-silver column mapping definitions and inferred types',
  confidence_score DOUBLE COMMENT 'Model or heuristic confidence rating (0.0 to 1.0) for schema classification',
  internal_notes STRING COMMENT 'Optional internal reviewer notes recorded during schema confirmation',
  confirmed_by BIGINT COMMENT 'Foreign key to platform.users who reviewed and approved the inferred schema',
  confirmed_at TIMESTAMP COMMENT 'Timestamp when mapping was confirmed by user or automated rule',
  created_at TIMESTAMP NOT NULL DEFAULT current_timestamp() COMMENT 'Timestamp when schema inference was executed',
  CONSTRAINT pk_inferred_schema PRIMARY KEY (inference_id)
)
USING DELTA
TBLPROPERTIES (
  'delta.feature.allowColumnDefaults' = 'supported',
  'delta.autoOptimize.optimizeWrite' = 'true',
  'delta.autoOptimize.autoCompact' = 'true'
)
COMMENT 'Stores AI and rule-inferred schemas and user mapping confirmations for raw ingested batches';

-- ---------- END: platform/08_inferred_schema.sql ----------


-- ---------- START: platform/09_notification_log.sql ----------

-- =====================================================================
-- Helios Platform Layer: Notifications Log
-- =====================================================================

USE CATALOG helios;
USE SCHEMA platform;

CREATE TABLE IF NOT EXISTS helios.platform.notification_log (
  notification_id BIGINT GENERATED ALWAYS AS IDENTITY,
  tenant_id BIGINT COMMENT 'Foreign key to platform.tenants (NULL if platform-wide notification)',
  user_id BIGINT COMMENT 'Foreign key to platform.users (NULL if broadcast to all tenant users)',
  message STRING NOT NULL COMMENT 'Notification headline or detailed message body',
  type STRING NOT NULL COMMENT 'Notification category: info, warning, error, approval_required, pipeline_success',
  is_read BOOLEAN NOT NULL DEFAULT false COMMENT 'Flag indicating if recipient user has read this notification',
  created_at TIMESTAMP NOT NULL DEFAULT current_timestamp() COMMENT 'Timestamp when notification was generated',
  CONSTRAINT pk_notification_log PRIMARY KEY (notification_id)
)
USING DELTA
TBLPROPERTIES (
  'delta.feature.allowColumnDefaults' = 'supported',
  'delta.autoOptimize.optimizeWrite' = 'true',
  'delta.autoOptimize.autoCompact' = 'true'
)
COMMENT 'Log of operational alerts, pipeline events, and approval notices delivered to portal users';

-- ---------- END: platform/09_notification_log.sql ----------


-- ---------- START: platform/10_alter_inferred_schema_internal_notes.sql ----------

-- =====================================================================
-- Helios Platform Layer Migration: Add internal_notes to inferred_schema
-- =====================================================================

USE CATALOG helios;
USE SCHEMA platform;

ALTER TABLE helios.platform.inferred_schema 
ADD COLUMN IF NOT EXISTS internal_notes STRING 
COMMENT 'Optional internal reviewer notes recorded during schema confirmation';

-- ---------- END: platform/10_alter_inferred_schema_internal_notes.sql ----------


-- ---------- START: platform/11_support_messages.sql ----------

-- =====================================================================
-- Helios Platform Layer: Support Messages & Update Requests
-- =====================================================================

USE CATALOG helios;
USE SCHEMA platform;

CREATE TABLE IF NOT EXISTS helios.platform.support_messages (
  message_id BIGINT GENERATED ALWAYS AS IDENTITY,
  tenant_id BIGINT NOT NULL COMMENT 'Foreign key to platform.tenants representing the tenant context',
  from_user_id BIGINT NOT NULL COMMENT 'Foreign key to platform.users for the sender (SMB Owner)',
  to_user_id BIGINT NOT NULL COMMENT 'Foreign key to platform.users for the routed recipient (Team Member or fallback Admin)',
  message STRING NOT NULL COMMENT 'Content of the support or status update request',
  message_source STRING NOT NULL DEFAULT 'smb_owner' COMMENT 'Source role of message sender: smb_owner or team_member',
  status STRING NOT NULL DEFAULT 'open' COMMENT 'Resolution state: open, resolved',
  created_at TIMESTAMP NOT NULL DEFAULT current_timestamp() COMMENT 'Timestamp when the message was sent',
  resolved_at TIMESTAMP COMMENT 'Timestamp when the message was marked resolved',
  CONSTRAINT pk_support_messages PRIMARY KEY (message_id)
)
USING DELTA
TBLPROPERTIES (
  'delta.feature.allowColumnDefaults' = 'supported',
  'delta.autoOptimize.optimizeWrite' = 'true',
  'delta.autoOptimize.autoCompact' = 'true'
)
COMMENT 'Contact and request update messages between SMB Owners and assigned Team Members or Admins';

-- ---------- END: platform/11_support_messages.sql ----------


-- ---------- START: platform/12_alter_support_messages_message_source.sql ----------

-- =====================================================================
-- Helios Platform Layer Migration: Add message_source to support_messages
-- =====================================================================

USE CATALOG helios;
USE SCHEMA platform;

ALTER TABLE helios.platform.support_messages 
ADD COLUMN IF NOT EXISTS message_source STRING DEFAULT 'smb_owner'
COMMENT 'Source role of message sender: smb_owner or team_member';

-- ---------- END: platform/12_alter_support_messages_message_source.sql ----------


-- ---------- START: platform/13_alter_tenants_details.sql ----------

-- =====================================================================
-- Helios Platform Layer Migration: Add Tenant Details & Contact Info
-- Safe, re-runnable DDL script adding extended tenant metadata columns.
-- Uses information_schema checks inside Databricks compound procedural
-- blocks to ensure safe, idempotent execution even if earlier batches
-- were partially applied.
-- =====================================================================

USE CATALOG helios;
USE SCHEMA platform;

-- ---------------------------------------------------------------------
-- 1. Pre-Migration Inspection: Review existing schema via information_schema
-- ---------------------------------------------------------------------
SELECT
  column_name,
  data_type,
  is_nullable,
  comment
FROM helios.information_schema.columns
WHERE table_schema = 'platform'
  AND table_name = 'tenants'
ORDER BY ordinal_position;

-- ---------------------------------------------------------------------
-- 2. Schema Alterations: Add extended tenant columns only if not present
-- ---------------------------------------------------------------------
BEGIN
  -- 1. contact_person_name
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'tenants' AND column_name = 'contact_person_name') = 0 THEN
    ALTER TABLE helios.platform.tenants ADD COLUMNS (
      contact_person_name STRING COMMENT 'Full name of the primary administrative or business contact'
    );
  END IF;

  -- 2. phone_number
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'tenants' AND column_name = 'phone_number') = 0 THEN
    ALTER TABLE helios.platform.tenants ADD COLUMNS (
      phone_number STRING COMMENT 'Primary business phone number'
    );
  END IF;

  -- 3. address_line1
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'tenants' AND column_name = 'address_line1') = 0 THEN
    ALTER TABLE helios.platform.tenants ADD COLUMNS (
      address_line1 STRING COMMENT 'Street address line 1'
    );
  END IF;

  -- 4. address_line2 (nullable)
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'tenants' AND column_name = 'address_line2') = 0 THEN
    ALTER TABLE helios.platform.tenants ADD COLUMNS (
      address_line2 STRING COMMENT 'Suite, unit, floor, or secondary address details (nullable)'
    );
  END IF;

  -- 5. city
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'tenants' AND column_name = 'city') = 0 THEN
    ALTER TABLE helios.platform.tenants ADD COLUMNS (
      city STRING COMMENT 'City or locality of the customer business'
    );
  END IF;

  -- 6. state
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'tenants' AND column_name = 'state') = 0 THEN
    ALTER TABLE helios.platform.tenants ADD COLUMNS (
      state STRING COMMENT 'State, province, or administrative region'
    );
  END IF;

  -- 7. postal_code
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'tenants' AND column_name = 'postal_code') = 0 THEN
    ALTER TABLE helios.platform.tenants ADD COLUMNS (
      postal_code STRING COMMENT 'Postal or ZIP code'
    );
  END IF;

  -- 8. country
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'tenants' AND column_name = 'country') = 0 THEN
    ALTER TABLE helios.platform.tenants ADD COLUMNS (
      country STRING COMMENT 'Country name or standardized country code'
    );
  END IF;

  -- 9. website_url (nullable)
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'tenants' AND column_name = 'website_url') = 0 THEN
    ALTER TABLE helios.platform.tenants ADD COLUMNS (
      website_url STRING COMMENT 'Official company website or eCommerce storefront URL (nullable)'
    );
  END IF;

  -- 10. tax_id (nullable)
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'tenants' AND column_name = 'tax_id') = 0 THEN
    ALTER TABLE helios.platform.tenants ADD COLUMNS (
      tax_id STRING COMMENT 'Tax identification number, EIN, or VAT registration (nullable)'
    );
  END IF;

  -- 11. assigned_team_member_id (nullable)
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'tenants' AND column_name = 'assigned_team_member_id') = 0 THEN
    ALTER TABLE helios.platform.tenants ADD COLUMNS (
      assigned_team_member_id BIGINT COMMENT 'Internal team member (platform.users.user_id) assigned to support this tenant (nullable)'
    );
  END IF;
END;

-- ---------------------------------------------------------------------
-- 3. Post-Migration Verification: Verify all 11 columns in information_schema
-- ---------------------------------------------------------------------
SELECT
  column_name,
  data_type,
  is_nullable,
  comment
FROM helios.information_schema.columns
WHERE table_schema = 'platform'
  AND table_name = 'tenants'
  AND column_name IN (
    'contact_person_name',
    'phone_number',
    'address_line1',
    'address_line2',
    'city',
    'state',
    'postal_code',
    'country',
    'website_url',
    'tax_id',
    'assigned_team_member_id'
  )
ORDER BY ordinal_position;

-- ---------- END: platform/13_alter_tenants_details.sql ----------


-- ---------- START: platform/14_alter_users_staff_details.sql ----------

-- =====================================================================
-- Helios Platform Layer Migration: Add Staff Details & Password Reset Flag
-- Safe, re-runnable DDL script adding staff profile metadata and security
-- columns to platform.users.
-- Uses information_schema checks inside a Databricks compound procedural
-- block to ensure safe, idempotent execution even if partially applied.
-- =====================================================================

USE CATALOG helios;
USE SCHEMA platform;

-- ---------------------------------------------------------------------
-- 1. Pre-Migration Inspection: Review existing schema via information_schema
-- ---------------------------------------------------------------------
SELECT
  column_name,
  data_type,
  is_nullable,
  column_default,
  comment
FROM helios.information_schema.columns
WHERE table_schema = 'platform'
  AND table_name = 'users'
ORDER BY ordinal_position;

-- ---------------------------------------------------------------------
-- 2. Schema Alterations: Add staff columns only if not already present
-- ---------------------------------------------------------------------
BEGIN
  -- 1. phone_number (STRING, nullable)
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'users' AND column_name = 'phone_number') = 0 THEN
    ALTER TABLE helios.platform.users ADD COLUMNS (
      phone_number STRING COMMENT 'Staff or user contact phone number (nullable)'
    );
  END IF;

  -- 2. staff_id (STRING, nullable)
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'users' AND column_name = 'staff_id') = 0 THEN
    ALTER TABLE helios.platform.users ADD COLUMNS (
      staff_id STRING COMMENT 'Staff employee identifier or badge ID (nullable)'
    );
  END IF;

  -- 3. designation (STRING, nullable)
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'users' AND column_name = 'designation') = 0 THEN
    ALTER TABLE helios.platform.users ADD COLUMNS (
      designation STRING COMMENT 'Staff job title or organizational role designation (nullable)'
    );
  END IF;

  -- 4. must_change_password (BOOLEAN, default false)
  -- Note: Delta tables require adding column first, then setting default via ALTER COLUMN
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'users' AND column_name = 'must_change_password') = 0 THEN
    ALTER TABLE helios.platform.users ADD COLUMNS (
      must_change_password BOOLEAN COMMENT 'Flag indicating if user must reset password on next login'
    );
    ALTER TABLE helios.platform.users ALTER COLUMN must_change_password SET DEFAULT false;
  END IF;
END;

-- ---------------------------------------------------------------------
-- 3. Post-Migration Verification: Verify all 4 columns in information_schema
-- ---------------------------------------------------------------------
SELECT
  column_name,
  data_type,
  is_nullable,
  column_default,
  comment
FROM helios.information_schema.columns
WHERE table_schema = 'platform'
  AND table_name = 'users'
  AND column_name IN (
    'phone_number',
    'staff_id',
    'designation',
    'must_change_password'
  )
ORDER BY ordinal_position;

-- ---------- END: platform/14_alter_users_staff_details.sql ----------


-- ---------- START: platform/15_alter_users_security.sql ----------

-- =====================================================================
-- Helios Platform Layer Migration: Add User Security & Lockout Columns
-- Safe, re-runnable DDL script adding security and lockout tracking columns
-- to platform.users.
-- =====================================================================

USE CATALOG helios;
USE SCHEMA platform;

-- 1. Ensure table properties support column defaults
ALTER TABLE helios.platform.users SET TBLPROPERTIES ('delta.feature.allowColumnDefaults' = 'supported');

-- 2. Add security columns only if not already present
BEGIN
  -- last_login_at (TIMESTAMP)
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'users' AND column_name = 'last_login_at') = 0 THEN
    ALTER TABLE helios.platform.users ADD COLUMNS (
      last_login_at TIMESTAMP COMMENT 'Timestamp of last successful user authentication'
    );
  END IF;

  -- failed_login_count (INT default 0)
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'users' AND column_name = 'failed_login_count') = 0 THEN
    ALTER TABLE helios.platform.users ADD COLUMNS (
      failed_login_count INT COMMENT 'Count of consecutive failed login attempts'
    );
    ALTER TABLE helios.platform.users ALTER COLUMN failed_login_count SET DEFAULT 0;
  END IF;

  -- locked_until (TIMESTAMP)
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'users' AND column_name = 'locked_until') = 0 THEN
    ALTER TABLE helios.platform.users ADD COLUMNS (
      locked_until TIMESTAMP COMMENT 'Timestamp until which user account is locked due to repeated failed logins'
    );
  END IF;

  -- password_changed_at (TIMESTAMP)
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'users' AND column_name = 'password_changed_at') = 0 THEN
    ALTER TABLE helios.platform.users ADD COLUMNS (
      password_changed_at TIMESTAMP COMMENT 'Timestamp of most recent password modification'
    );
  END IF;
END;

-- 3. Backfill default failed_login_count for existing user rows
UPDATE helios.platform.users SET failed_login_count = 0 WHERE failed_login_count IS NULL;

-- ---------- END: platform/15_alter_users_security.sql ----------


-- ---------- START: platform/16_alter_pending_uploads_review.sql ----------

-- =====================================================================
-- Helios Platform Layer Migration: Add Review & Decision Tracking
-- Safe, re-runnable DDL script adding review decision and hash columns
-- to platform.pending_uploads.
-- =====================================================================

USE CATALOG helios;
USE SCHEMA platform;

BEGIN
  -- file_hash (STRING)
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'pending_uploads' AND column_name = 'file_hash') = 0 THEN
    ALTER TABLE helios.platform.pending_uploads ADD COLUMNS (
      file_hash STRING COMMENT 'Cryptographic hash (e.g. SHA-256) of uploaded raw file'
    );
  END IF;

  -- decision (STRING: 'approved'/'rejected')
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'pending_uploads' AND column_name = 'decision') = 0 THEN
    ALTER TABLE helios.platform.pending_uploads ADD COLUMNS (
      decision STRING COMMENT 'Review decision: approved or rejected'
    );
  END IF;

  -- decision_reason (STRING)
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'pending_uploads' AND column_name = 'decision_reason') = 0 THEN
    ALTER TABLE helios.platform.pending_uploads ADD COLUMNS (
      decision_reason STRING COMMENT 'Explanation or reviewer justification for review decision'
    );
  END IF;

  -- decided_by (BIGINT)
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'pending_uploads' AND column_name = 'decided_by') = 0 THEN
    ALTER TABLE helios.platform.pending_uploads ADD COLUMNS (
      decided_by BIGINT COMMENT 'Foreign key to platform.users for reviewer who decided upload'
    );
  END IF;

  -- decided_at (TIMESTAMP)
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'pending_uploads' AND column_name = 'decided_at') = 0 THEN
    ALTER TABLE helios.platform.pending_uploads ADD COLUMNS (
      decided_at TIMESTAMP COMMENT 'Timestamp when review decision was recorded'
    );
  END IF;
END;

-- ---------- END: platform/16_alter_pending_uploads_review.sql ----------


-- ---------- START: platform/17_alter_pipeline_status_lifecycle.sql ----------

-- =====================================================================
-- Helios Platform Layer Migration: Add Pipeline Execution Lifecycle Columns
-- Safe, re-runnable DDL script adding heartbeat, failure diagnostics,
-- cancellation flags, and updated status lifecycle to platform.pipeline_status.
-- =====================================================================

USE CATALOG helios;
USE SCHEMA platform;

-- 1. Ensure table properties support column defaults
ALTER TABLE helios.platform.pipeline_status SET TBLPROPERTIES ('delta.feature.allowColumnDefaults' = 'supported');

-- 2. Drop any check constraint if present to allow new status lifecycle states
ALTER TABLE helios.platform.pipeline_status DROP CONSTRAINT IF EXISTS chk_pipeline_status_status;

-- 3. Add lifecycle and diagnostic columns only if not already present
BEGIN
  -- last_heartbeat_at (TIMESTAMP)
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'pipeline_status' AND column_name = 'last_heartbeat_at') = 0 THEN
    ALTER TABLE helios.platform.pipeline_status ADD COLUMNS (
      last_heartbeat_at TIMESTAMP COMMENT 'Timestamp of latest worker heartbeat during pipeline execution'
    );
  END IF;

  -- failed_stage (STRING)
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'pipeline_status' AND column_name = 'failed_stage') = 0 THEN
    ALTER TABLE helios.platform.pipeline_status ADD COLUMNS (
      failed_stage STRING COMMENT 'Stage where pipeline execution failed'
    );
  END IF;

  -- failure_message (STRING)
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'pipeline_status' AND column_name = 'failure_message') = 0 THEN
    ALTER TABLE helios.platform.pipeline_status ADD COLUMNS (
      failure_message STRING COMMENT 'Detailed error message or exception summary for pipeline failure'
    );
  END IF;

  -- failure_next_step (STRING)
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'pipeline_status' AND column_name = 'failure_next_step') = 0 THEN
    ALTER TABLE helios.platform.pipeline_status ADD COLUMNS (
      failure_next_step STRING COMMENT 'Recommended remediation or next step for pipeline failure'
    );
  END IF;

  -- cancel_requested (BOOLEAN default false)
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'pipeline_status' AND column_name = 'cancel_requested') = 0 THEN
    ALTER TABLE helios.platform.pipeline_status ADD COLUMNS (
      cancel_requested BOOLEAN COMMENT 'Flag indicating if operator requested cancellation'
    );
    ALTER TABLE helios.platform.pipeline_status ALTER COLUMN cancel_requested SET DEFAULT false;
  END IF;

  -- cancelled_by (BIGINT)
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'pipeline_status' AND column_name = 'cancelled_by') = 0 THEN
    ALTER TABLE helios.platform.pipeline_status ADD COLUMNS (
      cancelled_by BIGINT COMMENT 'Foreign key to platform.users who requested cancellation'
    );
  END IF;

  -- started_at (TIMESTAMP)
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'pipeline_status' AND column_name = 'started_at') = 0 THEN
    ALTER TABLE helios.platform.pipeline_status ADD COLUMNS (
      started_at TIMESTAMP COMMENT 'Execution start timestamp'
    );
  END IF;

  -- finished_at (TIMESTAMP)
  IF (SELECT count(*) FROM helios.information_schema.columns 
      WHERE table_schema = 'platform' AND table_name = 'pipeline_status' AND column_name = 'finished_at') = 0 THEN
    ALTER TABLE helios.platform.pipeline_status ADD COLUMNS (
      finished_at TIMESTAMP COMMENT 'Execution termination timestamp'
    );
  END IF;
END;

-- 4. Update status column documentation to reflect full lifecycle state model:
-- ingesting, pending_review, running, success, failed, rejected, cancelled, stalled
ALTER TABLE helios.platform.pipeline_status ALTER COLUMN status COMMENT 'Processing state: ingesting, pending_review, running, success, failed, rejected, cancelled, stalled';

-- ---------- END: platform/17_alter_pipeline_status_lifecycle.sql ----------


-- ---------- START: meta/01_etl_audit_log.sql ----------

-- =====================================================================
-- Helios Meta Layer: ETL Pipeline Execution Audit Log
-- =====================================================================

USE CATALOG helios;
USE SCHEMA meta;

CREATE TABLE IF NOT EXISTS helios.meta.etl_audit_log (
  log_id BIGINT GENERATED ALWAYS AS IDENTITY,
  batch_id STRING NOT NULL COMMENT 'Pipeline execution batch identifier UUID',
  stage STRING NOT NULL COMMENT 'ETL pipeline stage: bronze_ingest, silver_clean, gold_transform',
  row_count BIGINT COMMENT 'Number of rows processed during this stage execution',
  status STRING NOT NULL COMMENT 'Stage status: started, in_progress, completed, failed',
  started_at TIMESTAMP NOT NULL DEFAULT current_timestamp() COMMENT 'Execution start timestamp',
  completed_at TIMESTAMP COMMENT 'Execution termination or success timestamp',
  error_message STRING COMMENT 'Detailed error message and failure stack if execution failed',
  CONSTRAINT pk_etl_audit_log PRIMARY KEY (log_id)
)
USING DELTA
TBLPROPERTIES (
  'delta.feature.allowColumnDefaults' = 'supported',
  'delta.autoOptimize.optimizeWrite' = 'true',
  'delta.autoOptimize.autoCompact' = 'true'
)
COMMENT 'Audit history recording start, completion, row volumes, and errors across pipeline stages';

-- ---------- END: meta/01_etl_audit_log.sql ----------


-- ---------- START: meta/02_data_quality_log.sql ----------

-- =====================================================================
-- Helios Meta Layer: Data Quality Validation Log
-- =====================================================================

USE CATALOG helios;
USE SCHEMA meta;

CREATE TABLE IF NOT EXISTS helios.meta.data_quality_log (
  log_id BIGINT GENERATED ALWAYS AS IDENTITY,
  batch_id STRING NOT NULL COMMENT 'Pipeline execution batch identifier UUID',
  tenant_id BIGINT NOT NULL COMMENT 'Foreign key to platform.tenants representing the dataset owner',
  table_name STRING NOT NULL COMMENT 'Target Delta table where data quality check failed (e.g. silver.orders_clean)',
  row_identifier STRING COMMENT 'Business primary key or unique identifier of the malformed record (e.g. order_id)',
  rejection_reason STRING NOT NULL COMMENT 'Detailed explanation of why record was rejected or flagged (e.g. null_total, invalid_date)',
  logged_at TIMESTAMP NOT NULL DEFAULT current_timestamp() COMMENT 'Timestamp when validation failure was detected and logged',
  CONSTRAINT pk_data_quality_log PRIMARY KEY (log_id)
)
USING DELTA
TBLPROPERTIES (
  'delta.feature.allowColumnDefaults' = 'supported',
  'delta.autoOptimize.optimizeWrite' = 'true',
  'delta.autoOptimize.autoCompact' = 'true'
)
COMMENT 'Records row-level data quality rejections, validation rule failures, and schema anomalies';

-- ---------- END: meta/02_data_quality_log.sql ----------


-- ---------- START: meta/03_audit_trail.sql ----------

-- =====================================================================
-- Helios Meta Layer: Administrative and Operational Audit Trail
-- Safe, re-runnable DDL creating meta.audit_trail
-- =====================================================================

USE CATALOG helios;
USE SCHEMA meta;

CREATE TABLE IF NOT EXISTS helios.meta.audit_trail (
  audit_id BIGINT GENERATED ALWAYS AS IDENTITY,
  occurred_at TIMESTAMP NOT NULL DEFAULT current_timestamp() COMMENT 'Audit event occurrence timestamp',
  actor_user_id BIGINT COMMENT 'Foreign key to platform.users for actor triggering event',
  actor_role STRING COMMENT 'Role of actor: admin, team_member, smb_owner, system',
  action STRING NOT NULL COMMENT 'Audited action descriptor (e.g. upload_approved, upload_rejected, run_cancelled)',
  tenant_id BIGINT COMMENT 'Foreign key to platform.tenants associated with action',
  batch_id STRING COMMENT 'Optional pipeline execution batch UUID',
  reason STRING COMMENT 'User-provided justification or system reason for action',
  details_json STRING COMMENT 'JSON string containing event payload, metadata, or state diffs',
  CONSTRAINT pk_audit_trail PRIMARY KEY (audit_id)
)
USING DELTA
TBLPROPERTIES (
  'delta.feature.allowColumnDefaults' = 'supported',
  'delta.autoOptimize.optimizeWrite' = 'true',
  'delta.autoOptimize.autoCompact' = 'true'
)
COMMENT 'Immutable audit trail capturing administrative, review, and pipeline operational actions';

-- ---------- END: meta/03_audit_trail.sql ----------


-- ---------- START: bronze/01_raw_orders.sql ----------

-- =====================================================================
-- Helios Bronze Layer: Raw Orders Ingestion Table
-- Append-Only Raw Landing Zone for Tenant Orders
-- =====================================================================

USE CATALOG helios;
USE SCHEMA bronze;

CREATE TABLE IF NOT EXISTS helios.bronze.raw_orders (
  raw_id BIGINT GENERATED ALWAYS AS IDENTITY,
  tenant_id BIGINT NOT NULL COMMENT 'Foreign key to platform.tenants representing data owner',
  batch_id STRING NOT NULL COMMENT 'Unique pipeline ingestion batch UUID',
  source_type STRING NOT NULL COMMENT 'Source channel: upload, db_connection',
  raw_row_json STRING NOT NULL COMMENT 'Immutable raw JSON representation of the incoming row payload',
  uploaded_at TIMESTAMP NOT NULL DEFAULT current_timestamp() COMMENT 'Landing timestamp into bronze storage',
  CONSTRAINT pk_raw_orders PRIMARY KEY (raw_id)
)
USING DELTA
PARTITIONED BY (tenant_id)
TBLPROPERTIES (
  'delta.feature.allowColumnDefaults' = 'supported',
  'delta.autoOptimize.optimizeWrite' = 'true',
  'delta.autoOptimize.autoCompact' = 'true'
)
COMMENT 'Raw immutable landing zone for ingested order payloads (source_type: upload, db_connection)';

-- ---------- END: bronze/01_raw_orders.sql ----------


-- ---------- START: bronze/02_raw_shipping.sql ----------

-- =====================================================================
-- Helios Bronze Layer: Raw Shipping Ingestion Table
-- Append-Only Raw Landing Zone for Tenant Shipping & Fulfillment
-- =====================================================================

USE CATALOG helios;
USE SCHEMA bronze;

CREATE TABLE IF NOT EXISTS helios.bronze.raw_shipping (
  raw_id BIGINT GENERATED ALWAYS AS IDENTITY,
  tenant_id BIGINT NOT NULL COMMENT 'Foreign key to platform.tenants representing data owner',
  batch_id STRING NOT NULL COMMENT 'Unique pipeline ingestion batch UUID',
  source_type STRING NOT NULL COMMENT 'Source channel: upload, db_connection',
  raw_row_json STRING NOT NULL COMMENT 'Immutable raw JSON representation of the incoming shipping payload',
  uploaded_at TIMESTAMP NOT NULL DEFAULT current_timestamp() COMMENT 'Landing timestamp into bronze storage',
  CONSTRAINT pk_raw_shipping PRIMARY KEY (raw_id)
)
USING DELTA
PARTITIONED BY (tenant_id)
TBLPROPERTIES (
  'delta.feature.allowColumnDefaults' = 'supported',
  'delta.autoOptimize.optimizeWrite' = 'true',
  'delta.autoOptimize.autoCompact' = 'true'
)
COMMENT 'Raw immutable landing zone for ingested shipping and fulfillment payloads (source_type: upload, db_connection)';

-- ---------- END: bronze/02_raw_shipping.sql ----------


-- ---------- START: silver/01_orders_clean.sql ----------

-- =====================================================================
-- Helios Silver Layer: Cleansed & Validated Orders Table
-- Conformed Transactional Layer with Validation Flags
-- =====================================================================

USE CATALOG helios;
USE SCHEMA silver;

CREATE TABLE IF NOT EXISTS helios.silver.orders_clean (
  clean_order_id BIGINT GENERATED ALWAYS AS IDENTITY,
  tenant_id BIGINT NOT NULL COMMENT 'Foreign key to platform.tenants representing data owner',
  batch_id STRING NOT NULL COMMENT 'Ingestion batch UUID linking back to bronze stage',
  order_id STRING NOT NULL COMMENT 'Business order identifier from source system (e.g. Shopify, ERP)',
  customer_id STRING COMMENT 'Source system customer identifier or email reference',
  product_id STRING COMMENT 'Source system SKU or product reference',
  order_date TIMESTAMP COMMENT 'Parsed and standardized order timestamp (UTC)',
  quantity INT COMMENT 'Units ordered in line item',
  unit_price DECIMAL(18, 4) COMMENT 'Base unit price in tenant primary currency',
  total DECIMAL(18, 4) COMMENT 'Net line item amount after discount',
  discount DECIMAL(18, 4) COMMENT 'Discount applied to the line item amount',
  is_valid BOOLEAN NOT NULL DEFAULT true COMMENT 'Flag indicating if record passed all schema and range validations',
  rejection_reason STRING COMMENT 'Validation failure rationale if is_valid is false',
  processed_at TIMESTAMP NOT NULL DEFAULT current_timestamp() COMMENT 'Timestamp when bronze record was transformed into silver',
  CONSTRAINT pk_orders_clean PRIMARY KEY (clean_order_id)
)
USING DELTA
PARTITIONED BY (tenant_id)
TBLPROPERTIES (
  'delta.feature.allowColumnDefaults' = 'supported',
  'delta.autoOptimize.optimizeWrite' = 'true',
  'delta.autoOptimize.autoCompact' = 'true'
)
COMMENT 'Sanitized, validated, and typed order line items ready for gold dimension and fact loading';

-- ---------- END: silver/01_orders_clean.sql ----------


-- ---------- START: silver/02_shipping_clean.sql ----------

-- =====================================================================
-- Helios Silver Layer: Cleansed & Validated Shipping Table
-- Conformed Logistics Layer with Timeliness Calculations
-- =====================================================================

USE CATALOG helios;
USE SCHEMA silver;

CREATE TABLE IF NOT EXISTS helios.silver.shipping_clean (
  clean_shipping_id BIGINT GENERATED ALWAYS AS IDENTITY,
  tenant_id BIGINT NOT NULL COMMENT 'Foreign key to platform.tenants representing data owner',
  batch_id STRING NOT NULL COMMENT 'Ingestion batch UUID linking back to bronze stage',
  order_id STRING NOT NULL COMMENT 'Source order reference matching silver.orders_clean.order_id',
  shipping_mode STRING COMMENT 'Delivery method (Standard, Express, Next Day, Freight)',
  delivery_status STRING COMMENT 'Current shipment status (Delivered, In Transit, Returned, Cancelled)',
  scheduled_date TIMESTAMP COMMENT 'Promised or anticipated delivery timestamp',
  actual_date TIMESTAMP COMMENT 'Actual confirmed delivery timestamp',
  shipping_days INT COMMENT 'Calculated elapsed duration in calendar days from dispatch to delivery',
  is_valid BOOLEAN NOT NULL DEFAULT true COMMENT 'Flag indicating if shipping record passed all domain validations',
  rejection_reason STRING COMMENT 'Validation failure rationale if is_valid is false',
  processed_at TIMESTAMP NOT NULL DEFAULT current_timestamp() COMMENT 'Timestamp when bronze record was transformed into silver',
  CONSTRAINT pk_shipping_clean PRIMARY KEY (clean_shipping_id)
)
USING DELTA
PARTITIONED BY (tenant_id)
TBLPROPERTIES (
  'delta.feature.allowColumnDefaults' = 'supported',
  'delta.autoOptimize.optimizeWrite' = 'true',
  'delta.autoOptimize.autoCompact' = 'true'
)
COMMENT 'Sanitized and validated shipping/fulfillment records with standardized dates and delivery status';

-- ---------- END: silver/02_shipping_clean.sql ----------


-- ---------- START: gold/01_dim_date.sql ----------

-- =====================================================================
-- Helios Gold Layer: Conformed Date Dimension
-- =====================================================================

USE CATALOG helios;
USE SCHEMA gold;

CREATE TABLE IF NOT EXISTS helios.gold.dim_date (
  date_id BIGINT NOT NULL COMMENT 'Surrogate date key in YYYYMMDD integer format (e.g. 20260922)',
  full_date DATE NOT NULL COMMENT 'Canonical calendar date value',
  day INT NOT NULL COMMENT 'Day of month (1-31)',
  month INT NOT NULL COMMENT 'Month number (1-12)',
  quarter INT NOT NULL COMMENT 'Calendar quarter (1-4)',
  year INT NOT NULL COMMENT 'Four digit calendar year',
  day_of_week INT NOT NULL COMMENT 'Day of week index (1=Sunday or 1=Monday according to ISO standard)',
  is_weekend BOOLEAN NOT NULL COMMENT 'True if Saturday or Sunday, false otherwise',
  CONSTRAINT pk_dim_date PRIMARY KEY (date_id)
)
USING DELTA
TBLPROPERTIES (
  'delta.autoOptimize.optimizeWrite' = 'true',
  'delta.autoOptimize.autoCompact' = 'true'
)
COMMENT 'Conformed calendar date dimension supporting reporting and drill-down across all tenants';

-- ---------- END: gold/01_dim_date.sql ----------


-- ---------- START: gold/02_dim_product.sql ----------

-- =====================================================================
-- Helios Gold Layer: Tenant-Scoped Product Dimension
-- =====================================================================

USE CATALOG helios;
USE SCHEMA gold;

CREATE TABLE IF NOT EXISTS helios.gold.dim_product (
  product_id BIGINT GENERATED ALWAYS AS IDENTITY,
  tenant_id BIGINT NOT NULL COMMENT 'Foreign key to platform.tenants representing tenant ownership',
  product_name STRING NOT NULL COMMENT 'Standardized product title or SKU label',
  category STRING COMMENT 'Merchandise classification or taxonomy category',
  source_product_ref STRING COMMENT 'Source identifier or external SKU reference code',
  created_at TIMESTAMP NOT NULL DEFAULT current_timestamp() COMMENT 'Timestamp when dimension entity was established',
  updated_at TIMESTAMP NOT NULL DEFAULT current_timestamp() COMMENT 'Timestamp of last entity modification',
  CONSTRAINT pk_dim_product PRIMARY KEY (product_id)
)
USING DELTA
PARTITIONED BY (tenant_id)
TBLPROPERTIES (
  'delta.feature.allowColumnDefaults' = 'supported',
  'delta.autoOptimize.optimizeWrite' = 'true',
  'delta.autoOptimize.autoCompact' = 'true'
)
COMMENT 'Tenant-scoped product dimension containing catalog items and categorization';

-- ---------- END: gold/02_dim_product.sql ----------


-- ---------- START: gold/03_dim_customer.sql ----------

-- =====================================================================
-- Helios Gold Layer: Tenant-Scoped Customer Dimension
-- =====================================================================

USE CATALOG helios;
USE SCHEMA gold;

CREATE TABLE IF NOT EXISTS helios.gold.dim_customer (
  customer_id BIGINT GENERATED ALWAYS AS IDENTITY,
  tenant_id BIGINT NOT NULL COMMENT 'Foreign key to platform.tenants representing tenant ownership',
  customer_name STRING NOT NULL COMMENT 'Consolidated customer name or corporate entity title',
  segment STRING COMMENT 'Market cohort or marketing tier: VIP, Repeat, New, Wholesale, Churned',
  email STRING COMMENT 'Masked or canonical customer contact identifier',
  created_at TIMESTAMP NOT NULL DEFAULT current_timestamp() COMMENT 'Customer dimension establishment timestamp',
  updated_at TIMESTAMP NOT NULL DEFAULT current_timestamp() COMMENT 'Timestamp of last profile update',
  CONSTRAINT pk_dim_customer PRIMARY KEY (customer_id)
)
USING DELTA
PARTITIONED BY (tenant_id)
TBLPROPERTIES (
  'delta.feature.allowColumnDefaults' = 'supported',
  'delta.autoOptimize.optimizeWrite' = 'true',
  'delta.autoOptimize.autoCompact' = 'true'
)
COMMENT 'Tenant-scoped customer dimension providing demographic and behavioral segmentation';

-- ---------- END: gold/03_dim_customer.sql ----------


-- ---------- START: gold/04_dim_shipping_mode.sql ----------

-- =====================================================================
-- Helios Gold Layer: Conformed Shipping Mode Dimension
-- =====================================================================

USE CATALOG helios;
USE SCHEMA gold;

CREATE TABLE IF NOT EXISTS helios.gold.dim_shipping_mode (
  shipping_mode_id BIGINT GENERATED ALWAYS AS IDENTITY,
  mode_name STRING NOT NULL COMMENT 'Standardized shipping channel: Standard Ground, Express Air, Same Day, Freight',
  description STRING COMMENT 'Descriptive SLA or carrier details for the fulfillment method',
  CONSTRAINT pk_dim_shipping_mode PRIMARY KEY (shipping_mode_id)
)
USING DELTA
TBLPROPERTIES (
  'delta.autoOptimize.optimizeWrite' = 'true',
  'delta.autoOptimize.autoCompact' = 'true'
)
COMMENT 'Conformed lookup dimension for standardized logistics and fulfillment modes';

-- ---------- END: gold/04_dim_shipping_mode.sql ----------


-- ---------- START: gold/05_dim_delivery_status.sql ----------

-- =====================================================================
-- Helios Gold Layer: Conformed Delivery Status Dimension
-- =====================================================================

USE CATALOG helios;
USE SCHEMA gold;

CREATE TABLE IF NOT EXISTS helios.gold.dim_delivery_status (
  delivery_status_id BIGINT GENERATED ALWAYS AS IDENTITY,
  status_name STRING NOT NULL COMMENT 'Standardized fulfillment status: Delivered, In Transit, Out for Delivery, Failed, Returned',
  is_terminal BOOLEAN NOT NULL DEFAULT false COMMENT 'True if status represents final lifecycle state (Delivered or Returned)',
  CONSTRAINT pk_dim_delivery_status PRIMARY KEY (delivery_status_id)
)
USING DELTA
TBLPROPERTIES (
  'delta.feature.allowColumnDefaults' = 'supported',
  'delta.autoOptimize.optimizeWrite' = 'true',
  'delta.autoOptimize.autoCompact' = 'true'
)
COMMENT 'Conformed lookup dimension for standardized fulfillment and delivery progress states';

-- ---------- END: gold/05_dim_delivery_status.sql ----------


-- ---------- START: gold/06_fact_orders.sql ----------

-- =====================================================================
-- Helios Gold Layer: Orders Transaction Fact Table
-- Star Schema Central Transaction Grain
-- =====================================================================

USE CATALOG helios;
USE SCHEMA gold;

CREATE TABLE IF NOT EXISTS helios.gold.fact_orders (
  order_line_id BIGINT GENERATED ALWAYS AS IDENTITY,
  tenant_id BIGINT NOT NULL COMMENT 'Foreign key to platform.tenants representing data owner',
  product_id BIGINT NOT NULL COMMENT 'Foreign key to gold.dim_product surrogate key',
  customer_id BIGINT NOT NULL COMMENT 'Foreign key to gold.dim_customer surrogate key',
  date_id BIGINT NOT NULL COMMENT 'Foreign key to gold.dim_date (order placement date in YYYYMMDD)',
  quantity INT NOT NULL COMMENT 'Units purchased in this line item',
  unit_price DECIMAL(18, 4) NOT NULL COMMENT 'Unit sale price at time of purchase',
  discount DECIMAL(18, 4) NOT NULL DEFAULT 0.0000 COMMENT 'Discount amount applied to line total',
  total DECIMAL(18, 4) NOT NULL COMMENT 'Net revenue amount for this line item',
  profit DECIMAL(18, 4) COMMENT 'Calculated gross profit contribution after estimated product cost',
  source_order_id STRING COMMENT 'Natural source system order identifier',
  source_order_line_key STRING COMMENT 'Natural source order line identifier',
  batch_id STRING NOT NULL COMMENT 'Ingestion batch UUID linking through silver and bronze',
  created_at TIMESTAMP NOT NULL DEFAULT current_timestamp() COMMENT 'Record insertion timestamp into gold layer',
  CONSTRAINT pk_fact_orders PRIMARY KEY (order_line_id)
)
USING DELTA
PARTITIONED BY (tenant_id)
TBLPROPERTIES (
  'delta.feature.allowColumnDefaults' = 'supported',
  'delta.autoOptimize.optimizeWrite' = 'true',
  'delta.autoOptimize.autoCompact' = 'true'
)
COMMENT 'Core transactional order line fact table powering revenue, volume, and customer analytics';

-- ---------- END: gold/06_fact_orders.sql ----------


-- ---------- START: gold/07_fact_shipments.sql ----------

-- =====================================================================
-- Helios Gold Layer: Shipments Fact Table
-- Star Schema Fulfillment & Delivery Performance Fact
-- =====================================================================

USE CATALOG helios;
USE SCHEMA gold;

CREATE TABLE IF NOT EXISTS helios.gold.fact_shipments (
  shipment_id BIGINT GENERATED ALWAYS AS IDENTITY,
  tenant_id BIGINT NOT NULL COMMENT 'Foreign key to platform.tenants representing data owner',
  order_line_id BIGINT COMMENT 'Optional foreign key to gold.fact_orders.order_line_id',
  shipping_mode_id BIGINT NOT NULL COMMENT 'Foreign key to gold.dim_shipping_mode surrogate key',
  delivery_status_id BIGINT NOT NULL COMMENT 'Foreign key to gold.dim_delivery_status surrogate key',
  date_id BIGINT NOT NULL COMMENT 'Foreign key to gold.dim_date representing ship or delivery date',
  shipping_days INT COMMENT 'Actual transit duration in calendar days',
  scheduled_days INT COMMENT 'Target or promised delivery duration in days',
  late_flag BOOLEAN NOT NULL DEFAULT false COMMENT 'True if actual delivery exceeded scheduled delivery deadline',
  source_order_id STRING COMMENT 'Natural source order reference',
  source_order_line_key STRING COMMENT 'Natural source order line identifier',
  batch_id STRING NOT NULL COMMENT 'Ingestion batch UUID linking through silver and bronze',
  created_at TIMESTAMP NOT NULL DEFAULT current_timestamp() COMMENT 'Record insertion timestamp into gold layer',
  CONSTRAINT pk_fact_shipments PRIMARY KEY (shipment_id)
)
USING DELTA
PARTITIONED BY (tenant_id)
TBLPROPERTIES (
  'delta.feature.allowColumnDefaults' = 'supported',
  'delta.autoOptimize.optimizeWrite' = 'true',
  'delta.autoOptimize.autoCompact' = 'true'
)
COMMENT 'Shipments and logistics fact table measuring carrier performance and delivery SLA compliance';

-- ---------- END: gold/07_fact_shipments.sql ----------


-- ---------- START: gold/08_fact_orders_daily_summary.sql ----------

-- =====================================================================
-- Helios Gold Layer: Daily Orders Summary Aggregate Fact
-- High-Performance Dashboard Aggregate Table
-- =====================================================================

USE CATALOG helios;
USE SCHEMA gold;

CREATE TABLE IF NOT EXISTS helios.gold.fact_orders_daily_summary (
  tenant_id BIGINT NOT NULL COMMENT 'Foreign key to platform.tenants representing data owner',
  date_id BIGINT NOT NULL COMMENT 'Foreign key to gold.dim_date (calendar date in YYYYMMDD)',
  total_orders BIGINT NOT NULL DEFAULT 0 COMMENT 'Total distinct order transactions completed on this date',
  total_revenue DECIMAL(18, 4) NOT NULL DEFAULT 0.0000 COMMENT 'Aggregate gross revenue earned by tenant on this date',
  avg_order_value DECIMAL(18, 4) NOT NULL DEFAULT 0.0000 COMMENT 'Mean order basket size (total_revenue / total_orders)',
  total_quantity BIGINT NOT NULL DEFAULT 0 COMMENT 'Aggregate physical items ordered across all line items',
  updated_at TIMESTAMP NOT NULL DEFAULT current_timestamp() COMMENT 'Timestamp when daily roll-up summary was last refreshed',
  CONSTRAINT pk_fact_orders_daily_summary PRIMARY KEY (tenant_id, date_id)
)
USING DELTA
PARTITIONED BY (tenant_id)
TBLPROPERTIES (
  'delta.feature.allowColumnDefaults' = 'supported',
  'delta.autoOptimize.optimizeWrite' = 'true',
  'delta.autoOptimize.autoCompact' = 'true'
)
COMMENT 'Pre-aggregated daily sales and order performance roll-up powering client and admin KPI dashboards';

-- ---------- END: gold/08_fact_orders_daily_summary.sql ----------


-- ---------- START: gold/procedures/01_sp_load_dim_date.sql ----------

-- =====================================================================
-- Helios Gold Layer Stored Procedure: Load Date Dimension
-- =====================================================================

USE CATALOG helios;
USE SCHEMA gold;

CREATE OR REPLACE PROCEDURE helios.gold.sp_load_dim_date (
    IN tenant_id_param BIGINT,
    IN batch_id_param STRING
)
LANGUAGE SQL
SQL SECURITY DEFINER
COMMENT 'Merges distinct transaction dates from Silver orders and shipping into gold.dim_date'
AS BEGIN
    MERGE INTO helios.gold.dim_date AS target
    USING (
        WITH extracted_dates AS (
            SELECT to_date(order_date) AS full_date
            FROM helios.silver.orders_clean
            WHERE tenant_id = tenant_id_param 
              AND batch_id = batch_id_param 
              AND is_valid = true 
              AND order_date IS NOT NULL

            UNION

            SELECT to_date(scheduled_date) AS full_date
            FROM helios.silver.shipping_clean
            WHERE tenant_id = tenant_id_param 
              AND batch_id = batch_id_param 
              AND is_valid = true 
              AND scheduled_date IS NOT NULL

            UNION

            SELECT to_date(actual_date) AS full_date
            FROM helios.silver.shipping_clean
            WHERE tenant_id = tenant_id_param 
              AND batch_id = batch_id_param 
              AND is_valid = true 
              AND actual_date IS NOT NULL
        ),
        distinct_dates AS (
            SELECT DISTINCT full_date
            FROM extracted_dates
            WHERE full_date IS NOT NULL
        )
        SELECT
            cast(date_format(full_date, 'yyyyMMdd') AS bigint) AS date_id,
            full_date,
            day(full_date) AS day,
            month(full_date) AS month,
            quarter(full_date) AS quarter,
            year(full_date) AS year,
            dayofweek(full_date) AS day_of_week,
            CASE WHEN dayofweek(full_date) IN (1, 7) THEN true ELSE false END AS is_weekend
        FROM distinct_dates
    ) AS source
    ON target.date_id = source.date_id
    WHEN NOT MATCHED THEN
        INSERT (date_id, full_date, day, month, quarter, year, day_of_week, is_weekend)
        VALUES (source.date_id, source.full_date, source.day, source.month, source.quarter, source.year, source.day_of_week, source.is_weekend);
END;

-- ---------- END: gold/procedures/01_sp_load_dim_date.sql ----------


-- ---------- START: gold/procedures/02_sp_load_dim_product.sql ----------

-- =====================================================================
-- Helios Gold Layer Stored Procedure: Load Product Dimension
-- =====================================================================

USE CATALOG helios;
USE SCHEMA gold;

CREATE OR REPLACE PROCEDURE helios.gold.sp_load_dim_product (
    IN tenant_id_param BIGINT,
    IN batch_id_param STRING
)
LANGUAGE SQL
SQL SECURITY DEFINER
COMMENT 'Performs tenant-scoped upsert of distinct products from Silver orders into gold.dim_product'
AS BEGIN
    MERGE INTO helios.gold.dim_product AS target
    USING (
        SELECT 
            tenant_id,
            product_id AS source_product_ref,
            coalesce(product_name, product_id, 'UNKNOWN_SKU') AS product_name,
            coalesce(category, 'General') AS category
        FROM (
            SELECT DISTINCT 
                tenant_id, 
                product_id,
                product_name,
                category
            FROM helios.silver.orders_clean
            WHERE tenant_id = tenant_id_param 
              AND batch_id = batch_id_param 
              AND is_valid = true 
              AND product_id IS NOT NULL 
              AND trim(product_id) <> ''
        )
    ) AS source
    ON target.tenant_id = source.tenant_id 
   AND target.source_product_ref = source.source_product_ref
    WHEN MATCHED AND (target.product_name <> source.product_name OR target.category <> source.category OR target.product_name IS NULL OR target.category IS NULL) THEN
        UPDATE SET 
            target.product_name = source.product_name,
            target.category = source.category,
            target.updated_at = current_timestamp()
    WHEN NOT MATCHED THEN
        INSERT (tenant_id, product_name, category, source_product_ref, created_at, updated_at)
        VALUES (source.tenant_id, source.product_name, source.category, source.source_product_ref, current_timestamp(), current_timestamp());
END;

-- ---------- END: gold/procedures/02_sp_load_dim_product.sql ----------


-- ---------- START: gold/procedures/03_sp_load_dim_customer.sql ----------

-- =====================================================================
-- Helios Gold Layer Stored Procedure: Load Customer Dimension
-- =====================================================================

USE CATALOG helios;
USE SCHEMA gold;

CREATE OR REPLACE PROCEDURE helios.gold.sp_load_dim_customer (
    IN tenant_id_param BIGINT,
    IN batch_id_param STRING
)
LANGUAGE SQL
SQL SECURITY DEFINER
COMMENT 'Performs tenant-scoped upsert of distinct customers from Silver orders into gold.dim_customer'
AS BEGIN
    MERGE INTO helios.gold.dim_customer AS target
    USING (
        SELECT 
            tenant_id,
            coalesce(customer_name, CASE 
                WHEN customer_id LIKE '%@%' THEN split(customer_id, '@')[0]
                ELSE customer_id 
            END) AS customer_name,
            coalesce(segment, 'Consumer') AS segment,
            CASE 
                WHEN customer_id LIKE '%@%' THEN lower(trim(customer_id))
                ELSE NULL 
            END AS email,
            customer_id AS source_customer_ref
        FROM (
            SELECT DISTINCT 
                tenant_id, 
                customer_id,
                customer_name,
                segment
            FROM helios.silver.orders_clean
            WHERE tenant_id = tenant_id_param 
              AND batch_id = batch_id_param 
              AND is_valid = true 
              AND customer_id IS NOT NULL 
              AND trim(customer_id) <> ''
        )
    ) AS source
    ON target.tenant_id = source.tenant_id 
   AND (
        (source.email IS NOT NULL AND target.email = source.email)
        OR (target.customer_name = source.source_customer_ref)
   )
    WHEN MATCHED AND (target.customer_name <> source.customer_name OR target.segment <> source.segment OR (target.email IS NULL AND source.email IS NOT NULL)) THEN
        UPDATE SET 
            target.customer_name = coalesce(source.customer_name, target.customer_name),
            target.segment = coalesce(source.segment, target.segment),
            target.email = coalesce(source.email, target.email),
            target.updated_at = current_timestamp()
    WHEN NOT MATCHED THEN
        INSERT (tenant_id, customer_name, segment, email, created_at, updated_at)
        VALUES (source.tenant_id, source.customer_name, source.segment, source.email, current_timestamp(), current_timestamp());
END;

-- ---------- END: gold/procedures/03_sp_load_dim_customer.sql ----------


-- ---------- START: gold/procedures/04_sp_load_dim_shipping_mode.sql ----------

-- =====================================================================
-- Helios Gold Layer Stored Procedure: Load Shipping Mode Dimension
-- =====================================================================

USE CATALOG helios;
USE SCHEMA gold;

CREATE OR REPLACE PROCEDURE helios.gold.sp_load_dim_shipping_mode (
    IN tenant_id_param BIGINT,
    IN batch_id_param STRING
)
LANGUAGE SQL
SQL SECURITY DEFINER
COMMENT 'Merges distinct fulfillment shipping modes from Silver shipping into gold.dim_shipping_mode'
AS BEGIN
    MERGE INTO helios.gold.dim_shipping_mode AS target
    USING (
        SELECT DISTINCT 
            coalesce(trim(shipping_mode), 'Standard') AS mode_name,
            concat('Logistics fulfillment channel: ', coalesce(trim(shipping_mode), 'Standard')) AS description
        FROM helios.silver.shipping_clean
        WHERE tenant_id = tenant_id_param 
          AND batch_id = batch_id_param 
          AND is_valid = true 
          AND shipping_mode IS NOT NULL 
          AND trim(shipping_mode) <> ''
    ) AS source
    ON lower(target.mode_name) = lower(source.mode_name)
    WHEN NOT MATCHED THEN
        INSERT (mode_name, description)
        VALUES (source.mode_name, source.description);
END;

-- ---------- END: gold/procedures/04_sp_load_dim_shipping_mode.sql ----------


-- ---------- START: gold/procedures/05_sp_load_dim_delivery_status.sql ----------

-- =====================================================================
-- Helios Gold Layer Stored Procedure: Load Delivery Status Dimension
-- =====================================================================

USE CATALOG helios;
USE SCHEMA gold;

CREATE OR REPLACE PROCEDURE helios.gold.sp_load_dim_delivery_status (
    IN tenant_id_param BIGINT,
    IN batch_id_param STRING
)
LANGUAGE SQL
SQL SECURITY DEFINER
COMMENT 'Merges distinct delivery statuses from Silver shipping into gold.dim_delivery_status'
AS BEGIN
    MERGE INTO helios.gold.dim_delivery_status AS target
    USING (
        SELECT DISTINCT 
            coalesce(trim(delivery_status), 'Unknown') AS status_name,
            CASE 
                WHEN lower(trim(delivery_status)) IN ('delivered', 'returned', 'cancelled') THEN true
                ELSE false 
            END AS is_terminal
        FROM helios.silver.shipping_clean
        WHERE tenant_id = tenant_id_param 
          AND batch_id = batch_id_param 
          AND is_valid = true 
          AND delivery_status IS NOT NULL 
          AND trim(delivery_status) <> ''
    ) AS source
    ON lower(target.status_name) = lower(source.status_name)
    WHEN MATCHED AND target.is_terminal <> source.is_terminal THEN
        UPDATE SET target.is_terminal = source.is_terminal
    WHEN NOT MATCHED THEN
        INSERT (status_name, is_terminal)
        VALUES (source.status_name, source.is_terminal);
END;

-- ---------- END: gold/procedures/05_sp_load_dim_delivery_status.sql ----------


-- ---------- START: gold/procedures/06_sp_load_fact_orders.sql ----------

-- =====================================================================
-- Helios Gold Layer Stored Procedure: Load Orders Fact Table
-- =====================================================================

USE CATALOG helios;
USE SCHEMA gold;

CREATE OR REPLACE PROCEDURE helios.gold.sp_load_fact_orders (
    IN tenant_id_param BIGINT,
    IN batch_id_param STRING
)
LANGUAGE SQL
SQL SECURITY DEFINER
COMMENT 'Transforms validated Silver orders into gold.fact_orders via MERGE on (tenant_id, source_order_line_key)'
AS BEGIN
    MERGE INTO helios.gold.fact_orders AS target
    USING (
        SELECT
            s.tenant_id,
            coalesce(p.product_id, 0) AS product_id,
            coalesce(c.customer_id, 0) AS customer_id,
            coalesce(d.date_id, cast(date_format(s.order_date, 'yyyyMMdd') AS bigint)) AS date_id,
            coalesce(s.quantity, 1) AS quantity,
            coalesce(s.unit_price, 0.0000) AS unit_price,
            coalesce(s.discount, 0.0000) AS discount,
            coalesce(s.total, 0.0000) AS total,
            -- Calculate gross profit contribution (uses actual profit from silver, or fallback 30% baseline)
            coalesce(s.profit, round(coalesce(s.total, 0.0000) * 0.30, 4)) AS profit,
            s.order_id AS source_order_id,
            CASE 
                WHEN s.product_id IS NOT NULL AND trim(s.product_id) != '' 
                THEN concat(s.order_id, '_', s.product_id)
                ELSE s.order_id 
            END AS source_order_line_key,
            s.batch_id,
            current_timestamp() AS created_at
        FROM helios.silver.orders_clean s
        LEFT JOIN helios.gold.dim_product p
          ON p.tenant_id = s.tenant_id
         AND p.source_product_ref = s.product_id
        LEFT JOIN helios.gold.dim_customer c
          ON c.tenant_id = s.tenant_id
         AND (
              (s.customer_id LIKE '%@%' AND c.email = lower(trim(s.customer_id)))
              OR (c.customer_name = s.customer_name AND coalesce(c.segment, 'Consumer') = coalesce(s.segment, 'Consumer'))
              OR c.customer_name = s.customer_name
              OR c.customer_name = s.customer_id
         )
        LEFT JOIN helios.gold.dim_date d
          ON d.date_id = cast(date_format(s.order_date, 'yyyyMMdd') AS bigint)
        WHERE s.tenant_id = tenant_id_param
          AND s.batch_id = batch_id_param
          AND s.is_valid = true
        QUALIFY row_number() OVER (
            PARTITION BY s.tenant_id, 
                         CASE 
                             WHEN s.product_id IS NOT NULL AND trim(s.product_id) != '' 
                             THEN concat(s.order_id, '_', s.product_id)
                             ELSE s.order_id 
                         END
            ORDER BY s.processed_at DESC
        ) = 1
    ) AS source
    ON target.tenant_id = source.tenant_id
   AND target.source_order_line_key = source.source_order_line_key
    WHEN MATCHED THEN
        UPDATE SET
            target.product_id = source.product_id,
            target.customer_id = source.customer_id,
            target.date_id = source.date_id,
            target.quantity = source.quantity,
            target.unit_price = source.unit_price,
            target.discount = source.discount,
            target.total = source.total,
            target.profit = source.profit,
            target.source_order_id = source.source_order_id,
            target.batch_id = source.batch_id,
            target.created_at = source.created_at
    WHEN NOT MATCHED THEN
        INSERT (
            tenant_id,
            product_id,
            customer_id,
            date_id,
            quantity,
            unit_price,
            discount,
            total,
            profit,
            source_order_id,
            source_order_line_key,
            batch_id,
            created_at
        )
        VALUES (
            source.tenant_id,
            source.product_id,
            source.customer_id,
            source.date_id,
            source.quantity,
            source.unit_price,
            source.discount,
            source.total,
            source.profit,
            source.source_order_id,
            source.source_order_line_key,
            source.batch_id,
            source.created_at
        );
END;

-- ---------- END: gold/procedures/06_sp_load_fact_orders.sql ----------


-- ---------- START: gold/procedures/07_sp_load_fact_shipments.sql ----------

-- =====================================================================
-- Helios Gold Layer Stored Procedure: Load Shipments Fact Table
-- =====================================================================

USE CATALOG helios;
USE SCHEMA gold;

CREATE OR REPLACE PROCEDURE helios.gold.sp_load_fact_shipments (
    IN tenant_id_param BIGINT,
    IN batch_id_param STRING
)
LANGUAGE SQL
SQL SECURITY DEFINER
COMMENT 'Transforms validated Silver shipments into gold.fact_shipments via MERGE on (tenant_id, source_order_line_key)'
AS BEGIN
    MERGE INTO helios.gold.fact_shipments AS target
    USING (
        SELECT
            s.tenant_id,
            fo.order_line_id,
            coalesce(sm.shipping_mode_id, 1) AS shipping_mode_id,
            coalesce(ds.delivery_status_id, 1) AS delivery_status_id,
            coalesce(d.date_id, cast(date_format(coalesce(s.actual_date, s.scheduled_date, current_date()), 'yyyyMMdd') AS bigint)) AS date_id,
            coalesce(
                s.shipping_days,
                datediff(s.actual_date, s.scheduled_date),
                0
            ) AS shipping_days,
            coalesce(datediff(s.scheduled_date, coalesce(s.processed_at, current_timestamp())), 3) AS scheduled_days,
            CASE
                WHEN s.actual_date IS NOT NULL AND s.scheduled_date IS NOT NULL AND s.actual_date > s.scheduled_date THEN true
                ELSE false
            END AS late_flag,
            s.order_id AS source_order_id,
            s.order_id AS source_order_line_key,
            s.batch_id,
            current_timestamp() AS created_at
        FROM helios.silver.shipping_clean s
        LEFT JOIN helios.gold.dim_shipping_mode sm
          ON lower(sm.mode_name) = lower(coalesce(trim(s.shipping_mode), 'Standard'))
        LEFT JOIN helios.gold.dim_delivery_status ds
          ON lower(ds.status_name) = lower(coalesce(trim(s.delivery_status), 'Unknown'))
        LEFT JOIN helios.gold.dim_date d
          ON d.date_id = cast(date_format(coalesce(s.actual_date, s.scheduled_date), 'yyyyMMdd') AS bigint)
        LEFT JOIN (
            -- Pick primary matching order line if exists
            SELECT 
                tenant_id, 
                source_order_id, 
                min(order_line_id) AS order_line_id
            FROM helios.gold.fact_orders
            WHERE tenant_id = tenant_id_param
            GROUP BY tenant_id, source_order_id
        ) fo
          ON fo.tenant_id = s.tenant_id
         AND fo.source_order_id = s.order_id
        WHERE s.tenant_id = tenant_id_param
          AND s.batch_id = batch_id_param
          AND s.is_valid = true
        QUALIFY row_number() OVER (
            PARTITION BY s.tenant_id, s.order_id
            ORDER BY s.processed_at DESC
        ) = 1
    ) AS source
    ON target.tenant_id = source.tenant_id
   AND target.source_order_line_key = source.source_order_line_key
    WHEN MATCHED THEN
        UPDATE SET
            target.order_line_id = source.order_line_id,
            target.shipping_mode_id = source.shipping_mode_id,
            target.delivery_status_id = source.delivery_status_id,
            target.date_id = source.date_id,
            target.shipping_days = source.shipping_days,
            target.scheduled_days = source.scheduled_days,
            target.late_flag = source.late_flag,
            target.source_order_id = source.source_order_id,
            target.batch_id = source.batch_id,
            target.created_at = source.created_at
    WHEN NOT MATCHED THEN
        INSERT (
            tenant_id,
            order_line_id,
            shipping_mode_id,
            delivery_status_id,
            date_id,
            shipping_days,
            scheduled_days,
            late_flag,
            source_order_id,
            source_order_line_key,
            batch_id,
            created_at
        )
        VALUES (
            source.tenant_id,
            source.order_line_id,
            source.shipping_mode_id,
            source.delivery_status_id,
            source.date_id,
            source.shipping_days,
            source.scheduled_days,
            source.late_flag,
            source.source_order_id,
            source.source_order_line_key,
            source.batch_id,
            source.created_at
        );
END;

-- ---------- END: gold/procedures/07_sp_load_fact_shipments.sql ----------


-- ---------- START: gold/procedures/08_sp_refresh_daily_summary.sql ----------

-- =====================================================================
-- Helios Gold Layer Stored Procedure: Refresh Daily Summary Fact
-- =====================================================================

USE CATALOG helios;
USE SCHEMA gold;

CREATE OR REPLACE PROCEDURE helios.gold.sp_refresh_daily_summary (
    IN tenant_id_param BIGINT,
    IN batch_id_param STRING
)
LANGUAGE SQL
SQL SECURITY DEFINER
COMMENT 'Recalculates pre-aggregated daily sales and KPI summaries for dates affected by the batch from fact_orders'
AS BEGIN
    MERGE INTO helios.gold.fact_orders_daily_summary AS target
    USING (
        WITH affected_dates AS (
            SELECT DISTINCT date_id
            FROM helios.gold.fact_orders
            WHERE tenant_id = tenant_id_param 
              AND batch_id = batch_id_param
            UNION
            SELECT DISTINCT cast(date_format(s.order_date, 'yyyyMMdd') AS bigint) AS date_id
            FROM helios.silver.orders_clean s
            WHERE s.tenant_id = tenant_id_param
              AND s.batch_id = batch_id_param
              AND s.is_valid = true
        ),
        daily_rollups AS (
            SELECT
                fo.tenant_id,
                fo.date_id,
                count(DISTINCT fo.source_order_id) AS total_orders,
                round(sum(coalesce(fo.total, 0.0000)), 4) AS total_revenue,
                CASE 
                    WHEN count(DISTINCT fo.source_order_id) > 0 
                    THEN round(sum(coalesce(fo.total, 0.0000)) / count(DISTINCT fo.source_order_id), 4)
                    ELSE 0.0000 
                END AS avg_order_value,
                sum(coalesce(fo.quantity, 0)) AS total_quantity
            FROM helios.gold.fact_orders fo
            INNER JOIN affected_dates ad
              ON fo.date_id = ad.date_id
            WHERE fo.tenant_id = tenant_id_param
            GROUP BY fo.tenant_id, fo.date_id
        )
        SELECT * FROM daily_rollups
    ) AS source
    ON target.tenant_id = source.tenant_id
   AND target.date_id = source.date_id
    WHEN MATCHED THEN
        UPDATE SET
            target.total_orders = source.total_orders,
            target.total_revenue = source.total_revenue,
            target.avg_order_value = source.avg_order_value,
            target.total_quantity = source.total_quantity,
            target.updated_at = current_timestamp()
    WHEN NOT MATCHED THEN
        INSERT (tenant_id, date_id, total_orders, total_revenue, avg_order_value, total_quantity, updated_at)
        VALUES (
            source.tenant_id,
            source.date_id,
            source.total_orders,
            source.total_revenue,
            source.avg_order_value,
            source.total_quantity,
            current_timestamp()
        );
END;

-- ---------- END: gold/procedures/08_sp_refresh_daily_summary.sql ----------


-- ---------- START: gold/procedures/09_sp_run_gold_pipeline.sql ----------

-- =====================================================================
-- Helios Gold Layer Master Procedure: Run Complete Gold Pipeline
-- =====================================================================

USE CATALOG helios;
USE SCHEMA gold;

CREATE OR REPLACE PROCEDURE helios.gold.sp_run_gold_pipeline (
    IN tenant_id_param BIGINT,
    IN batch_id_param STRING
)
LANGUAGE SQL
SQL SECURITY DEFINER
COMMENT 'Master Gold pipeline orchestration procedure executing dimension loads, fact loads, and roll-ups with audit tracking'
AS BEGIN
    DECLARE start_time TIMESTAMP DEFAULT current_timestamp();
    DECLARE total_loaded BIGINT DEFAULT 0;
    DECLARE error_msg STRING DEFAULT 'Unknown SQL exception occurred during gold pipeline execution';

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        -- Update pipeline_status to failed state (stage='gold')
        UPDATE helios.platform.pipeline_status
        SET stage = 'gold',
            status = 'failed',
            error_message = error_msg,
            updated_at = current_timestamp()
        WHERE batch_id = batch_id_param;

        -- Record failure into meta.etl_audit_log
        INSERT INTO helios.meta.etl_audit_log (
            batch_id, stage, row_count, status, started_at, completed_at, error_message
        )
        VALUES (
            batch_id_param,
            'gold_transform',
            0,
            'failed',
            start_time,
            current_timestamp(),
            error_msg
        );
    END;

    -- Step 1: Load Conformed Date Dimension
    CALL helios.gold.sp_load_dim_date(tenant_id_param, batch_id_param);

    -- Step 2: Load Tenant Product Dimension
    CALL helios.gold.sp_load_dim_product(tenant_id_param, batch_id_param);

    -- Step 3: Load Tenant Customer Dimension
    CALL helios.gold.sp_load_dim_customer(tenant_id_param, batch_id_param);

    -- Step 4: Load Conformed Shipping Mode Dimension
    CALL helios.gold.sp_load_dim_shipping_mode(tenant_id_param, batch_id_param);

    -- Step 5: Load Conformed Delivery Status Dimension
    CALL helios.gold.sp_load_dim_delivery_status(tenant_id_param, batch_id_param);

    -- Step 6: Load Transactional Orders Fact Table
    CALL helios.gold.sp_load_fact_orders(tenant_id_param, batch_id_param);

    -- Step 7: Load Fulfillment Shipments Fact Table
    CALL helios.gold.sp_load_fact_shipments(tenant_id_param, batch_id_param);

    -- Step 8: Refresh Pre-Aggregated Daily Orders & Revenue Summary
    CALL helios.gold.sp_refresh_daily_summary(tenant_id_param, batch_id_param);

    -- Calculate total rows loaded for this batch
    SET total_loaded = (
        SELECT count(*) FROM helios.gold.fact_orders WHERE batch_id = batch_id_param
    ) + (
        SELECT count(*) FROM helios.gold.fact_shipments WHERE batch_id = batch_id_param
    );

    -- Step 9: Update pipeline_status to 'success'
    UPDATE helios.platform.pipeline_status
    SET stage = 'gold_transform',
        status = 'success',
        error_message = NULL,
        updated_at = current_timestamp()
    WHERE batch_id = batch_id_param;

    -- Step 10: Record successful execution in meta.etl_audit_log
    INSERT INTO helios.meta.etl_audit_log (
        batch_id, stage, row_count, status, started_at, completed_at, error_message
    )
    VALUES (
        batch_id_param,
        'gold_transform',
        total_loaded,
        'completed',
        start_time,
        current_timestamp(),
        NULL
    );
END;

-- ---------- END: gold/procedures/09_sp_run_gold_pipeline.sql ----------
