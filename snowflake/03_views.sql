-- ============================================================
-- 03_views.sql
-- Vistas analíticas sobre la tabla EXCHANGE_RATES
-- Ejecutar como PIPELINE_USER
-- ============================================================

USE WAREHOUSE PIPELINE_WH;
USE DATABASE EXCHANGE_RATES_DB;
USE SCHEMA RAW;

-- Últimos tipos de cambio disponibles (día más reciente)
CREATE OR REPLACE VIEW v_latest_rates AS
SELECT
    rate_date,
    base_currency,
    target_currency,
    rate,
    loaded_at
FROM EXCHANGE_RATES
WHERE rate_date = (SELECT MAX(rate_date) FROM EXCHANGE_RATES);

-- Promedio mensual por moneda
CREATE OR REPLACE VIEW v_monthly_avg AS
SELECT
    DATE_TRUNC('month', rate_date) AS month,
    base_currency,
    target_currency,
    ROUND(AVG(rate), 6)            AS avg_rate,
    MIN(rate)                      AS min_rate,
    MAX(rate)                      AS max_rate,
    COUNT(*)                       AS trading_days
FROM EXCHANGE_RATES
GROUP BY 1, 2, 3
ORDER BY 1 DESC, 3;

-- Serie histórica para una moneda específica
-- Uso: SELECT * FROM v_rate_history WHERE target_currency = 'USD';
CREATE OR REPLACE VIEW v_rate_history AS
SELECT
    rate_date,
    target_currency,
    rate,
    LAG(rate) OVER (PARTITION BY target_currency ORDER BY rate_date) AS prev_rate,
    ROUND((rate - LAG(rate) OVER (PARTITION BY target_currency ORDER BY rate_date))
          / LAG(rate) OVER (PARTITION BY target_currency ORDER BY rate_date) * 100, 4)
        AS daily_change_pct
FROM EXCHANGE_RATES
ORDER BY target_currency, rate_date DESC;
