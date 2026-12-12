
import logging
from pathlib import Path
from time import perf_counter

from fastapi import Depends, FastAPI, HTTPException, Request, status
from fastapi.responses import FileResponse
from fastapi.staticfiles import StaticFiles
from prometheus_client import Counter, Histogram, make_asgi_app
from sqlalchemy import select, text
from sqlalchemy.orm import Session

from app.database import get_db
from app.models import Appointment
from app.schemas import AppointmentCreate, AppointmentResponse, AppointmentUpdate
from app.schema_health import schema_is_current

logger = logging.getLogger(__name__)


app = FastAPI(
    title="Physio API",
    description="Physio appointment management API",
    version="1.0.0",
)

FRONTEND_DIR = Path(__file__).resolve().parent.parent / "frontend"
app.mount(
    "/assets",
    StaticFiles(directory=FRONTEND_DIR / "assets"),
    name="frontend-assets",
)

http_requests = Counter(
    "physio_http_requests",
    "HTTP requests handled by the Physio API",
    ["method", "route", "status"],
)
http_request_duration = Histogram(
    "physio_http_request_duration_seconds",
    "HTTP request duration in seconds",
    ["method", "route"],
)


@app.middleware("http")
async def collect_http_metrics(request: Request, call_next):
    started = perf_counter()
    response = None
    try:
        response = await call_next(request)
        return response
    finally:
        route = request.scope.get("route")
        route_path = getattr(route, "path", "unmatched")
        status_code = str(response.status_code if response else 500)
        http_requests.labels(request.method, route_path, status_code).inc()
        http_request_duration.labels(request.method, route_path).observe(
            perf_counter() - started
        )


app.mount("/metrics", make_asgi_app())


@app.get("/app", include_in_schema=False)
def appointment_frontend():
    return FileResponse(FRONTEND_DIR / "index.html")


@app.get("/")
def root():
    return {
        "application": "Physio API",
        "version": "1.0.0",
        "message": "Application is running",
    }


@app.get("/health/live")
def liveness():
    return {"status": "alive"}


@app.get("/health/ready")
def readiness(db: Session = Depends(get_db)):
    try:
        db.execute(text("SELECT 1"))
        if not schema_is_current(db.connection()):
            raise RuntimeError("Schema does not match this application release")
        return {
            "status": "ready",
            "database": "connected",
        }
    except Exception:
        logger.warning("Database readiness check failed")
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Database or schema unavailable",
        )


@app.post(
    "/api/v1/appointments",
    response_model=AppointmentResponse,
    status_code=status.HTTP_201_CREATED,
)
def create_appointment(
    appointment: AppointmentCreate,
    db: Session = Depends(get_db),
):
    db_appointment = Appointment(**appointment.model_dump())

    db.add(db_appointment)
    db.commit()
    db.refresh(db_appointment)

    return db_appointment


@app.get(
    "/api/v1/appointments",
    response_model=list[AppointmentResponse],
)
def get_appointments(db: Session = Depends(get_db)):
    statement = select(Appointment).order_by(Appointment.id)

    return db.scalars(statement).all()


@app.get(
    "/api/v1/appointments/{appointment_id}",
    response_model=AppointmentResponse,
)
def get_appointment(
    appointment_id: int,
    db: Session = Depends(get_db),
):
    appointment = db.get(Appointment, appointment_id)

    if appointment is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Appointment not found",
        )

    return appointment


@app.put(
    "/api/v1/appointments/{appointment_id}",
    response_model=AppointmentResponse,
)
def update_appointment(
    appointment_id: int,
    appointment: AppointmentUpdate,
    db: Session = Depends(get_db),
):
    db_appointment = db.get(Appointment, appointment_id)

    if db_appointment is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Appointment not found",
        )

    for field, value in appointment.model_dump().items():
        setattr(db_appointment, field, value)

    db.commit()
    db.refresh(db_appointment)
    return db_appointment


@app.delete(
    "/api/v1/appointments/{appointment_id}",
    status_code=status.HTTP_204_NO_CONTENT,
)
def delete_appointment(
    appointment_id: int,
    db: Session = Depends(get_db),
):
    appointment = db.get(Appointment, appointment_id)

    if appointment is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Appointment not found",
        )

    db.delete(appointment)
    db.commit()

