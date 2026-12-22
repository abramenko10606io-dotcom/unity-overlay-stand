"""FastAPI application factory."""
from __future__ import annotations

import logging
from contextlib import asynccontextmanager

import httpx
from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from app.api import health, playlist, search, stream
from app.core.config import Settings
from app.core.security import RateLimiter, install_log_redaction
from app.providers.base import ProviderError
from app.providers.registry import Registry


def create_app(
    settings: Settings | None = None, transport: httpx.AsyncBaseTransport | None = None
) -> FastAPI:
    settings = settings or Settings()

    @asynccontextmanager
    async def lifespan(app: FastAPI):
        install_log_redaction()
        async with httpx.AsyncClient(
            transport=transport, timeout=settings.provider_timeout
        ) as client:
            app.state.registry = Registry(client, settings)
            yield

    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(name)s: %(message)s")
    app = FastAPI(title="Dotwave proxy", version=health.VERSION, lifespan=lifespan)
    app.state.settings = settings
    limiter = RateLimiter()

    @app.middleware("http")
    async def rate_limit(request: Request, call_next):
        client = request.client.host if request.client else "unknown"
        streaming = request.url.path.startswith("/stream")
        limit = (
            settings.stream_rate_limit_per_minute if streaming else settings.rate_limit_per_minute
        )
        if request.method != "OPTIONS" and not limiter.allow(f"{client}:{streaming}", limit):
            return JSONResponse(
                {"detail": "Слишком много запросов"}, 429, headers={"Retry-After": "30"}
            )
        return await call_next(request)

    app.add_middleware(
        CORSMiddleware,
        allow_origins=settings.cors_origins,
        allow_methods=["GET", "HEAD", "POST", "OPTIONS"],
        allow_headers=["*"],
        expose_headers=["Content-Range", "Accept-Ranges", "Content-Length",
                        "X-Resolved-Provider", "X-Resolved-Id"],
    )

    @app.exception_handler(ProviderError)
    async def on_provider_error(_: Request, exc: ProviderError):
        return stream.provider_error_response(exc)

    for module in (health, search, playlist, stream):
        app.include_router(module.router)
    return app


app = create_app()
