#!/bin/sh
set -eu

if [ "${RUN_MIGRATIONS_ON_START:-false}" = "true" ]; then
    echo "Checking Alembic baseline state..."
    python -m app.db.migrations
    echo "Running Alembic migrations before API startup..."
    alembic upgrade head
fi

exec uvicorn app.main:app --host 0.0.0.0 --port "${PORT:-8000}"
