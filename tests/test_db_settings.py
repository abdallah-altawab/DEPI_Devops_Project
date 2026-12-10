from unittest import TestCase
from sqlalchemy.engine import make_url

from app.db_settings import database_url


class DatabaseSettingsTests(TestCase):
    def test_existing_url_supported(self):
        self.assertEqual(str(database_url({"DATABASE_URL": "sqlite://"})), "sqlite://")

    def test_password_round_trip(self):
        password = "special@:/?#%password"
        url = database_url({"POSTGRES_USER": "test", "POSTGRES_PASSWORD": password,
                            "POSTGRES_DB": "db", "POSTGRES_HOST": "postgres"})
        self.assertEqual(make_url(url.render_as_string(hide_password=False)).password, password)

    def test_missing_password_fails_fast(self):
        with self.assertRaises(ValueError):
            database_url({"POSTGRES_USER": "test", "POSTGRES_DB": "db", "POSTGRES_HOST": "db"})
