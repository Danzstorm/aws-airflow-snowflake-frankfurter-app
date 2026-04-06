-- ============================================================
-- 01_setup.sql
-- Ejecutar como ACCOUNTADMIN en Snowsight
-- ============================================================

-- Warehouse pequeño con auto-suspend agresivo para minimizar costos
CREATE WAREHOUSE IF NOT EXISTS PIPELINE_WH
  WAREHOUSE_SIZE = 'XSMALL'
  AUTO_SUSPEND = 60
  AUTO_RESUME = TRUE
  COMMENT = 'Warehouse para el pipeline de exchange rates';

-- Base de datos y schema
CREATE DATABASE IF NOT EXISTS EXCHANGE_RATES_DB;
CREATE SCHEMA IF NOT EXISTS EXCHANGE_RATES_DB.RAW;

-- Rol dedicado para el pipeline
CREATE ROLE IF NOT EXISTS PIPELINE_ROLE;

GRANT USAGE ON WAREHOUSE PIPELINE_WH        TO ROLE PIPELINE_ROLE;
GRANT ALL ON DATABASE EXCHANGE_RATES_DB     TO ROLE PIPELINE_ROLE;
GRANT ALL ON SCHEMA EXCHANGE_RATES_DB.RAW   TO ROLE PIPELINE_ROLE;

-- Usuario que usará Airflow (no usar el admin en el DAG)
-- Reemplazar <contraseña> por una contraseña segura
CREATE USER IF NOT EXISTS PIPELINE_USER
  PASSWORD = '<contraseña>'
  DEFAULT_ROLE = PIPELINE_ROLE
  DEFAULT_WAREHOUSE = PIPELINE_WH
  DEFAULT_NAMESPACE = EXCHANGE_RATES_DB.RAW
  MUST_CHANGE_PASSWORD = FALSE;

GRANT ROLE PIPELINE_ROLE TO USER PIPELINE_USER;

-- ============================================================
-- Storage Integration: permite a Snowflake leer desde S3
-- Reemplazar <tu-account-id> y <yourname> con tus valores
-- ============================================================
CREATE STORAGE INTEGRATION IF NOT EXISTS s3_exchange_rate_integration
  TYPE = EXTERNAL_STAGE
  STORAGE_PROVIDER = 'S3'
  ENABLED = TRUE
  STORAGE_AWS_ROLE_ARN = 'arn:aws:iam::<tu-account-id>:role/SnowflakeS3ReadRole'
  STORAGE_ALLOWED_LOCATIONS = ('s3://exchange-rate-lakehouse-<yourname>/processed/');

-- Ejecutar esto y copiar los valores STORAGE_AWS_IAM_USER_ARN y STORAGE_AWS_EXTERNAL_ID
-- Los necesitarás para actualizar el trust policy del rol IAM en AWS (paso 5.2 del SETUP.md)
DESC INTEGRATION s3_exchange_rate_integration;
