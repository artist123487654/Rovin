"""Concurrent RSS/Atom fetcher with conditional HTTP, per-host rate limiting,
interval scheduling, failure isolation, SSRF/redirect guards, and size caps."""

from __future__ import annotations

import ipaddress
import os
import socket
import threading
import time
import urllib.error
import urllib.request
import zlib
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from email.utils import parsedate_to_datetime
from typing import Any, Callable
from urllib.parse import urlsplit

from .db import IntelligenceDB
from .feed_parser import ParsedEntry, parse_feed
from .json_parser import parse_json_feed
from .text_utils import (
    extract_paragraphs_from_html,
    format_iso_utc,
    is_valid_http_url,
    parse_iso_utc,
    utc_now,
)

DEFAULT_USER_AGENT = "YourRadar/1.0 (RSS/Atom Reader)"
DEFAULT_FEED_ACCEPT = "application/rss+xml, application/atom+xml, application/xml, text/xml;q=0.9, */*;q=0.8"
DEFAULT_JSON_ACCEPT = "application/json, */*;q=0.8"
MAX_FEED_BYTES = 5 * 1024 * 1024  # 5 MiB raw/decompressed cap for RSS/Atom feeds
MAX_ARTICLE_BYTES = 2 * 1024 * 1024  # 2 MiB cap for on-demand article HTML
MAX_REDIRECTS = 5


def _env_allow_private() -> bool:
    return os.environ.get("YOURRADAR_ALLOW_PRIVATE_HOSTS", "").strip().lower() in (
        "1",
        "true",
        "yes",
    )


def _is_blocked_ip(ip_str: str) -> bool:
    try:
        ip = ipaddress.ip_address(ip_str)
    except ValueError:
        return True
    return bool(
        ip.is_private
        or ip.is_loopback
        or ip.is_link_local
        or ip.is_multicast
        or ip.is_reserved
        or ip.is_unspecified
    )


def validate_url_target(url: str, *, allow_private_hosts: bool = False) -> None:
    """Validate http(s) URL and block loopback/private/link-local hosts unless opted in."""
    if not is_valid_http_url(url):
        raise ValueError(f"Blocked non-http(s) or invalid URL: {url}")
    if allow_private_hosts:
        return

    parts = urlsplit(url)
    host = parts.hostname or ""
    port = parts.port or (443 if parts.scheme.lower() == "https" else 80)

    # Literal IP check first
    try:
        ipaddress.ip_address(host)
        if _is_blocked_ip(host):
            raise ValueError(f"Blocked private/local IP target: {host}")
        return
    except ValueError as exc:
        if "Blocked private/local" in str(exc):
            raise

    # Resolve DNS and ensure no resolved address points to local/private networks
    try:
        infos = socket.getaddrinfo(host, port, type=socket.SOCK_STREAM)
    except OSError as exc:
        raise ValueError(f"DNS resolution failed for {host}: {exc}") from exc

    if not infos:
        raise ValueError(f"No addresses resolved for {host}")
    for info in infos:
        addr = info[4][0]
        if _is_blocked_ip(addr):
            raise ValueError(f"Blocked private/local network address {addr} for {host}")


class _SafeRedirectHandler(urllib.request.HTTPRedirectHandler):
    def __init__(self, *, allow_private_hosts: bool, max_redirects: int = MAX_REDIRECTS) -> None:
        super().__init__()
        self.allow_private_hosts = allow_private_hosts
        self.max_redirects = max_redirects

    def redirect_request(self, req, fp, code, msg, headers, newurl):  # type: ignore[override]
        count = int(getattr(req, "_om_redirect_count", 0)) + 1
        if count > self.max_redirects:
            raise urllib.error.HTTPError(
                newurl, code, f"Too many redirects (>{self.max_redirects})", headers, fp
            )
        try:
            validate_url_target(
                newurl, allow_private_hosts=self.allow_private_hosts
            )
        except ValueError as exc:
            raise urllib.error.URLError(str(exc)) from exc

        new_req = super().redirect_request(req, fp, code, msg, headers, newurl)
        if new_req is not None:
            new_req._om_redirect_count = count  # type: ignore[attr-defined]
        return new_req


class HostRateLimiter:
    """Thread-safe per-host rate limiter so concurrent workers respect host pacing."""

    def __init__(self, min_interval_sec: float = 1.0) -> None:
        self.min_interval_sec = max(0.0, float(min_interval_sec))
        self._guard = threading.Lock()
        self._host_locks: dict[str, threading.Lock] = {}
        self._last_ts: dict[str, float] = {}

    def wait(self, url: str) -> None:
        if self.min_interval_sec <= 0:
            return
        host = (urlsplit(url).hostname or "").lower()
        if not host:
            return
        with self._guard:
            lock = self._host_locks.get(host)
            if lock is None:
                lock = threading.Lock()
                self._host_locks[host] = lock
        with lock:
            now = time.monotonic()
            last = self._last_ts.get(host)
            if last is not None:
                wait_for = self.min_interval_sec - (now - last)
                if wait_for > 0:
                    time.sleep(wait_for)
            self._last_ts[host] = time.monotonic()


@dataclass(slots=True)
class HttpResult:
    status: int
    body: bytes = b""
    etag: str | None = None
    last_modified: str | None = None
    error: str = ""
    final_url: str = ""
    timed_out: bool = False
    retry_after: str = ""


def _read_bounded(resp: Any, max_bytes: int) -> bytes:
    chunks: list[bytes] = []
    total = 0
    while True:
        chunk = resp.read(65536)
        if not chunk:
            break
        total += len(chunk)
        if total > max_bytes:
            raise ValueError(f"Response body exceeds limit ({max_bytes} bytes)")
        chunks.append(chunk)
    return b"".join(chunks)


def _decompress_bounded(body: bytes, encoding: str, max_bytes: int) -> bytes:
    enc = (encoding or "").lower().strip()
    if not enc or enc == "identity":
        return body

    def _run_zlib(wbits: int) -> bytes:
        d = zlib.decompressobj(wbits)
        out = d.decompress(body, max_bytes + 1)
        if len(out) > max_bytes or d.unconsumed_tail:
            raise ValueError(f"Decompressed body exceeds limit ({max_bytes} bytes)")
        tail = d.flush(max_bytes + 1 - len(out))
        if len(out) + len(tail) > max_bytes:
            raise ValueError(f"Decompressed body exceeds limit ({max_bytes} bytes)")
        return out + tail

    if enc == "gzip":
        return _run_zlib(16 + zlib.MAX_WBITS)
    if enc == "deflate":
        try:
            return _run_zlib(zlib.MAX_WBITS)
        except zlib.error:
            return _run_zlib(-zlib.MAX_WBITS)
    return body


def http_get(
    url: str,
    *,
    etag: str = "",
    last_modified: str = "",
    timeout: float = 15.0,
    rate_limiter: HostRateLimiter | None = None,
    accept: str = DEFAULT_FEED_ACCEPT,
    user_agent: str = DEFAULT_USER_AGENT,
    max_bytes: int = MAX_FEED_BYTES,
    allow_private_hosts: bool | None = None,
) -> HttpResult:
    """Perform bounded HTTP GET with conditional headers, gzip, and SSRF/redirect guards."""
    allow_priv = _env_allow_private() if allow_private_hosts is None else allow_private_hosts
    try:
        validate_url_target(url, allow_private_hosts=allow_priv)
    except ValueError as exc:
        return HttpResult(status=0, error=str(exc))

    if rate_limiter is not None:
        rate_limiter.wait(url)

    headers = {
        "User-Agent": user_agent,
        "Accept": accept,
        "Accept-Encoding": "gzip, deflate",
    }
    if etag:
        headers["If-None-Match"] = etag
    if last_modified:
        headers["If-Modified-Since"] = last_modified

    opener = urllib.request.build_opener(
        _SafeRedirectHandler(allow_private_hosts=allow_priv)
    )
    req = urllib.request.Request(url, headers=headers, method="GET")
    try:
        with opener.open(req, timeout=timeout) as resp:
            status = int(getattr(resp, "status", 200))
            raw = _read_bounded(resp, max_bytes=max_bytes)
            body = _decompress_bounded(
                raw, resp.headers.get("Content-Encoding", ""), max_bytes=max_bytes
            )
            return HttpResult(
                status=status,
                body=body,
                etag=resp.headers.get("ETag"),
                last_modified=resp.headers.get("Last-Modified"),
                final_url=resp.geturl() or url,
            )
    except urllib.error.HTTPError as err:
        err_url = err.geturl() if hasattr(err, "geturl") else url
        if err.code == 304:
            return HttpResult(
                status=304,
                etag=err.headers.get("ETag") if err.headers else None,
                last_modified=err.headers.get("Last-Modified") if err.headers else None,
                final_url=err_url or url,
            )
        return HttpResult(
            status=int(err.code),
            error=f"HTTP {err.code}: {err.reason}",
            retry_after=err.headers.get("Retry-After", "") if err.headers else "",
            final_url=err_url or url,
        )
    except (urllib.error.URLError, TimeoutError, OSError, zlib.error, ValueError) as exc:
        return HttpResult(
            status=0, error=str(exc),
            timed_out=isinstance(getattr(exc, "reason", exc), TimeoutError),
        )


def fetch_article_body(
    url: str,
    *,
    timeout: float = 15.0,
    rate_limiter: HostRateLimiter | None = None,
    allow_private_hosts: bool | None = None,
    report_timeout: bool = False,
) -> str:
    """On-demand single-article HTML body extraction with size and SSRF caps."""
    res = http_get(
        url,
        timeout=timeout,
        rate_limiter=rate_limiter,
        accept="text/html,application/xhtml+xml,text/plain;q=0.9,*/*;q=0.8",
        max_bytes=MAX_ARTICLE_BYTES,
        allow_private_hosts=allow_private_hosts,
    )
    if report_timeout and res.timed_out:
        raise TimeoutError("Article source timed out")
    if res.error or not (200 <= res.status < 300) or not res.body:
        return ""
    html_text = res.body.decode("utf-8", errors="replace")
    paragraphs = extract_paragraphs_from_html(html_text)
    return "\n\n".join(paragraphs)


def _retry_at(header: str, state: dict[str, Any], now: datetime) -> str:
    """Honor Retry-After (seconds or HTTP date), otherwise back off 5 min to 6 h."""
    value = (header or "").strip()
    try:
        if value.isascii() and value.isdecimal():
            until = now + timedelta(seconds=int(value))
        else:
            until = parsedate_to_datetime(value)
            if until.tzinfo is None:
                until = until.replace(tzinfo=timezone.utc)
        if until > now:
            return format_iso_utc(until)
    except (ValueError, TypeError, OverflowError):
        pass
    count = state.get("consecutive_errors", 0) if state.get("last_status") == 429 else 0
    delay_minutes = min(360, 5 * 2 ** min(count, 7))
    return format_iso_utc(now + timedelta(minutes=delay_minutes))


def is_source_due(
    source_state: dict[str, Any] | None,
    interval_minutes: int,
    *,
    now: datetime,
) -> bool:
    if not source_state:
        return True
    retry = parse_iso_utc(source_state.get("retry_at"))
    if retry:
        return now >= retry
    last_fetch = parse_iso_utc(source_state.get("last_fetch_at"))
    if last_fetch is None:
        return True
    return (now - last_fetch).total_seconds() >= max(1, interval_minutes) * 60


def parse_source(source: dict[str, Any], response: HttpResult, fetched_at: str) -> list[ParsedEntry]:
    """One parser dispatch for preview, registration, and periodic collection."""
    if source.get("kind") == "json":
        return parse_json_feed(response.body, source["json"], base_url=response.final_url or source["url"])
    return parse_feed(response.body, fetched_at_iso=fetched_at)


def fetch_sources(
    db: IntelligenceDB,
    sources_cfg: list[dict[str, Any]],
    *,
    source_ids: list[str] | None = None,
    category: str | None = None,
    force: bool = False,
    concurrency: int = 6,
    per_host_delay: float = 1.0,
    timeout: float = 15.0,
    now: datetime | None = None,
    together: bool = False,
    should_stop: Callable[[], bool] | None = None,
    allow_private_hosts: bool | None = None,
) -> dict[str, Any]:
    """Fetch due enabled sources concurrently with full per-source failure isolation."""
    now_dt = now or utc_now()
    now_iso = format_iso_utc(now_dt)
    db.sync_sources(sources_cfg)

    wanted_ids = set(source_ids) if source_ids else None
    to_fetch: list[tuple[dict[str, Any], dict[str, Any]]] = []
    retries: list[tuple[dict[str, Any], dict[str, Any]]] = []
    cooling: dict[str, str] = {}
    skipped_disabled = 0
    skipped_not_due = 0

    for src in sources_cfg:
        if wanted_ids is not None and src["id"] not in wanted_ids:
            continue
        if category and src["category"].lower() != category.lower():
            continue
        if not src["enabled"] and not (wanted_ids is not None and force):
            skipped_disabled += 1
            continue

        state = db.get_source_state(src["id"]) or {}
        # A synchronized round or a forced fetch must not defeat a server cooldown.
        retry = parse_iso_utc(state.get("retry_at"))
        if retry:
            if now_dt >= retry:
                retries.append((src, state))
            else:
                cooling[src["id"]] = state["retry_at"]
            continue
        if not force and not together and not is_source_due(state, src["interval_minutes"], now=now_dt):
            skipped_not_due += 1
            continue
        to_fetch.append((src, state))

    # Align staggered feeds on the next due round without disabling conditional GETs.
    if together and not force:
        previous = [(src, state) for src, state in to_fetch if state.get("last_fetch_at")]
        if previous and not any(is_source_due(state, src["interval_minutes"], now=now_dt)
                                for src, state in previous):
            skipped_not_due = len(to_fetch)
            to_fetch.clear()

    # A due retry is independent of the normal round and cannot pull it forward.
    to_fetch.extend(retries)
    rate_limiter = HostRateLimiter(min_interval_sec=per_host_delay)

    def _worker(
        src: dict[str, Any], state: dict[str, Any]
    ) -> tuple[dict[str, Any], HttpResult, list[ParsedEntry], str] | None:
        if should_stop and should_stop():
            return None
        try:
            etag = "" if force else str(state.get("etag") or "")
            last_mod = "" if force else str(state.get("last_modified") or "")
            is_json = src.get("kind") == "json"
            res = http_get(
                src["url"],
                etag=etag,
                last_modified=last_mod,
                timeout=timeout,
                rate_limiter=rate_limiter,
                accept=DEFAULT_JSON_ACCEPT if is_json else DEFAULT_FEED_ACCEPT,
                allow_private_hosts=allow_private_hosts,
            )
            if res.status == 304 and not state.get("last_ok_at"):
                return (src, res, [], "Unexpected HTTP 304 before first successful fetch")
            if res.error or res.status == 304:
                return (src, res, [], res.error)
            if not (200 <= res.status < 300):
                return (src, res, [], f"HTTP {res.status}")
            entries = parse_source(src, res, now_iso)
            if not entries:
                return (src, res, [], "Empty feed (0 valid entries)")
            return (src, res, entries, "")
        except Exception as exc:  # noqa: BLE001
            return (src, HttpResult(status=0), [], f"Worker error: {exc}")

    fetched_ok = 0
    not_modified = 0
    failed = 0
    total_filtered = 0
    total_inserted = 0
    total_updated = 0
    total_duplicates = 0
    total_new_groups = 0
    per_source_results: list[dict[str, Any]] = []

    if to_fetch:
        workers = max(1, min(concurrency, len(to_fetch)))
        with ThreadPoolExecutor(max_workers=workers) as pool:
            futures = {
                pool.submit(_worker, src, state): (src, state) for src, state in to_fetch
            }
            for fut in as_completed(futures):
                orig_src, state = futures[fut]
                try:
                    result = fut.result()
                    if result is None:
                        continue
                    src, res, entries, err = result
                except Exception as exc:  # noqa: BLE001
                    src = orig_src
                    res = HttpResult(status=0)
                    entries = []
                    err = f"Unexpected worker failure: {exc}"

                sid = src["id"]
                if err:
                    failed += 1
                    retry_at = ""
                    if res.status == 429:
                        retry_at = _retry_at(res.retry_after, state, now or utc_now())
                        cooling[sid] = retry_at
                        err = f"{err} · retry at {retry_at}"
                    db.record_source_error(
                        sid, status=res.status, error=err, fetched_at=now_iso, retry_at=retry_at
                    )
                    per_source_results.append(
                        {
                            "source_id": sid,
                            "name": src["name"],
                            "status": res.status,
                            "outcome": "error",
                            "error": err,
                            "retry_at": retry_at,
                        }
                    )
                elif res.status == 304:
                    not_modified += 1
                    db.record_source_success(
                        sid,
                        status=304,
                        etag=res.etag,
                        last_modified=res.last_modified,
                        fetched_at=now_iso,
                        items_added=0,
                    )
                    per_source_results.append(
                        {
                            "source_id": sid,
                            "name": src["name"],
                            "status": 304,
                            "outcome": "not_modified",
                        }
                    )
                else:
                    try:
                        ing = db.ingest_feed(src, entries, fetched_at=now_iso, status=res.status,
                                             etag=res.etag, last_modified=res.last_modified)
                    except Exception as exc:  # noqa: BLE001
                        failed += 1
                        err_msg = f"Ingest error: {exc}"
                        db.record_source_error(
                            sid, status=res.status, error=err_msg, fetched_at=now_iso
                        )
                        per_source_results.append(
                            {
                                "source_id": sid,
                                "name": src["name"],
                                "status": res.status,
                                "outcome": "error",
                                "error": err_msg,
                            }
                        )
                        continue

                    fetched_ok += 1
                    total_filtered += ing["filtered"]
                    total_inserted += ing["inserted"]
                    total_updated += ing["updated"]
                    total_duplicates += ing["duplicates"]
                    total_new_groups += ing["new_groups"]
                    per_source_results.append(
                        {
                            "source_id": sid,
                            "name": src["name"],
                            "status": res.status,
                            "outcome": "ok",
                            "entries": len(entries),
                            "filtered": ing["filtered"],
                            "inserted": ing["inserted"],
                            "updated": ing["updated"],
                            "duplicates": ing["duplicates"],
                            "new_groups": ing["new_groups"],
                        }
                    )

    per_source_results.sort(key=lambda r: r["source_id"])
    return {
        "fetched_at": now_iso,
        "attempted": len(per_source_results),
        "ok": fetched_ok,
        "not_modified": not_modified,
        "failed": failed,
        "skipped_not_due": skipped_not_due,
        "skipped_disabled": skipped_disabled,
        "rate_limited_until": cooling,
        "filtered": total_filtered,
        "inserted": total_inserted,
        "updated": total_updated,
        "duplicates": total_duplicates,
        "new_groups": total_new_groups,
        "results": per_source_results,
    }
