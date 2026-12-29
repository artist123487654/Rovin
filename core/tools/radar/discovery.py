"""Read-only RSS/Atom discovery. Never follow links recursively."""
from html.parser import HTMLParser
from urllib.parse import urldefrag, urljoin, urlsplit

from .feed_parser import parse_feed
from .fetcher import http_get
from .text_utils import is_valid_http_url, normalize_url

MAX_CANDIDATES = 3


def _url(base, href):
    try:
        url = urldefrag(urljoin(base, href.strip())).url
        parts = urlsplit(url)
        if is_valid_http_url(url) and parts.username is None and parts.port != 0:
            return url
    except ValueError:
        pass
    return ""


class _Links(HTMLParser):
    def __init__(self, page):
        super().__init__()
        self.page = page
        self.base = ""
        self.links = []

    def handle_starttag(self, tag, attrs):
        if tag not in ("base", "link"):
            return
        fields = {k: v or "" for k, v in attrs}
        href = fields.get("href", "").strip()
        if not href:
            return
        if tag == "base":
            if not self.base:
                self.base = _url(self.page, href)
            return
        mime = fields.get("type", "").partition(";")[0].strip().lower()
        if ("alternate" in fields.get("rel", "").lower().split()
                and mime in ("application/rss+xml", "application/atom+xml")):
            self.links.append(href)


def _fetch(url):
    if not url:
        return "", b"", "Invalid HTTP(S) URL"
    try:
        res = http_get(url, timeout=8, allow_private_hosts=False)
        if res.status == 200 and not res.error:
            return res.final_url or url, res.body, ""
        return "", b"", f"HTTP {res.status}" if res.status else "Blocked or unreachable"
    except (ValueError, OSError):
        return "", b"", "Invalid or unreachable URL"


def _entries(body):
    try:
        return parse_feed(body)
    except (ValueError, LookupError):
        return []


def discover(url, sources):
    known = {normalize_url(s["url"]): s for s in sources}
    feeds = []
    result = {"feeds": feeds, "checked": 0, "failures": []}
    start = _url("", url)
    page, body, error = _fetch(start)
    if error:
        return {**result, "error": error}

    def record(requested, final, entries):
        match = known.get(normalize_url(final)) or known.get(normalize_url(requested))
        feeds.append({"url": final, "entries": len(entries),
                      "subscribed": bool(match), "source_id": match["id"] if match else None,
                      "enabled": match.get("enabled", True) if match else None})

    entries = _entries(body)
    if entries:
        record(start, page, entries)
        return result

    html = _Links(page)
    try:
        html.feed(body.decode("utf-8", "replace"))
        html.close()
    except (ValueError, AssertionError):
        return {**result, "error": "Invalid HTML"}

    seen = {normalize_url(start), normalize_url(page)}
    for href in html.links:
        candidate = _url(html.base or page, href)
        if not candidate or normalize_url(candidate) in seen:
            continue
        if result["checked"] >= MAX_CANDIDATES:
            result["truncated"] = True
            break
        seen.add(normalize_url(candidate))
        result["checked"] += 1
        final, raw, error = _fetch(candidate)
        if error:
            result["failures"].append({"url": candidate, "error": error})
            continue
        key = normalize_url(final)
        if key != normalize_url(candidate) and key in seen:
            continue
        seen.add(key)
        entries = _entries(raw)
        if entries:
            record(candidate, final, entries)
        else:
            result["failures"].append({"url": candidate, "error": "No valid feed entries"})
    return result
