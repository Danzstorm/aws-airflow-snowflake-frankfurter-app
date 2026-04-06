# Setup Guide — Exchange Rate Analytics Pipeline

Guía paso a paso para configurar todos los servicios desde cero. Seguir el orden exacto.

---

## Índice

1. [Cuentas y herramientas locales](#1-cuentas-y-herramientas-locales)
2. [AWS: cuenta, IAM y billing alert](#2-aws-cuenta-iam-y-billing-alert)
3. [AWS CLI y SAM CLI](#3-aws-cli-y-sam-cli)
4. [Deploy de infraestructura con SAM](#4-deploy-de-infraestructura-con-sam)
5. [Snowflake: configuración completa](#5-snowflake-configuración-completa)
6. [Airflow: levantar localmente](#6-airflow-levantar-localmente)
7. [Airflow: configurar conexiones](#7-airflow-configurar-conexiones)
8. [Prueba end-to-end](#8-prueba-end-to-end)

---

## 1. Cuentas y herramientas locales

### Cuentas a crear (ambas gratuitas)

- **AWS**: https://aws.amazon.com/free — cuenta free tier
- **Snowflake**: https://signup.snowflake.com — trial 30 días con $400 en créditos
  - En el signup elegir **AWS** como cloud provider y **la misma región** que usarás en AWS (recomendado: `us-east-1`)

### Herramientas locales a instalar

```bash
# Python 3.12
# Descargar desde: https://www.python.org/downloads/

# Docker Desktop
# Descargar desde: https://www.docker.com/products/docker-desktop/

# AWS CLI
pip install awscli

# AWS SAM CLI
pip install aws-sam-cli

# Verificar instalaciones
python --version    # debe mostrar 3.12.x
aws --version
sam --version
docker --version
```

---

## 2. AWS: cuenta, IAM y billing alert

### 2.1 Crear billing alert (hacer esto primero)

1. AWS Console → **Billing** → **Budgets** → **Create budget**
2. Seleccionar **Cost budget**
3. Amount: `1` USD / Alert threshold: `80%` → ingresar tu email
4. Guardar

### 2.2 Crear usuario IAM para desarrollo

Nunca usar las credenciales root para desarrollo.

1. AWS Console → **IAM** → **Users** → **Create user**
2. Nombre: `exchange-rate-developer`
3. Seleccionar **Programmatic access**
4. Adjuntar estas policies:
   - `AmazonS3FullAccess`
   - `AWSLambda_FullAccess`
   - `IAMFullAccess` (necesario para que SAM cree roles automáticamente)
5. Crear usuario → **Download CSV** con las credenciales (solo se muestra una vez)

> Para un proyecto real los permisos serían más granulares. Para aprendizaje, estos managed policies están bien.

---

## 3. AWS CLI y SAM CLI

```bash
# Configurar con las credenciales del CSV descargado
aws configure

# AWS Access Key ID:     <del CSV>
# AWS Secret Access Key: <del CSV>
# Default region name:   us-east-1
# Default output format: json

# Verificar
aws sts get-caller-identity
# Debe mostrar el ARN del usuario IAM recién creado
```

---

## 4. Deploy de infraestructura con SAM

SAM despliega en un solo comando: el bucket S3, ambas Lambdas (ingest + transform) y todos los roles IAM necesarios.

```bash
# Desde la raíz del proyecto
cd infra

# Compilar (empaqueta código + dependencias de cada Lambda)
sam build

# Primer deploy — modo interactivo, guarda la config en samconfig.toml
sam deploy --guided

# Completar los campos:
# Stack Name:                      exchange-rate-stack
# AWS Region:                      us-east-1
# Parameter S3BucketName:          exchange-rate-lakehouse-<yourname>
# Confirm changes before deploy:   y
# Allow SAM to create IAM roles:   y
# Save arguments to samconfig.toml: y

# Deploys posteriores (no vuelve a preguntar)
sam deploy
```

Al finalizar, SAM muestra los outputs con los ARNs de ambas funciones. Copiarlos.

### Verificar Lambda ingest

```bash
aws lambda invoke \
  --function-name exchange-rate-ingest \
  --payload '{"date": "2024-01-15"}' \
  response.json && cat response.json

# Verificar que el JSON llegó a S3
aws s3 ls s3://exchange-rate-lakehouse-<yourname>/raw/ --recursive
```

### Verificar Lambda transform

```bash
aws lambda invoke \
  --function-name exchange-rate-transform \
  --payload '{"date": "2024-01-15"}' \
  response.json && cat response.json

# Verificar que el Parquet llegó a S3
aws s3 ls s3://exchange-rate-lakehouse-<yourname>/processed/ --recursive
```

### Test local con SAM (sin hacer deploy)

```bash
sam local invoke IngestFunction --event lambdas/ingest/events/sample.json
sam local invoke TransformFunction --event lambdas/transform/events/sample.json
```

---

## 5. Snowflake: configuración completa

Abrir **Snowsight** (UI de Snowflake) y ejecutar los scripts en orden. Usar el rol `ACCOUNTADMIN` para todo el setup inicial.

### 5.1 Infraestructura base (`snowflake/01_setup.sql`)

```sql
-- Warehouse pequeño con auto-suspend agresivo
CREATE WAREHOUSE PIPELINE_WH
  WAREHOUSE_SIZE = 'XSMALL'
  AUTO_SUSPEND = 60
  AUTO_RESUME = TRUE;

-- Base de datos y schema
CREATE DATABASE EXCHANGE_RATES_DB;
CREATE SCHEMA EXCHANGE_RATES_DB.RAW;

-- Rol y usuario dedicados para el pipeline (no usar el admin en el DAG)
CREATE ROLE PIPELINE_ROLE;
GRANT USAGE ON WAREHOUSE PIPELINE_WH TO ROLE PIPELINE_ROLE;
GRANT ALL ON DATABASE EXCHANGE_RATES_DB TO ROLE PIPELINE_ROLE;
GRANT ALL ON SCHEMA EXCHANGE_RATES_DB.RAW TO ROLE PIPELINE_ROLE;

CREATE USER PIPELINE_USER
  PASSWORD = '<contraseña segura>'
  DEFAULT_ROLE = PIPELINE_ROLE
  DEFAULT_WAREHOUSE = PIPELINE_WH;

GRANT ROLE PIPELINE_ROLE TO USER PIPELINE_USER;
```

### 5.2 Storage Integration: conectar Snowflake con S3

Snowflake accede a S3 mediante un rol IAM, no con access keys. Este es el proceso:

**Paso A** — Crear la integración en Snowflake (como ACCOUNTADMIN):

```sql
CREATE STORAGE INTEGRATION s3_exchange_rate_integration
  TYPE = EXTERNAL_STAGE
  STORAGE_PROVIDER = 'S3'
  ENABLED = TRUE
  STORAGE_AWS_ROLE_ARN = 'PLACEHOLDER'
  STORAGE_ALLOWED_LOCATIONS = ('s3://exchange-rate-lakehouse-<yourname>/processed/');

-- Obtener los valores que necesitarás para el rol IAM
DESC INTEGRATION s3_exchange_rate_integration;
-- Anotar: STORAGE_AWS_IAM_USER_ARN y STORAGE_AWS_EXTERNAL_ID
```

**Paso B** — Crear el rol IAM en AWS para Snowflake:

1. AWS Console → **IAM** → **Roles** → **Create role**
2. Trusted entity: **Another AWS account**
   - Account ID: tu propio AWS Account ID (temporalmente)
   - Marcar **Require external ID** → poner cualquier valor (se actualizará)
3. Crear una inline policy con este JSON (reemplazar `<yourname>`):

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": ["s3:GetObject", "s3:GetObjectVersion"],
      "Resource": "arn:aws:s3:::exchange-rate-lakehouse-<yourname>/processed/*"
    },
    {
      "Effect": "Allow",
      "Action": "s3:ListBucket",
      "Resource": "arn:aws:s3:::exchange-rate-lakehouse-<yourname>",
      "Condition": {"StringLike": {"s3:prefix": "processed/*"}}
    }
  ]
}
```

4. Nombre del rol: `SnowflakeS3ReadRole` → crear y copiar el ARN

**Paso C** — Actualizar la integración con el ARN real:

```sql
ALTER STORAGE INTEGRATION s3_exchange_rate_integration
  SET STORAGE_AWS_ROLE_ARN = 'arn:aws:iam::<tu-account-id>:role/SnowflakeS3ReadRole';
```

**Paso D** — Actualizar el trust policy del rol IAM en AWS con los valores de Snowflake:

En AWS Console → IAM → `SnowflakeS3ReadRole` → **Edit trust policy**:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "AWS": "<STORAGE_AWS_IAM_USER_ARN del DESC INTEGRATION>"
      },
      "Action": "sts:AssumeRole",
      "Condition": {
        "StringEquals": {
          "sts:ExternalId": "<STORAGE_AWS_EXTERNAL_ID del DESC INTEGRATION>"
        }
      }
    }
  ]
}
```

### 5.3 Tabla, stage y vistas (`snowflake/02_tables.sql` y `03_views.sql`)

```sql
USE ROLE PIPELINE_ROLE;
USE DATABASE EXCHANGE_RATES_DB;
USE SCHEMA RAW;

-- Formato Parquet
CREATE FILE FORMAT parquet_format
  TYPE = PARQUET
  SNAPPY_COMPRESSION = TRUE;

-- Stage externo apuntando a S3 processed/
CREATE STAGE s3_processed_stage
  URL = 's3://exchange-rate-lakehouse-<yourname>/processed/'
  STORAGE_INTEGRATION = s3_exchange_rate_integration
  FILE_FORMAT = parquet_format;

-- Verificar que el stage ve los archivos
LIST @s3_processed_stage;

-- Tabla de hechos
CREATE TABLE EXCHANGE_RATES (
  rate_date       DATE,
  base_currency   VARCHAR(3),
  target_currency VARCHAR(3),
  rate            FLOAT,
  loaded_at       TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);
```

### 5.4 Verificar COPY INTO manualmente

```sql
COPY INTO EXCHANGE_RATES
FROM @s3_processed_stage
MATCH_BY_COLUMN_NAME = CASE_INSENSITIVE;

SELECT COUNT(*), MIN(rate_date), MAX(rate_date) FROM EXCHANGE_RATES;
-- Debe mostrar ~30 filas (una por moneda)
```

---

## 6. Airflow: levantar localmente

```bash
# En la raíz del proyecto
cp .env.example .env
# Editar .env con los valores reales de AWS y Snowflake

# Levantar todos los servicios (webserver, scheduler, worker, postgres, redis)
docker-compose up -d

# Verificar que todos estén healthy (~60 segundos)
docker-compose ps

# UI disponible en http://localhost:8080
# Usuario: airflow | Contraseña: airflow
```

La imagen usada es `apache/airflow:3.1.8`. El `docker-compose.yml` ya incluye los providers de AWS y Snowflake en `_PIP_ADDITIONAL_REQUIREMENTS`.

---

## 7. Airflow: configurar conexiones

En la UI: **Admin** → **Connections** → **+**

### Conexión AWS

| Campo | Valor |
|---|---|
| Conn ID | `aws_default` |
| Conn Type | `Amazon Web Services` |
| AWS Access Key ID | `<access key del usuario IAM>` |
| AWS Secret Access Key | `<secret key del usuario IAM>` |
| Extra | `{"region_name": "us-east-1"}` |

### Conexión Snowflake

| Campo | Valor |
|---|---|
| Conn ID | `snowflake_default` |
| Conn Type | `Snowflake` |
| Schema | `RAW` |
| Login | `PIPELINE_USER` |
| Password | `<contraseña del PIPELINE_USER>` |
| Extra | `{"account": "<account-identifier>", "warehouse": "PIPELINE_WH", "database": "EXCHANGE_RATES_DB", "role": "PIPELINE_ROLE"}` |

> El account identifier se encuentra en Snowsight → abajo a la izquierda sobre tu nombre → copiar el locator (formato: `abc12345.us-east-1`)

---

## 8. Prueba end-to-end

### Trigger manual del DAG

```bash
# Opción A: desde la UI
# http://localhost:8080 → DAGs → exchange_rate_pipeline → botón "Trigger DAG"

# Opción B: desde terminal
make run
```

### Verificar cada paso

```bash
# Ver logs en la UI: clic en el DAG → Grid view → clic en cada tarea → Logs

# 1. Verificar JSON en S3 (post ingest_task)
aws s3 ls s3://exchange-rate-lakehouse-<yourname>/raw/ --recursive

# 2. Verificar Parquet en S3 (post transform_task)
aws s3 ls s3://exchange-rate-lakehouse-<yourname>/processed/ --recursive

# 3. Verificar datos en Snowflake (post load_task)
# En Snowsight:
SELECT COUNT(*), MIN(rate_date), MAX(rate_date) FROM EXCHANGE_RATES;
```

### Resultado esperado

El DAG completa en ~2 minutos. Snowflake debe tener ~30 filas nuevas con columnas `rate_date`, `base_currency`, `target_currency`, `rate`.

---

## Troubleshooting frecuente

| Problema | Causa probable | Solución |
|---|---|---|
| Lambda timeout | frankfurter.app lento | Aumentar `Timeout` a 30s en `template.yaml` |
| `AccessDenied` en Lambda | Rol IAM sin permisos S3 | SAM crea el rol — verificar que el deploy completó sin errores |
| `LIST @stage` no muestra archivos | Storage Integration mal configurada | Repetir pasos B-D del paso 5.2, verificar el trust policy |
| `COPY INTO` con 0 filas copiadas | Archivos ya cargados previamente | Snowflake no recarga archivos duplicados por diseño — usar `FORCE = TRUE` solo en dev |
| Airflow task falla con `connection refused` | Conexión no configurada | Verificar Admin → Connections en localhost:8080 |
| `Account not found` en Snowflake | Formato incorrecto del account identifier | Usar solo el locator sin `.snowflakecomputing.com` en el campo Extra |
| `docker-compose ps` muestra `unhealthy` | Airflow aún iniciando | Esperar 60-90 segundos y volver a verificar |
