"""Read-only schema compatibility gate shared by readiness and deployment checks."""
from pathlib import Path

from alembic.config import Config
from alembic.runtime.migration import MigrationContext
from alembic.script import ScriptDirectory


def schema_is_current(connection, migration_directory: Path | None = None) -> bool:
    directory = migration_directory or Path(__file__).resolve().parents[1] / "alembic"
    config = Config()
    config.set_main_option("script_location", str(directory).replace("%", "%%"))
    expected = frozenset(ScriptDirectory.from_config(config).get_heads())
    actual = frozenset(MigrationContext.configure(connection).get_current_heads())
    return bool(expected) and actual == expected
