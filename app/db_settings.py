"""Build database URLs without interpolating unescaped credentials."""
import os
from collections.abc import Mapping

from sqlalchemy.engine import URL, make_url


def database_url(environment: Mapping[str, str] | None = None) -> URL:
    values = os.environ if environment is None else environment
    if values.get("DATABASE_URL"):
        return make_url(values["DATABASE_URL"])
    required = ("POSTGRES_USER", "POSTGRES_PASSWORD", "POSTGRES_DB", "POSTGRES_HOST")
    if any(not values.get(key) for key in required):
        raise ValueError("Set DATABASE_URL or all required POSTGRES connection variables")
    return URL.create(
        "postgresql+psycopg", username=values["POSTGRES_USER"],
        password=values["POSTGRES_PASSWORD"], host=values["POSTGRES_HOST"],
        port=int(values.get("POSTGRES_PORT", "5432")), database=values["POSTGRES_DB"],
    )
