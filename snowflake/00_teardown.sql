-- ============================================================
-- 00_teardown.sql
-- Elimina todos los recursos de Snowflake del proyecto.
-- Ejecutar como ACCOUNTADMIN en Snowsight.
-- ============================================================

USE ROLE ACCOUNTADMIN;

-- Storage Integration (debe eliminarse antes que el stage)
DROP STORAGE INTEGRATION IF EXISTS s3_exchange_rate_integration;

-- Usuario y rol del pipeline
DROP USER IF EXISTS PIPELINE_USER;
DROP ROLE IF EXISTS PIPELINE_ROLE;

-- Base de datos completa (incluye schemas, tablas, vistas y stages)
DROP DATABASE IF EXISTS EXCHANGE_RATES_DB;

-- Warehouse
DROP WAREHOUSE IF EXISTS PIPELINE_WH;

-- Verificar que no queda nada
SHOW INTEGRATIONS LIKE 's3_exchange_rate%';
SHOW WAREHOUSES LIKE 'PIPELINE%';
SHOW DATABASES LIKE 'EXCHANGE_RATES%';
