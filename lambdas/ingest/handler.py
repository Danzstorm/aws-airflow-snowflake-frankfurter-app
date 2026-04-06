import json
import os
from datetime import date

import boto3
import requests

S3_BUCKET = os.environ["S3_BUCKET"]
API_BASE_URL = "https://api.frankfurter.app"


def fetch_rates(target_date: str) -> dict:
    url = f"{API_BASE_URL}/{target_date}"
    response = requests.get(url, timeout=15)
    response.raise_for_status()
    return response.json()


def write_to_s3(data: dict, target_date: str) -> str:
    s3 = boto3.client("s3")
    key = f"raw/{target_date}/rates.json"
    s3.put_object(
        Bucket=S3_BUCKET,
        Key=key,
        Body=json.dumps(data),
        ContentType="application/json",
    )
    return key


def handler(event, context):
    target_date = event.get("date", date.today().isoformat())

    data = fetch_rates(target_date)
    s3_key = write_to_s3(data, target_date)

    return {
        "statusCode": 200,
        "date": target_date,
        "base": data["base"],
        "currencies": len(data["rates"]),
        "s3_key": s3_key,
    }
