"""SearXNG MCP extract plugin — self-hosted page reads via mcp-searxng (``SEARXNG_MCP_URL``)."""
from __future__ import annotations

from .provider import SearXNGMCPWebProvider


def register(ctx) -> None:
    ctx.register_web_search_provider(SearXNGMCPWebProvider())
