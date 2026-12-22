from __future__ import annotations

import hmac

from fastapi import HTTPException, Request

from app.core.config import Tokens
from app.providers.registry import Registry


def registry(request: Request) -> Registry:
    return request.app.state.registry


def tokens(request: Request) -> Tokens:
    return Tokens.from_headers(request.headers, request.app.state.settings)


def require_api_key(request: Request) -> None:
    expected = request.app.state.settings.proxy_api_key
    if not expected:
        return
    given = request.headers.get("x-proxy-key") or request.query_params.get("key") or ""
    if not hmac.compare_digest(given.encode(), expected.encode()):
        raise HTTPException(401, "Неверный ключ доступа прокси")
