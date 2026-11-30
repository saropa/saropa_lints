"""One configurable Ollama endpoint for every i18n script that talks to Ollama.

qwen_engine.py and semantic_check.py each hard-coded ``http://localhost:11434``
and ignored ``OLLAMA_HOST``, the variable Ollama itself reads. A daemon moved to
another port or host was therefore unreachable from the pipeline while
``ollama serve`` (which this pipeline may spawn, inheriting the environment)
listened on the configured address.

Stdlib only; nothing here opens a connection.
"""

from __future__ import annotations

import os
from ipaddress import IPv6Address
from urllib.parse import urlsplit

# Ollama's own documented default, used when OLLAMA_HOST is unset or blank.
DEFAULT_SCHEME = "http"
DEFAULT_HOST = "localhost"
DEFAULT_PORT = 11434
# Ports Ollama assumes when OLLAMA_HOST names a scheme but no port.
_SCHEME_PORTS = {"http": 80, "https": 443}

# OLLAMA_HOST is primarily the daemon's BIND address, so it is often a wildcard.
# A client cannot connect to a wildcard on Windows, so map it to loopback.
# (urlsplit returns IPv6 hosts without brackets, so "[::]" arrives as "::".)
_WILDCARD_HOSTS = {"0.0.0.0", "::"}


def _is_ipv6(text: str) -> bool:
    """True when *text* is an unbracketed IPv6 address with nothing around it."""
    try:
        IPv6Address(text)
    except ValueError:
        return False
    return True


def ollama_base_url(raw: str | None = None) -> str:
    """Base URL (no trailing slash) built from *raw* or ``OLLAMA_HOST``.

    Accepts every form Ollama accepts: ``host``, ``host:port``, ``:port``,
    ``scheme://host[:port]``, a bare IPv6 address, each with an optional path
    prefix (a daemon behind a reverse proxy). Missing parts take Ollama's
    defaults.
    """
    value = (os.environ.get("OLLAMA_HOST", "") if raw is None else raw).strip()
    if not value:
        return f"{DEFAULT_SCHEME}://{DEFAULT_HOST}:{DEFAULT_PORT}"
    # Same port rule as Ollama's envconfig.Host(): no scheme -> 11434; an explicit
    # http:// or https:// without a port -> that scheme's standard port.
    default_port = DEFAULT_PORT
    if "://" in value:
        default_port = _SCHEME_PORTS.get(value.split("://", 1)[0].lower(), DEFAULT_PORT)
    # urlsplit needs a scheme to find the netloc; "host:port" alone would parse
    # "host" as the scheme.
    full = value if "://" in value else f"{DEFAULT_SCHEME}://{value}"
    # A bare "::1" is a whole address, but urlsplit reads its last colon group as
    # a port and raises, which crashed the importing script. Bracket it first.
    prefix, rest = full.split("://", 1)
    netloc, slash, tail = rest.partition("/")
    if _is_ipv6(netloc):
        full = f"{prefix}://[{netloc}]{slash}{tail}"
    parts = urlsplit(full)
    scheme = parts.scheme or DEFAULT_SCHEME
    host = parts.hostname or DEFAULT_HOST
    if host in _WILDCARD_HOSTS:
        host = DEFAULT_HOST
    # An IPv6 literal must be bracketed again inside a URL.
    if ":" in host:
        host = f"[{host}]"
    try:
        port = parts.port or default_port
    except ValueError as exc:
        # A bad port is a typo. Failing loudly beats silently talking to a
        # different daemon than the one the operator configured.
        raise ValueError(f"OLLAMA_HOST={value!r} has an invalid port") from exc
    # Keep a path prefix: dropping it sent API calls to the proxy's root. Callers
    # append "/api/...", so no trailing slash.
    return f"{scheme}://{host}:{port}{parts.path.rstrip('/')}"
