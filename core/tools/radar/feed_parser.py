"""Standard RSS 1.0 (RDF), RSS 2.0, and Atom 1.0 feed parser."""

from __future__ import annotations

import codecs
import re
import xml.etree.ElementTree as ET
from dataclasses import dataclass

from .text_utils import (
    clean_text,
    format_iso_utc,
    is_valid_http_url,
    normalize_url,
    parse_flexible_date,
    strip_html,
)

_INVALID_XML_CHARS_RE = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f]")
_XML_ENCODING_RE = re.compile(
    rb"""<\?xml[^>]*encoding\s*=\s*['"]([A-Za-z0-9._-]+)['"]""",
    re.IGNORECASE,
)


@dataclass(slots=True)
class ParsedEntry:
    guid: str
    url: str
    norm_url: str
    title: str
    summary: str
    content: str
    author: str
    published_at: str  # Empty string "" when feed does not provide a valid date
    has_explicit_guid: bool = False


def _decode_xml_bytes(raw_bytes: bytes) -> str:
    """Decode XML bytes respecting BOM and <?xml ... encoding="..."?> declarations."""
    if not raw_bytes:
        return ""
    if raw_bytes.startswith(codecs.BOM_UTF8):
        return raw_bytes.decode("utf-8-sig", errors="replace")
    if raw_bytes.startswith((codecs.BOM_UTF16_LE, codecs.BOM_UTF16_BE)):
        return raw_bytes.decode("utf-16", errors="replace")

    head = raw_bytes[:512]
    m = _XML_ENCODING_RE.search(head)
    if m:
        declared = m.group(1).decode("ascii", errors="ignore").strip()
        if declared:
            try:
                text = raw_bytes.decode(declared, errors="replace")
                # Replace encoding declaration so ElementTree parses the decoded str cleanly
                return re.sub(
                    r"""(<\?xml[^>]*encoding\s*=\s*['"])[^'"]+(['"])""",
                    r"\1utf-8\2",
                    text,
                    count=1,
                    flags=re.IGNORECASE,
                )
            except LookupError:
                pass

    return raw_bytes.decode("utf-8", errors="replace")


def _local_name(tag: str) -> str:
    if "}" in tag:
        return tag.rsplit("}", 1)[1].lower()
    if ":" in tag:
        return tag.rsplit(":", 1)[1].lower()
    return tag.lower()


def _child_text(node: ET.Element, names: tuple[str, ...]) -> str:
    for wanted in names:
        for child in node:
            if _local_name(child.tag) == wanted:
                txt = "".join(child.itertext()).strip()
                if txt:
                    return txt
    return ""


def _extract_link(node: ET.Element) -> str:
    fallback_href = ""
    for child in node:
        if _local_name(child.tag) != "link":
            continue
        href = (child.attrib.get("href") or "").strip()
        if href and is_valid_http_url(href):
            rel = (child.attrib.get("rel") or "").strip().lower()
            if rel in ("", "alternate"):
                return href
            if not fallback_href:
                fallback_href = href
        text = "".join(child.itertext()).strip()
        if text and is_valid_http_url(text):
            return text
    if fallback_href:
        return fallback_href

    # RDF / RSS 1.0 rdf:about attribute
    for k, v in node.attrib.items():
        if _local_name(k) == "about" and is_valid_http_url(v):
            return v.strip()

    guid = _child_text(node, ("guid", "id"))
    if is_valid_http_url(guid):
        return guid
    return ""


def _extract_author(node: ET.Element) -> str:
    for child in node:
        lname = _local_name(child.tag)
        if lname == "author":
            name = _child_text(child, ("name",))
            if name:
                return clean_text(name)
            txt = clean_text("".join(child.itertext()))
            if txt:
                return txt
        elif lname == "creator":
            txt = clean_text("".join(child.itertext()))
            if txt:
                return txt
    return ""


def parse_feed(raw_bytes: bytes, fetched_at_iso: str = "") -> list[ParsedEntry]:
    """Parse RSS 1.0/2.0 or Atom 1.0 XML bytes into ParsedEntry items.

    Only entries with valid http(s) URLs are accepted. Missing publication dates
    are left as "" rather than fabricating fetched_at as a fake publish time.
    """
    _ = fetched_at_iso  # kept for backwards compatibility; never fakes published_at
    text = _decode_xml_bytes(raw_bytes)
    text = text.lstrip("\ufeff \t\r\n")
    text = _INVALID_XML_CHARS_RE.sub("", text)
    if not text:
        raise ValueError("Empty feed body")

    try:
        root = ET.fromstring(text)
    except ET.ParseError as exc:
        raise ValueError(f"Invalid XML feed: {exc}") from exc

    rss_items = [el for el in root.iter() if _local_name(el.tag) == "item"]
    nodes = rss_items if rss_items else [
        el for el in root.iter() if _local_name(el.tag) == "entry"
    ]

    entries: list[ParsedEntry] = []
    for node in nodes:
        title = clean_text(strip_html(_child_text(node, ("title",))))
        url = _extract_link(node)
        if not title or not url or not is_valid_http_url(url):
            continue
        norm_url = normalize_url(url)

        raw_guid = clean_text(_child_text(node, ("guid", "id")))
        has_explicit_guid = bool(raw_guid)
        guid = raw_guid if has_explicit_guid else norm_url

        desc_text = strip_html(_child_text(node, ("description",)))
        summary_text = strip_html(_child_text(node, ("summary",)))
        encoded_text = strip_html(_child_text(node, ("encoded",)))
        content_text = strip_html(_child_text(node, ("content",)))

        summary_candidates = [t for t in (summary_text, desc_text) if t]
        summary = max(summary_candidates, key=len) if summary_candidates else ""

        content_candidates = [t for t in (encoded_text, content_text) if t]
        content = max(content_candidates, key=len) if content_candidates else ""
        if not summary and content:
            summary = content[:600]
        if len(summary) > 1200:
            summary = summary[:1200] + "..."
        if len(content) > 50000:
            content = content[:50000]

        date_raw = _child_text(node, ("pubdate", "published", "updated", "date"))
        parsed_dt = parse_flexible_date(date_raw)
        published_at = format_iso_utc(parsed_dt) if parsed_dt else ""

        author = _extract_author(node)

        entries.append(
            ParsedEntry(
                guid=guid,
                url=url,
                norm_url=norm_url,
                title=title,
                summary=summary,
                content=content,
                author=author,
                published_at=published_at,
                has_explicit_guid=has_explicit_guid,
            )
        )

    return entries
