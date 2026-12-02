from __future__ import annotations

from collections.abc import AsyncIterator
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.api.v1.health import router as health_router
from app.api.v1.router import api_v1_router
from app.api.v1.ws import report_ws_manager
from app.config import Settings, get_settings
from app.core.errors import register_exception_handlers
from app.core.logging import configure_logging
from app.core.middleware import BodySizeLimitMiddleware, RequestIdMiddleware
from app.db.migrations import ensure_schema_current
from app.db.seeds import seed_reference_data
from app.db.seeds.demo_reports import seed_demo_reports
from app.db.session import get_engine, get_session_factory
from app.services.redis_client import close_redis_clients, get_redis_client, is_redis_enabled
from app.services.storage import get_storage_for_settings


def create_app(settings: Settings | None = None) -> FastAPI:
    """Create and configure the FastAPI application instance."""
    cfg = settings or get_settings()
    configure_logging(log_json=cfg.log_json)

    @asynccontextmanager
    async def lifespan(_app: FastAPI) -> AsyncIterator[None]:
        if not cfg.offline_stub_db:
            engine = get_engine(cfg.database_url)
            await ensure_schema_current(engine)
            factory = get_session_factory(engine)
            async with factory() as session:
                await seed_reference_data(session)
                if cfg.seed_demo_reports and cfg.app_env != "test":
                    await seed_demo_reports(
                        session,
                        storage=get_storage_for_settings(cfg),
                    )
        if cfg.app_env != "test" and is_redis_enabled(cfg):
            redis_client = get_redis_client(cfg)
            if redis_client is not None:
                try:
                    await report_ws_manager.start_redis_subscriber(redis_client)
                except Exception:
                    pass
        try:
            yield
        finally:
            await report_ws_manager.stop_redis_subscriber()
            await close_redis_clients()

    is_prod = cfg.app_env == "production"
    application = FastAPI(
        title=cfg.app_name,
        version="0.1.0",
        debug=cfg.debug,
        docs_url=None if is_prod else "/docs",
        redoc_url=None if is_prod else "/redoc",
        lifespan=lifespan,
    )
    application.state.settings = cfg

    register_exception_handlers(application)

    application.add_middleware(
        BodySizeLimitMiddleware,
        max_body_bytes=cfg.max_request_body_bytes,
    )
    application.add_middleware(
        CORSMiddleware,
        allow_origins=cfg.cors_origins,
        allow_origin_regex=(
            cfg.cors_origin_regex if cfg.app_env in {"development", "test"} else None
        ),
        allow_credentials=True,
        allow_methods=["GET", "POST", "PATCH", "DELETE", "OPTIONS"],
        allow_headers=[
            "Authorization",
            "Content-Type",
            "X-Request-ID",
            "Idempotency-Key",
        ],
    )
    application.add_middleware(RequestIdMiddleware)

    # Root readiness probe (`/health`, `/ready`) + versioned API (`/api/v1/...`)
    application.include_router(health_router)
    application.include_router(api_v1_router, prefix=cfg.api_v1_prefix)

    return application


app = create_app()
