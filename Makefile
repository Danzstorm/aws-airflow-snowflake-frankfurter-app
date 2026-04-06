.PHONY: setup airflow-up airflow-down deploy test run logs

setup:
	pip install -r requirements-dev.txt

airflow-up:
	cp -n .env.example .env 2>/dev/null || true
	docker compose up -d
	@echo "Airflow UI: http://localhost:8080 (user: airflow / pass: airflow)"

airflow-down:
	docker compose down

deploy:
	cd infra && sam build && sam deploy

test:
	pytest lambdas/ -v

run:
	docker compose exec airflow-webserver airflow dags trigger exchange_rate_pipeline

logs:
	docker compose logs -f airflow-scheduler
