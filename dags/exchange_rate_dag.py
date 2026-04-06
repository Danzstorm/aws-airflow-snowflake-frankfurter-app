import json
from datetime import datetime, timedelta

from airflow import DAG
from airflow.providers.amazon.aws.operators.lambda_function import LambdaInvokeFunctionOperator
from airflow.providers.snowflake.operators.snowflake import SnowflakeOperator

COPY_SQL = """
COPY INTO EXCHANGE_RATES_DB.RAW.EXCHANGE_RATES (rate_date, base_currency, target_currency, rate)
FROM (
    SELECT
        $1:rate_date::DATE,
        $1:base_currency::VARCHAR,
        $1:target_currency::VARCHAR,
        $1:rate::FLOAT
    FROM @EXCHANGE_RATES_DB.RAW.s3_processed_stage
    (FILE_FORMAT => 'EXCHANGE_RATES_DB.RAW.parquet_format')
)
PATTERN = '.*year={{ macros.ds_format(ds, "%Y-%m-%d", "%Y") }}/month={{ macros.ds_format(ds, "%Y-%m-%d", "%m") }}/day={{ macros.ds_format(ds, "%Y-%m-%d", "%d") }}/.*\\.parquet';
"""

default_args = {
    "owner": "airflow",
    "retries": 2,
    "retry_delay": timedelta(minutes=5),
}

with DAG(
    dag_id="exchange_rate_pipeline",
    default_args=default_args,
    start_date=datetime(2024, 1, 1),
    schedule="@daily",
    catchup=False,
    tags=["exchange-rates", "s3", "snowflake"],
    doc_md="""
    ## Exchange Rate Pipeline
    Descarga tipos de cambio diarios desde frankfurter.app (API del BCE),
    los transforma a Parquet en S3, y los carga en Snowflake.
    """,
) as dag:

    ingest_task = LambdaInvokeFunctionOperator(
        task_id="ingest_task",
        function_name="exchange-rate-ingest",
        payload=json.dumps({"date": "{{ ds }}"}),
        aws_conn_id="aws_default",
    )

    transform_task = LambdaInvokeFunctionOperator(
        task_id="transform_task",
        function_name="exchange-rate-transform",
        payload=json.dumps({"date": "{{ ds }}"}),
        aws_conn_id="aws_default",
    )

    load_task = SnowflakeOperator(
        task_id="load_task",
        sql=COPY_SQL,
        snowflake_conn_id="snowflake_default",
    )

    ingest_task >> transform_task >> load_task
