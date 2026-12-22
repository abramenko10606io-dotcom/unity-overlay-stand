"""Audio proxy with HTTP Range support and HLS playlist rewriting."""
from __future__ import annotations

import asyncio
import re
import time
from typing import AsyncIterator
from urllib.parse import urlencode, urljoin, urlsplit

import httpx
from fastapi import APIRouter, Depends, HTTPException, Request
from fastapi.responses import JSONResponse, Response, StreamingResponse

from app.api.deps import registry, require_api_key, tokens
from app.api.ranges import Unsatisfiable, parse_range
from app.core.config import Tokens
from app.core.security import sign, verify
from app.models import Track, stream_path
from app.providers.base import ProviderError
from app.providers.registry import Registry

router = APIRouter()
CHUNK = 64 * 1024
MAX_BUFFER = 80 * 1024 * 1024
SEGMENT_TTL = 6 * 3600


def _hints(provider: str, track_id: str, request: Request) -> Track | None:
    query = request.query_params
    title = query.get("title", "")[:300]
    if not title or provider not in ("yandex", "spotify", "soundcloud"):
        return None
    duration = query.get("duration_ms", "")
    artist = query.get("artist", "")[:200]
    return Track(
        id=track_id, provider=provider, title=title,
        artists=[artist] if artist else [],
        duration_ms=int(duration) if duration.isdigit() else None,
        isrc=query.get("isrc") or None,
    )


@router.get("/resolve/{provider}/{track_id}", dependencies=[Depends(require_api_key)])
async def resolve(
    provider: str,
    track_id: str,
    request: Request,
    fallback: bool = True,
    reg: Registry = Depends(registry),
    tok: Tokens = Depends(tokens),
):
    """Tell the player which source will serve a track and in which format."""
    found = await reg.resolve_stream(
        provider, track_id, tok, _hints(provider, track_id, request), fallback
    )
    return {
        "provider": found.provider,
        "track_id": found.track_id,
        "kind": found.info.kind,
        "mime": found.info.mime,
        "path": stream_path(found.provider, found.track_id),
    }


def _rewrite_hls(text: str, base: str, secret: str) -> str:
    expires = int(time.time()) + SEGMENT_TTL

    def proxied(uri: str) -> str:
        absolute = urljoin(base, uri)
        signature = sign(secret, f"{expires}:{absolute}")
        # Relative to /stream/{provider}/{id}, so reverse-proxy prefixes keep working.
        query = urlencode({"u": absolute, "e": expires, "s": signature})
        return f"../../stream-segment?{query}"

    lines = []
    for line in text.splitlines():
        if line.startswith("#"):
            line = re.sub(r'URI="([^"]+)"', lambda m: f'URI="{proxied(m[1])}"', line)
        elif line.strip():
            line = proxied(line.strip())
        lines.append(line)
    return "\n".join(lines) + "\n"


async def _open(client: httpx.AsyncClient, url: str, headers: dict) -> httpx.Response:
    request = client.build_request(
        "GET", url, headers={**headers, "Accept-Encoding": "identity"},
        timeout=httpx.Timeout(20, read=60),
    )
    try:
        return await client.send(request, stream=True, follow_redirects=True)
    except httpx.HTTPError:
        raise HTTPException(502, "Не удалось подключиться к аудиосерверу") from None


async def _relay(upstream: httpx.Response, skip: int = 0, limit: int | None = None):
    """Forward the body, optionally cutting out the [skip, skip+limit) window."""
    try:
        async for chunk in upstream.aiter_raw(CHUNK):
            if skip:
                if len(chunk) <= skip:
                    skip -= len(chunk)
                    continue
                chunk, skip = chunk[skip:], 0
            if limit is not None:
                chunk = chunk[:limit]
                limit -= len(chunk)
            yield chunk
            if limit == 0:
                break
    except httpx.HTTPError:
        return  # the player will re-request the remaining range
    finally:
        await upstream.aclose()


async def _empty() -> AsyncIterator[bytes]:
    return
    yield  # pragma: no cover


async def proxy_response(
    upstream: httpx.Response, range_header: str | None, mime: str, head: bool,
    extra: dict[str, str],
) -> Response:
    content_type = upstream.headers.get("content-type", "")
    if not content_type.startswith(("audio/", "video/")):
        content_type = mime
    headers = {"Accept-Ranges": "bytes", "Cache-Control": "no-store", **extra}
    status = upstream.status_code
    skip, limit = 0, None
    length = upstream.headers.get("content-length")

    if status in (206, 416):
        for name in ("content-range", "content-length"):
            if name in upstream.headers:
                headers[name.title()] = upstream.headers[name]
    elif range_header and length and length.isdigit():
        # Upstream ignored Range: cut the window out of the full body ourselves.
        total = int(length)
        try:
            window = parse_range(range_header, total)
        except Unsatisfiable:
            await upstream.aclose()
            return Response(status_code=416, headers={**headers, "Content-Range": f"bytes */{total}"})
        if window:
            start, end = window
            status, skip, limit = 206, start, end - start + 1
            headers["Content-Range"] = f"bytes {start}-{end}/{total}"
        headers["Content-Length"] = str(limit if limit is not None else total)
    elif range_header:
        # Unknown size: buffer the file so that seeking still works.
        body = bytearray()
        async for chunk in _relay(upstream):
            body.extend(chunk)
            if len(body) > MAX_BUFFER:
                raise HTTPException(502, "Файл слишком большой")
        total = len(body)
        try:
            window = parse_range(range_header, total)
        except Unsatisfiable:
            return Response(status_code=416, headers={**headers, "Content-Range": f"bytes */{total}"})
        if window:
            start, end = window
            headers["Content-Range"] = f"bytes {start}-{end}/{total}"
            return Response(bytes(body[start : end + 1]), 206, headers, content_type)
        return Response(bytes(body), 200, headers, content_type)
    elif length:
        headers["Content-Length"] = length

    if head:
        await upstream.aclose()
        return StreamingResponse(_empty(), status, headers, content_type)
    return StreamingResponse(_relay(upstream, skip, limit), status, headers, content_type)


@router.api_route(
    "/stream/{provider}/{track_id}",
    methods=["GET", "HEAD"],
    dependencies=[Depends(require_api_key)],
)
async def stream(
    provider: str,
    track_id: str,
    request: Request,
    fallback: bool = True,
    reg: Registry = Depends(registry),
    tok: Tokens = Depends(tokens),
):
    range_header = request.headers.get("range")
    head = request.method == "HEAD"
    for attempt in (1, 2):
        try:
            found = await reg.resolve_stream(
                provider, track_id, tok, _hints(provider, track_id, request), fallback
            )
        except asyncio.TimeoutError:
            raise HTTPException(504, "Источник не ответил вовремя") from None
        info = found.info
        upstream_headers = dict(info.headers)
        if range_header and info.kind == "progressive":
            upstream_headers["Range"] = range_header
        upstream = await _open(reg.client, info.url, upstream_headers)
        if upstream.status_code < 400 or upstream.status_code == 416:
            break
        await upstream.aclose()
        reg.forget_stream(provider, track_id, tok)  # signed URL expired
        if attempt == 2:
            raise HTTPException(502, f"Аудиосервер вернул HTTP {upstream.status_code}")

    extra = {"X-Resolved-Provider": found.provider, "X-Resolved-Id": found.track_id}
    if info.kind == "hls":
        try:
            text = (await upstream.aread()).decode("utf-8", "replace")
        finally:
            await upstream.aclose()
        playlist = _rewrite_hls(text, str(upstream.url), reg.settings.signing_secret)
        return Response(
            playlist, 200, {"Cache-Control": "no-store", **extra},
            "application/vnd.apple.mpegurl",
        )
    return await proxy_response(upstream, range_header, info.mime, head, extra)


@router.api_route("/stream-segment", methods=["GET", "HEAD"])
async def segment(u: str, e: int, s: str, request: Request, reg: Registry = Depends(registry)):
    """HLS segments. Only URLs signed by this server are fetched (no open proxy)."""
    if e < time.time() or not verify(reg.settings.signing_secret, f"{e}:{u}", s):
        raise HTTPException(403, "Подпись недействительна")
    if urlsplit(u).scheme != "https":
        raise HTTPException(400, "Недопустимый адрес")
    range_header = request.headers.get("range")
    upstream = await _open(reg.client, u, {"Range": range_header} if range_header else {})
    if upstream.status_code >= 400 and upstream.status_code != 416:
        await upstream.aclose()
        raise HTTPException(502, f"Аудиосервер вернул HTTP {upstream.status_code}")
    return await proxy_response(
        upstream, range_header, "audio/mp4", request.method == "HEAD", {}
    )


def provider_error_response(exc: ProviderError) -> JSONResponse:
    status = exc.status if exc.status in (401, 403, 404, 429, 504) else 502
    return JSONResponse(
        {"detail": exc.message, "code": exc.code, "provider": exc.provider}, status
    )
