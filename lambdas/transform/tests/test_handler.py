import io
import json
from unittest.mock import MagicMock, patch

import pyarrow.parquet as pq
import pytest


@pytest.fixture(autouse=True)
def set_env(monkeypatch):
    monkeypatch.setenv("S3_BUCKET", "test-bucket")


RAW_DATA = {
    "date": "2024-01-15",
    "base": "EUR",
    "rates": {"USD": 1.0897, "ARS": 900.5, "GBP": 0.8601},
}


@patch("handler.boto3.client")
def test_handler_success(mock_boto):
    mock_s3 = MagicMock()
    mock_boto.return_value = mock_s3
    mock_s3.get_object.return_value = {
        "Body": MagicMock(read=lambda: json.dumps(RAW_DATA).encode())
    }

    from handler import handler

    result = handler({"date": "2024-01-15"}, {})

    assert result["statusCode"] == 200
    assert result["records"] == 3
    assert result["s3_key"] == "processed/year=2024/month=01/day=15/rates.parquet"

    mock_s3.put_object.assert_called_once()
    call_kwargs = mock_s3.put_object.call_args.kwargs
    assert call_kwargs["Key"] == "processed/year=2024/month=01/day=15/rates.parquet"

    parquet_bytes = call_kwargs["Body"]
    table = pq.read_table(io.BytesIO(parquet_bytes))
    assert table.num_rows == 3
    assert set(table.column_names) == {"rate_date", "base_currency", "target_currency", "rate"}


@patch("handler.boto3.client")
def test_build_table_values(mock_boto):
    from handler import build_table

    table = build_table(RAW_DATA)
    rates = dict(zip(table["target_currency"].to_pylist(), table["rate"].to_pylist()))
    assert rates["USD"] == pytest.approx(1.0897)
    assert rates["GBP"] == pytest.approx(0.8601)
    assert all(r == "EUR" for r in table["base_currency"].to_pylist())
