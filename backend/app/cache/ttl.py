"""Small in-memory TTL cache with LRU eviction and request coalescing."""
from __future__ import annotations

import asyncio
import time
from collections import OrderedDict
from typing import Any, Awaitable, Callable, Hashable


class TTLCache:
    def __init__(self, maxsize: int = 1024, clock: Callable[[], float] = time.monotonic):
        self.maxsize = maxsize
        self._clock = clock
        self._data: OrderedDict[Hashable, tuple[float, Any]] = OrderedDict()
        self._pending: dict[Hashable, asyncio.Future] = {}

    def get(self, key: Hashable) -> Any | None:
        item = self._data.get(key)
        if item is None:
            return None
        expires, value = item
        if expires <= self._clock():
            del self._data[key]
            return None
        self._data.move_to_end(key)
        return value

    def set(self, key: Hashable, value: Any, ttl: float) -> None:
        if ttl <= 0:
            return
        self._data[key] = (self._clock() + ttl, value)
        self._data.move_to_end(key)
        while len(self._data) > self.maxsize:
            self._data.popitem(last=False)

    def delete(self, key: Hashable) -> None:
        self._data.pop(key, None)

    async def get_or_load(
        self, key: Hashable, ttl: float, loader: Callable[[], Awaitable[Any]]
    ) -> Any:
        """Return a cached value; concurrent misses share a single loader call."""
        value = self.get(key)
        if value is not None:
            return value
        task = self._pending.get(key)
        if task is None:

            async def run() -> Any:
                try:
                    result = await loader()
                    if result is not None:
                        self.set(key, result, ttl)
                    return result
                finally:
                    self._pending.pop(key, None)

            task = asyncio.ensure_future(run())
            self._pending[key] = task
        return await asyncio.shield(task)
