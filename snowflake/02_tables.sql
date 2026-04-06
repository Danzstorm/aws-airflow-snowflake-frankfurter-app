-- ============================================================
-- 02_tables.sql
-- Ejecutar como PIPELINE_USER (o ACCOUNTADMIN)
-- ============================================================

USE WAREHOUSE PIPELINE_WH;
USE DATABASE EXCHANGE_RATES_DB;
USE SCHEMA RAW;

-- Formato para leer archivos Parquet con compresión Snappy
CREATE FILE FORMAT IF NOT EXISTS parquet_format
  TYPE = PARQUET
  SNAPPY_COMPRESSION = TRUE
  COMMENT = 'Formato Parquet con Snappy para archivos procesados por Lambda';

-- Stage externo apuntando a la zona procesada en S3
-- Reemplazar <yourname> con tu valor
CREATE STAGE IF NOT EXISTS s3_processed_stage
  URL = 's3://exchange-rate-lakehouse-<yourname>/processed/'
  STORAGE_INTEGRATION = s3_exchange_rate_integration
  FILE_FORMAT = parquet_format
  COMMENT = 'Stage externo S3 — zona processed/';

-- Verificar que el stage ve los archivos (ejecutar después de correr el pipeline al menos una vez)
-- LIST @s3_processed_stage;

-- Tabla principal de tipos de cambio
CREATE TABLE IF NOT EXISTS EXCHANGE_RATES (
  rate_date       DATE          NOT NULL COMMENT 'Fecha del tipo de cambio',
  base_currency   VARCHAR(3)    NOT NULL COMMENT 'Moneda base (siempre EUR)',
  target_currency VARCHAR(3)    NOT NULL COMMENT 'Moneda destino',
  rate            FLOAT         NOT NULL COMMENT 'Tipo de cambio base→target',
  loaded_at       TIMESTAMP_NTZ NOT NULL DEFAULT CURRENT_TIMESTAMP() COMMENT 'Timestamp de carga en Snowflake'
);
