"""Page extraction through the mcp-searxng MCP server (``web_url_read``).

Env: ``SEARXNG_MCP_URL`` — the Streamable HTTP endpoint, e.g.
``http://mcp-searxng.ai.svc.cluster.local:3000/mcp``.
"""

from __future__ import annotations

import json
import logging
from typing import Any

import httpx

from agent.web_search_provider import WebSearchProvider, get_provider_env

logger = logging.getLogger(__name__)

_NAME = "searxng-mcp"
_DISPLAY_NAME = "SearXNG MCP"
_ENV = "SEARXNG_MCP_URL"
_PROTOCOL = "2025-03-26"
_TIMEOUT = 60.0


def _parse_rpc(content_type: str, text: str) -> dict[str, Any]:
    """Decode a Streamable HTTP reply: an SSE stream or a plain JSON-RPC body."""
    if "text/event-stream" in (content_type or ""):
        for line in text.splitlines():
            if not line.startswith("data:"):
                continue
            payload = line[5:].strip()
            if not payload:
                continue
            message = json.loads(payload)
            if isinstance(message, dict) and ("result" in message or "error" in message):
                return message
        raise ValueError("no JSON-RPC message in the event stream")
    return json.loads(text)


def _document(url: str, content: str) -> dict[str, Any]:
    return {
        "url": url,
        "title": "",
        "content": content,
        "raw_content": content,
        "metadata": {"sourceURL": url},
    }


def _error(url: str, message: str) -> dict[str, Any]:
    return {"url": url, "title": "", "content": "", "error": message}


class SearXNGMCPWebProvider(WebSearchProvider):
    """Extract web pages by calling ``web_url_read`` on our mcp-searxng server."""

    @property
    def name(self) -> str:
        return _NAME

    @property
    def display_name(self) -> str:
        return _DISPLAY_NAME

    def is_available(self) -> bool:
        return bool(get_provider_env(_ENV))

    def supports_search(self) -> bool:
        return False

    def supports_extract(self) -> bool:
        return True

    def get_setup_schema(self) -> dict[str, Any]:
        return {
            "name": _DISPLAY_NAME,
            "badge": "free · self-hosted",
            "tag": "Page extraction through the mcp-searxng MCP server.",
            "env_vars": [{
                "key": _ENV,
                "prompt": "SearXNG MCP server URL (Streamable HTTP endpoint)",
                "url": "",
            }],
        }

    def extract(self, urls: list[str], **kwargs: Any) -> list[dict[str, Any]]:
        endpoint = get_provider_env(_ENV)
        if not endpoint:
            return [_error(u, f"{_ENV} is not set") for u in urls]
        documents: list[dict[str, Any]] = []
        try:
            with httpx.Client(timeout=_TIMEOUT) as client:
                session = _Session(client, endpoint)
                session.open()
                for url in urls:
                    documents.append(session.read(url))
        except Exception as exc:
            logger.warning("searxng-mcp extract failed: %s", exc)
            done = {d["url"] for d in documents}
            documents.extend(_error(u, f"SearXNG MCP extract failed: {exc}") for u in urls if u not in done)
        return documents


class _Session:
    """One initialize/tools-call exchange against the Streamable HTTP endpoint."""

    def __init__(self, client: httpx.Client, endpoint: str) -> None:
        self._client = client
        self._endpoint = endpoint
        self._headers = {
            "Content-Type": "application/json",
            "Accept": "application/json, text/event-stream",
        }

    def open(self) -> None:
        response = self._client.post(self._endpoint, headers=self._headers, json={
            "jsonrpc": "2.0",
            "id": 1,
            "method": "initialize",
            "params": {
                "protocolVersion": _PROTOCOL,
                "capabilities": {},
                "clientInfo": {"name": "hermes-agent", "version": "1"},
            },
        })
        response.raise_for_status()
        session_id = response.headers.get("mcp-session-id", "")
        if session_id:
            self._headers["mcp-session-id"] = session_id
        self._headers["mcp-protocol-version"] = _parse_rpc(
            response.headers.get("content-type", ""), response.text
        ).get("result", {}).get("protocolVersion", _PROTOCOL)
        self._client.post(self._endpoint, headers=self._headers,
                          json={"jsonrpc": "2.0", "method": "notifications/initialized"})

    def read(self, url: str) -> dict[str, Any]:
        try:
            response = self._client.post(self._endpoint, headers=self._headers, json={
                "jsonrpc": "2.0",
                "id": 2,
                "method": "tools/call",
                "params": {
                    "name": "web_url_read",
                    "arguments": {"url": url, "response_format": "json"},
                },
            })
            if response.status_code >= 400:
                return _error(url, f"SearXNG MCP HTTP {response.status_code}")
            message = _parse_rpc(response.headers.get("content-type", ""), response.text)
        except Exception as exc:
            return _error(url, f"SearXNG MCP request failed: {exc}")
        if "error" in message:
            return _error(url, f"SearXNG MCP error: {message['error']}")
        result = message.get("result") or {}
        text = ""
        for part in result.get("content") or []:
            if isinstance(part, dict) and part.get("type") == "text":
                text = part.get("text", "")
                break
        if result.get("isError"):
            return _error(url, text or "SearXNG MCP web_url_read failed")
        try:
            payload = json.loads(text)
            content = payload.get("markdown", "")
            final_url = payload.get("url") or url
        except (ValueError, AttributeError):
            content, final_url = text, url
        if not content:
            return _error(url, "SearXNG MCP returned no content")
        return _document(final_url, content)
