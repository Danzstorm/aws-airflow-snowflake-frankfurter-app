import json
from unittest.mock import MagicMock, patch

import pytest


@pytest.fixture(autouse=True)
def set_env(monkeypatch):
    monkeypatch.setenv("S3_BUCKET", "test-bucket")


@patch("handler.boto3.client")
@patch("handler.requests.get")
def test_handler_success(mock_get, mock_boto):
    api_response = {
        "date": "2024-01-15",
        "base": "EUR",
        "rates": {"USD": 1.0897, "ARS": 900.5, "GBP": 0.8601},
    }
    mock_get.return_value.json.return_value = api_response
    mock_get.return_value.raise_for_status = MagicMock()

    mock_s3 = MagicMock()
    mock_boto.return_value = mock_s3

    from handler import handler

    result = handler({"date": "2024-01-15"}, {})

    assert result["statusCode"] == 200
    assert result["date"] == "2024-01-15"
    assert result["currencies"] == 3
    assert result["s3_key"] == "raw/2024-01-15/rates.json"

    mock_s3.put_object.assert_called_once()
    call_kwargs = mock_s3.put_object.call_args.kwargs
    assert call_kwargs["Bucket"] == "test-bucket"
    assert call_kwargs["Key"] == "raw/2024-01-15/rates.json"
    saved = json.loads(call_kwargs["Body"])
    assert saved["base"] == "EUR"


@patch("handler.boto3.client")
@patch("handler.requests.get")
def test_handler_uses_today_when_no_date(mock_get, mock_boto):
    from datetime import date

    mock_get.return_value.json.return_value = {
        "date": date.today().isoformat(),
        "base": "EUR",
        "rates": {"USD": 1.09},
    }
    mock_get.return_value.raise_for_status = MagicMock()
    mock_boto.return_value = MagicMock()

    from handler import handler

    result = handler({}, {})
    assert result["date"] == date.today().isoformat()
