"""HTTP-level negative checks without invoking destructive database fixtures."""
from unittest import TestCase
from unittest.mock import patch

from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import Session

from app.database import get_db
from app.main import app


class ReadinessGateTests(TestCase):
    def test_empty_database_returns_503_but_liveness_survives(self):
        engine = create_engine("sqlite://", connect_args={"check_same_thread": False})

        def database():
            with Session(engine) as session:
                yield session

        with patch.dict(app.dependency_overrides, {get_db: database}):
            with TestClient(app) as client:
                self.assertEqual(client.get("/health/ready").status_code, 503)
                self.assertEqual(client.get("/health/live").status_code, 200)
        engine.dispose()
