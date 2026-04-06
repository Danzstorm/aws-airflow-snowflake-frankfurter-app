import io
import json
import os
from datetime import date

import boto3
import pyarrow as pa
import pyarrow.parquet as pq

S3_BUCKET = os.environ["S3_BUCKET"]


def read_raw(s3: "boto3.client", target_date: str) -> dict:
    key = f"raw/{target_date}/rates.json"
    obj = s3.get_object(Bucket=S3_BUCKET, Key=key)
    return json.loads(obj["Body"].read())


def build_table(data: dict) -> pa.Table:
    currencies = list(data["rates"].keys())
    return pa.table(
        {
            "rate_date": pa.array([data["date"]] * len(currencies), type=pa.string()),
            "base_currency": pa.array([data["base"]] * len(currencies), type=pa.string()),
            "target_currency": pa.array(currencies, type=pa.string()),
            "rate": pa.array(list(data["rates"].values()), type=pa.float64()),
        }
    )


def write_parquet(s3: "boto3.client", table: pa.Table, target_date: str) -> str:
    year, month, day = target_date.split("-")
    key = f"processed/year={year}/month={month}/day={day}/rates.parquet"

    buffer = io.BytesIO()
    pq.write_table(table, buffer, compression="snappy")
    buffer.seek(0)

    s3.put_object(Bucket=S3_BUCKET, Key=key, Body=buffer.getvalue())
    return key


def handler(event, context):
    target_date = event.get("date", date.today().isoformat())
    s3 = boto3.client("s3")

    data = read_raw(s3, target_date)
    table = build_table(data)
    s3_key = write_parquet(s3, table, target_date)

    return {
        "statusCode": 200,
        "date": target_date,
        "records": len(table),
        "s3_key": s3_key,
    }
