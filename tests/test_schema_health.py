"""Readiness must reject an empty or outdated database without changing it."""
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

from sqlalchemy import create_engine, text

from app.schema_health import schema_is_current


class SchemaHealthTests(unittest.TestCase):
    def setUp(self):
        self.engine = create_engine("sqlite://")

    def tearDown(self):
        self.engine.dispose()

    def test_empty_database_is_not_ready(self):
        with self.engine.connect() as connection:
            self.assertFalse(schema_is_current(connection))

    def test_wrong_revision_is_not_ready(self):
        self._stamp("outdated")
        with self.engine.connect() as connection:
            self.assertFalse(schema_is_current(connection))

    def test_current_revision_is_ready(self):
        self._stamp("6fff5aa1c94c")
        with self.engine.connect() as connection:
            self.assertTrue(schema_is_current(connection))

    def test_missing_migration_directory_fails_closed(self):
        with TemporaryDirectory() as directory:
            with self.engine.connect() as connection:
                self.assertFalse(schema_is_current(connection, Path(directory)))

    def _stamp(self, revision):
        with self.engine.begin() as connection:
            connection.execute(text("CREATE TABLE alembic_version (version_num VARCHAR(32) PRIMARY KEY)"))
            connection.execute(text("INSERT INTO alembic_version VALUES (:revision)"), {"revision": revision})
