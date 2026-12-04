"""Cloud SQL connections and transaction-serialized, additive schema initialization."""
import argparse
import json
import os
from pathlib import Path
from functools import lru_cache
from google.cloud.sql.connector import Connector
from sqlalchemy import create_engine, text


@lru_cache(maxsize=1)
def database_engine():
    connector = Connector(refresh_strategy="LAZY")
    password = Path("/etc/hw10/db-password").read_text().strip()
    def connect():
        return connector.connect(os.environ["SQL_INSTANCE"], "pg8000", user=os.environ["DB_USER"],
                                 password=password, db=os.environ["DB_NAME"])
    return create_engine("postgresql+pg8000://", creator=connect, pool_size=3,
                         max_overflow=1, pool_pre_ping=True, pool_recycle=1500)


def initialize():
    with database_engine().begin() as conn:
        conn.execute(text("SELECT pg_advisory_xact_lock(528, 10)"))
        sql = Path(__file__).with_name("schema.sql").read_text()
        for statement in sql.split(";"):
            if statement.strip():
                conn.execute(text(statement))


def dump():
    with database_engine().begin() as conn:
        conn.execute(text("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY"))
        tables = {}
        for table, key in (("requests", "request_id"), ("failed_requests", "failure_id")):
            rows = conn.execute(text(f"SELECT * FROM {table} ORDER BY {key}")).mappings()
            tables[table] = [dict(row) for row in rows]
    print(json.dumps(tables, default=str, indent=2))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=("init", "dump"))
    args = parser.parse_args()
    (initialize if args.action == "init" else dump)()
