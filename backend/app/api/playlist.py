import asyncio

from fastapi import APIRouter, Depends, HTTPException

from app.api.deps import registry, require_api_key, tokens
from app.core.config import Tokens
from app.models import ImportRequest, Playlist
from app.providers.registry import Registry
from app.providers.urls import UnsupportedUrl, parse_url

router = APIRouter(dependencies=[Depends(require_api_key)])


@router.post("/import/playlist", response_model=Playlist)
async def import_playlist(
    body: ImportRequest,
    reg: Registry = Depends(registry),
    tok: Tokens = Depends(tokens),
):
    try:
        parsed = parse_url(body.url)
    except UnsupportedUrl as exc:
        raise HTTPException(400, str(exc)) from None
    try:
        return await reg.import_playlist(parsed, tok, body.resolve_fallbacks)
    except asyncio.TimeoutError:
        raise HTTPException(504, "Источник не ответил вовремя") from None
