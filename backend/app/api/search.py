from typing import Literal

from fastapi import APIRouter, Depends, HTTPException, Query

from app.api.deps import registry, require_api_key, tokens
from app.core.config import PROVIDERS, Tokens
from app.models import ArtistDetails, SearchResponse
from app.providers.registry import Registry

router = APIRouter(dependencies=[Depends(require_api_key)])


@router.get("/search", response_model=SearchResponse)
async def search(
    q: str = Query(min_length=1, max_length=200),
    providers: str = ",".join(PROVIDERS),
    limit: int = Query(20, ge=1, le=50),
    type: Literal["tracks", "playlists", "artists"] = "tracks",
    reg: Registry = Depends(registry),
    tok: Tokens = Depends(tokens),
):
    query = q.strip()
    if not query:
        raise HTTPException(422, "Пустой запрос")
    names = [p.strip().lower() for p in providers.split(",") if p.strip()]
    return await reg.search(query, names, limit, tok, type)


@router.get("/artist/{provider}/{artist_id}", response_model=ArtistDetails)
async def artist(
    provider: str,
    artist_id: str,
    reg: Registry = Depends(registry),
    tok: Tokens = Depends(tokens),
):
    return await reg.get(provider).get_artist(artist_id, tok)
