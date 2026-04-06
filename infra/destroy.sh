#!/bin/bash
# ============================================================
# destroy.sh — Elimina todos los recursos AWS del proyecto
# Uso: bash infra/destroy.sh <nombre-del-bucket>
# Ejemplo: bash infra/destroy.sh exchange-rate-lakehouse-tuNombre
# ============================================================

set -e

STACK_NAME="exchange-rate-stack"
BUCKET_NAME=$1

if [ -z "$BUCKET_NAME" ]; then
  echo "ERROR: Falta el nombre del bucket."
  echo "Uso: bash infra/destroy.sh <nombre-del-bucket>"
  echo "Ejemplo: bash infra/destroy.sh exchange-rate-lakehouse-tuNombre"
  exit 1
fi

echo ""
echo "Esto eliminará permanentemente:"
echo "  - Bucket S3: $BUCKET_NAME (y todo su contenido)"
echo "  - Lambdas: exchange-rate-ingest y exchange-rate-transform"
echo "  - Rol IAM: exchange-rate-lambda-role"
echo "  - Stack CloudFormation: $STACK_NAME"
echo ""
read -p "¿Confirmar? (escribe 'si' para continuar): " CONFIRM

if [ "$CONFIRM" != "si" ]; then
  echo "Cancelado."
  exit 0
fi

echo ""
echo "[1/3] Vaciando bucket S3: $BUCKET_NAME ..."
aws s3 rm s3://$BUCKET_NAME --recursive
echo "      Bucket vaciado."

echo "[2/3] Eliminando stack de CloudFormation: $STACK_NAME ..."
aws cloudformation delete-stack --stack-name $STACK_NAME
echo "      Esperando confirmación de AWS (puede tardar ~1 minuto)..."
aws cloudformation wait stack-delete-complete --stack-name $STACK_NAME
echo "      Stack eliminado."

echo "[3/3] Verificando que no queden recursos..."
aws lambda list-functions --query "Functions[?starts_with(FunctionName, 'exchange-rate')].[FunctionName]" --output text

echo ""
echo "Listo. Todos los recursos AWS del proyecto han sido eliminados."
