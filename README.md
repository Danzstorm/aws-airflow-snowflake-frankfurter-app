# Exchange Rate Analytics Pipeline

Pipeline de datos end-to-end que ingesta tipos de cambio diarios desde una API pública, los procesa en AWS y los carga en Snowflake para análisis. Proyecto educativo diseñado para aprender los patrones fundamentales de ingeniería de datos con herramientas de producción.

**Costo estimado: menos de $0.02/mes** (todo dentro de free tiers y créditos de trial).

---

## Arquitectura

```
                        ┌─────────────────────────────────────────────┐
                        │                  AWS                         │
                        │                                              │
[frankfurter.app]──────►│ Lambda: Ingest ──► S3 raw/                  │
   API pública          │                         │                    │
   sin API key          │                         ▼                    │
                        │                  Lambda: Transform ──► S3 processed/
                        │                                              │
                        └─────────────────────────┬───────────────────┘
                                                   │ COPY INTO
                                                   ▼
                                            ┌─────────────┐
                                            │  Snowflake  │
                                            │   tabla +   │
                                            │   vistas    │
                                            └─────────────┘

         Todo orquestado por Apache Airflow corriendo localmente (Docker)
```

### Flujo de datos

| Paso | Qué ocurre |
|---|---|
| **1. Ingest** | Lambda llama a `frankfurter.app` y guarda la respuesta JSON cruda en `S3 raw/` |
| **2. Transform** | Lambda lee el JSON, lo normaliza a filas planas y lo escribe como Parquet en `S3 processed/` |
| **3. Load** | Snowflake ejecuta `COPY INTO` leyendo el Parquet directamente desde S3 vía External Stage |
| **4. Analyze** | Consultas SQL sobre la tabla `EXCHANGE_RATES` y vistas analíticas en Snowflake |

### ¿Por qué dos zonas en S3?

- **`raw/`** guarda el dato original sin modificar. Si la transformación tiene un bug, el dato no se pierde y podés reprocesar.
- **`processed/`** guarda el Parquet limpio y estructurado. Snowflake lo lee directamente, sin mover archivos manualmente.

---

## Stack tecnológico

| Capa | Herramienta | Versión |
|---|---|---|
| Orquestación | Apache Airflow (Docker local) | 3.1.8 |
| Ingesta | AWS Lambda | Python 3.12 |
| Transformación | AWS Lambda | Python 3.12 |
| Almacenamiento | AWS S3 | — |
| Data Warehouse | Snowflake | Trial / Standard |
| IaC | AWS SAM | latest |

---

## Requisitos previos

### Cuentas
- [AWS](https://aws.amazon.com/free) — cuenta free tier
- [Snowflake](https://signup.snowflake.com) — trial 30 días con $400 en créditos
  - Elegir **AWS** como cloud provider y **us-east-1** como región al registrarse

### Herramientas locales
- Python 3.12
- [Docker Desktop](https://www.docker.com/products/docker-desktop/)
- AWS CLI: `pip install awscli`
- AWS SAM CLI: `pip install aws-sam-cli`

---

## Setup paso a paso

### 1. Clonar el repositorio

```bash
git clone <url-del-repo>
cd exchange-rate-pipeline
```

### 2. Instalar dependencias de desarrollo

```bash
pip install -r requirements-dev.txt
```

### 3. Configurar AWS

Crear un usuario IAM con acceso programático en la consola de AWS con las siguientes policies:
`AmazonS3FullAccess`, `AWSLambda_FullAccess`, `IAMFullAccess`

```bash
aws configure
# Ingresar Access Key ID, Secret Access Key, región (us-east-1) y formato (json)
```

> Antes de continuar, crear un **Billing Alert en $1 USD** en AWS Console → Billing → Budgets para evitar costos inesperados.

### 4. Configurar variables de entorno

```bash
cp .env.example .env
# Editar .env con el nombre de tu bucket y credenciales de Snowflake
```

### 5. Deploy de infraestructura AWS (S3 + Lambdas)

```bash
cd infra
sam build
sam deploy --guided
# Stack Name: exchange-rate-stack
# Region: us-east-1
# S3BucketName: exchange-rate-lakehouse-<tuNombre>
```

### 6. Configurar Snowflake

Ejecutar los scripts en orden desde **Snowsight** como `ACCOUNTADMIN`:

```sql
-- Paso 1: infraestructura base
@snowflake/01_setup.sql

-- Paso 2: tabla y stage (reemplazar <yourname> con tu valor)
@snowflake/02_tables.sql

-- Paso 3: vistas analíticas
@snowflake/03_views.sql
```

> El paso de Storage Integration (conectar Snowflake con S3) requiere crear un rol IAM adicional. Ver sección 5.2 del [SETUP.md](SETUP.md) para el detalle completo.

### 7. Levantar Airflow

```bash
docker compose up -d
# UI disponible en http://localhost:8080
# Usuario: airflow | Contraseña: airflow
```

### 8. Configurar conexiones en Airflow

En la UI: **Admin → Connections → +**

**Conexión AWS** (`aws_default`):
- Type: `Amazon Web Services`
- Extra: `{"region_name": "us-east-1"}`
- Ingresar Access Key ID y Secret Access Key

**Conexión Snowflake** (`snowflake_default`):
- Type: `Snowflake`
- Extra: `{"account": "<account-id>", "warehouse": "PIPELINE_WH", "database": "EXCHANGE_RATES_DB", "role": "PIPELINE_ROLE"}`
- Login: `PIPELINE_USER` y contraseña configurada en `01_setup.sql`

### 9. Ejecutar el pipeline

```bash
# Trigger manual desde terminal
docker compose exec airflow-webserver airflow dags trigger exchange_rate_pipeline

# O desde la UI: DAGs → exchange_rate_pipeline → botón Trigger
```

---

## Estructura del proyecto

```
.
├── dags/
│   └── exchange_rate_dag.py      # DAG de Airflow: ingest >> transform >> load
├── lambdas/
│   ├── ingest/                   # Lambda que llama a la API y guarda JSON en S3
│   └── transform/                # Lambda que convierte JSON a Parquet
├── snowflake/
│   ├── 00_teardown.sql           # Limpieza completa de Snowflake
│   ├── 01_setup.sql              # Warehouse, database, roles, storage integration
│   ├── 02_tables.sql             # Tabla, file format y external stage
│   └── 03_views.sql              # Vistas analíticas
├── infra/
│   ├── template.yaml             # SAM template: Lambdas + S3 + IAM
│   └── destroy.sh                # Script para eliminar todos los recursos AWS
├── docker-compose.yml            # Airflow local (4 servicios)
├── .env.example                  # Template de variables de entorno
├── SETUP.md                      # Guía de configuración detallada
└── CLAUDE.md                     # Guía para Claude Code
```

---

## Consultas de ejemplo en Snowflake

```sql
-- Tipos de cambio del último día disponible
SELECT * FROM v_latest_rates ORDER BY target_currency;

-- Promedio mensual del USD contra el Euro
SELECT month, avg_rate, min_rate, max_rate
FROM v_monthly_avg
WHERE target_currency = 'USD'
ORDER BY month DESC;

-- Variación diaria del USD (últimos 30 días)
SELECT rate_date, rate, daily_change_pct
FROM v_rate_history
WHERE target_currency = 'USD'
  AND rate_date >= DATEADD(day, -30, CURRENT_DATE())
ORDER BY rate_date DESC;
```

---

## Limpieza de recursos

Para eliminar todo y partir desde cero (útil para demos o para evitar costos):

**AWS:**
```bash
bash infra/destroy.sh exchange-rate-lakehouse-<tuNombre>
```

**Snowflake:**
```sql
-- Ejecutar en Snowsight como ACCOUNTADMIN
@snowflake/00_teardown.sql
```

---

## Guía detallada

Para instrucciones paso a paso con capturas y troubleshooting, ver [SETUP.md](SETUP.md).
