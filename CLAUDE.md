# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

**Exchange Rate Analytics Pipeline** — end-to-end data engineering project that ingests daily currency exchange rates from a free public API, processes them through AWS Lambda, and loads them into Snowflake for analysis. Orchestrated by Apache Airflow running locally via Docker.

### Data Flow

```
[frankfurter.app API]          Free public API, no key required (ECB data, ~30 currencies)
        ↓
[Lambda: ingest]               HTTP call → writes raw JSON to S3
        ↓
[S3: raw/YYYY/MM/DD/]          Raw landing zone
        ↓
[Lambda: transform]            Reads JSON → normalizes → writes Parquet to S3
        ↓
[S3: processed/year=YYYY/...]  Processed zone, Hive-partitioned by date
        ↓
[Snowflake External Stage]     Points to S3 processed/ via IAM Storage Integration
        ↓
[Snowflake: COPY INTO]         Loads Parquet into EXCHANGE_RATES table
        ↓
[Snowflake: views]             Analytics layer

All steps orchestrated by Airflow DAG (3 tasks, runs @daily)
```

## Tech Stack

| Layer | Tool | Version |
|---|---|---|
| Orchestration | Apache Airflow (Docker Compose) | 3.1.8 |
| Ingestion | AWS Lambda | Python 3.12 runtime |
| Transformation | AWS Lambda | Python 3.12 runtime |
| Storage | AWS S3 | — |
| Data warehouse | Snowflake (trial) | — |
| IaC | AWS SAM | latest |
| Airflow AWS provider | apache-airflow-providers-amazon | 9.21.0 |
| Airflow Snowflake provider | apache-airflow-providers-snowflake | 6.12.0 |

Python 3.12 is used consistently across all components (local dev, Lambda, Airflow).

## Repository Structure

```
.
├── Makefile                         # All common commands
├── .env.example                     # Required env vars template
├── docker-compose.yml               # Airflow local setup
├── requirements-dev.txt             # Local dev + test dependencies (pytest, boto3, pandas, pyarrow)
│
├── dags/
│   └── exchange_rate_dag.py         # DAG: ingest_task >> transform_task >> load_task
│
├── lambdas/
│   ├── ingest/
│   │   ├── handler.py               # Calls frankfurter.app → writes JSON to S3 raw/
│   │   ├── requirements.txt         # requests
│   │   └── tests/
│   │       └── test_handler.py
│   └── transform/
│       ├── handler.py               # Reads JSON from S3 raw/ → writes Parquet to S3 processed/
│       ├── requirements.txt         # pandas, pyarrow, boto3
│       └── tests/
│           └── test_handler.py
│
├── snowflake/
│   ├── 01_setup.sql                 # Warehouse, database, schema, roles, storage integration
│   ├── 02_tables.sql                # DDL: EXCHANGE_RATES table, file format, external stage
│   └── 03_views.sql                 # Analytical views (latest rates, pivoted, monthly avg)
│
├── infra/
│   └── template.yaml                # SAM template: both Lambdas + S3 bucket + IAM roles
│
└── tests/
    └── test_transform.py            # Unit tests for transform logic (no AWS calls)
```

## Common Commands (Makefile)

```bash
make setup          # pip install -r requirements-dev.txt
make airflow-up     # docker-compose up -d
make airflow-down   # docker-compose down
make deploy         # sam build && sam deploy (both Lambdas + S3 + IAM)
make test           # pytest -v
make run            # trigger DAG manually
make logs           # tail Airflow scheduler logs
```

## Airflow DAG Structure

```python
# dags/exchange_rate_dag.py
ingest_task             # LambdaInvokeFunctionOperator  → exchange-rate-ingest
    >> transform_task   # LambdaInvokeFunctionOperator  → exchange-rate-transform
    >> load_task        # SnowflakeOperator             → COPY INTO EXCHANGE_RATES
```

DAG schedule: `@daily`. Each task has `retries=2, retry_delay=timedelta(minutes=5)`.

## Airflow Connections (configured in UI at localhost:8080)

| Conn ID | Type | Used by |
|---|---|---|
| `aws_default` | Amazon Web Services | LambdaInvokeFunctionOperator |
| `snowflake_default` | Snowflake | SnowflakeOperator |

## Key Environment Variables

```bash
# AWS
AWS_REGION=us-east-1
S3_BUCKET=exchange-rate-lakehouse-<yourname>

# Snowflake
SNOWFLAKE_ACCOUNT=<account-identifier>   # e.g. abc123.us-east-1
SNOWFLAKE_USER=PIPELINE_USER
SNOWFLAKE_PASSWORD=<password>
SNOWFLAKE_DATABASE=EXCHANGE_RATES_DB
SNOWFLAKE_SCHEMA=RAW
SNOWFLAKE_WAREHOUSE=PIPELINE_WH
```

## Cost Boundaries

| Resource | Usage | Monthly cost |
|---|---|---|
| Lambda (both functions) | 2 invocations/day | $0.00 (free tier: 1M/month) |
| S3 | ~3KB/day total | $0.00 (free tier: 5GB) |
| Snowflake XS warehouse | auto-suspend 60s, 1 COPY/day | < $1 in trial credits |

Set a **AWS Billing Alert at $1** before starting (see SETUP.md step 2).

## Architecture Decisions

- **Two Lambdas over one**: ingest and transform are separate functions so each can be tested, retried, and scaled independently. Airflow treats them as separate tasks with their own retry logic.
- **Lambda over Glue for transformation**: Glue Python Shell would add cost (~$0.01/day) and requires Python 3.9 (AWS limitation), breaking version consistency. Lambda handles small files with zero cost and Python 3.12.
- **Parquet on S3**: processed files use columnar Parquet so Snowflake's `COPY INTO` is efficient and files are queryable via Athena if needed later.
- **External Stage in Snowflake**: Snowflake reads Parquet directly from S3 via a storage integration (IAM role trust), so data is never transferred manually.
- **SAM for both Lambdas**: single `template.yaml` manages both functions, the S3 bucket, and all IAM roles. One `sam deploy` deploys everything.
