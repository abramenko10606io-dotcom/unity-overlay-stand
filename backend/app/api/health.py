import asyncio

from fastapi import APIRouter, Depends, Request

from app.api.deps import registry, tokens
from app.core.config import PROVIDERS, Tokens
from app.providers.registry import Registry

router = APIRouter()
VERSION = "1.0.0"


@router.get("/health")
async def health(
    request: Request,
    probe: bool = False,
    reg: Registry = Depends(registry),
    tok: Tokens = Depends(tokens),
):
    """`probe=true` performs a live request to every provider."""
    async def check(name: str) -> dict:
        provider = reg.providers.get(name)
        if provider is None:
            return {"enabled": False, "available": False, "detail": "Отключён на сервере"}
        if probe:
            try:
                ok, detail = await asyncio.wait_for(
                    provider.health_probe(tok), reg.settings.provider_timeout
                )
            except Exception:
                ok, detail = False, "Источник не отвечает"
        else:
            ok, detail = provider.availability(tok)
        return {"enabled": True, "available": ok, "detail": detail}

    results = await asyncio.gather(*(check(n) for n in PROVIDERS))
    return {
        "status": "ok",
        "service": "dotwave-proxy",
        "version": VERSION,
        "auth_required": bool(reg.settings.proxy_api_key),
        "providers": dict(zip(PROVIDERS, results)),
    }
