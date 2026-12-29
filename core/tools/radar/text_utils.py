"""Text, URL, date, HTML, multilingual FTS5 tokenization, and similarity helpers."""

from __future__ import annotations

import email.utils
import hashlib
import html
import re
import unicodedata
from datetime import datetime, timedelta, timezone
from urllib.parse import parse_qsl, urlencode, urlsplit, urlunsplit

# Known tracking query parameters to strip during URL normalization.
TRACKING_PARAMS = frozenset(
    {
        "ref",
        "ref_src",
        "ref_url",
        "source",
        "fbclid",
        "gclid",
        "yclid",
        "mc_cid",
        "mc_eid",
        "spm",
        "_hsenc",
        "_hsmi",
        "igshid",
        "mkt_tok",
        "vero_id",
        "oly_enc_id",
        "oly_anon_id",
    }
)

_TZ_OFFSETS_MIN = {
    "UTC": 0,
    "GMT": 0,
    "Z": 0,
    "EST": -300,
    "EDT": -240,
    "CST": -360,
    "CDT": -300,
    "MST": -420,
    "MDT": -360,
    "PST": -480,
    "PDT": -420,
    "CET": 60,
    "CEST": 120,
    "BST": 60,
    "JST": 540,
    "HKT": 480,
    "SGT": 480,
}

_MONTHS = {
    "jan": 1,
    "feb": 2,
    "mar": 3,
    "apr": 4,
    "may": 5,
    "jun": 6,
    "jul": 7,
    "aug": 8,
    "sep": 9,
    "oct": 10,
    "nov": 11,
    "dec": 12,
}

_RFC_DATE_RE = re.compile(
    r"(\d{1,2})\s+([A-Za-z]{3,9})\s+(\d{4})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?"
    r"(?:\s+([+-]\d{4}|[A-Za-z]{2,5}))?"
)

# CJK Han + Kana runs vs non-CJK Unicode word runs (Latin w/ accents, Cyrillic, Arabic, etc.)
_CJK_RANGE = r"\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\u3040-\u30ff"
_CJK_OR_WORD_RE = re.compile(
    rf"([{_CJK_RANGE}]+)|([^\W_{_CJK_RANGE}]+)",
    re.UNICODE,
)
_NON_WORD_RE = re.compile(r"[\W_]+", re.UNICODE)
_NUMBER_RE = re.compile(r"\d+(?:[.,]\d+)?%?")

_NEGATION_EN_RE = re.compile(
    r"\b(?:not|no|never|denies|denied|deny|rejects|rejected|reject|"
    r"fails|failed|fail|without|cancels|canceled|cancelled|halts|halted|"
    r"refuses|refused|won't|doesn't|didn't|isn't|aren't|cannot|can't)\b",
    re.IGNORECASE,
)
_NEGATION_ZH_RE = re.compile(
    r"(?:不|没|未|非|无|否认|取消|暂停|拒绝|停止|推迟|撤回|放弃)"
)

_ENGLISH_STOPWORDS = frozenset(
    {
        "a",
        "an",
        "the",
        "and",
        "or",
        "of",
        "to",
        "in",
        "on",
        "for",
        "with",
        "by",
        "at",
        "from",
        "as",
        "is",
        "are",
        "was",
        "were",
        "be",
        "been",
        "this",
        "that",
        "it",
        "its",
        "new",
        "how",
        "why",
        "what",
        "when",
        "who",
        "into",
        "over",
        "after",
        "about",
        "out",
        "up",
    }
)

_STRIP_BLOCKS_RE = re.compile(
    r"<(script|style|noscript|svg|nav|footer|header|aside)\b[^>]*>[\s\S]*?</\1>",
    re.IGNORECASE,
)
_ARTICLE_MAIN_RE = re.compile(
    r"<(article|main)\b[^>]*>([\s\S]*?)</\1>",
    re.IGNORECASE,
)
_BLOCK_TAG_RE = re.compile(
    r"<(p|h1|h2|h3|li|blockquote)\b[^>]*>([\s\S]*?)</\1>",
    re.IGNORECASE,
)
_HTML_TAG_RE = re.compile(r"<[^>]+>")
_WS_RE = re.compile(r"\s+")


def utc_now() -> datetime:
    return datetime.now(timezone.utc)


def format_iso_utc(dt: datetime | None) -> str:
    if dt is None:
        dt = utc_now()
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    else:
        dt = dt.astimezone(timezone.utc)
    return dt.replace(microsecond=0).isoformat().replace("+00:00", "Z")


def parse_iso_utc(raw: str | None) -> datetime | None:
    if not raw:
        return None
    s = raw.strip()
    if not s:
        return None
    if s.endswith("Z") or s.endswith("z"):
        s = s[:-1] + "+00:00"
    try:
        dt = datetime.fromisoformat(s)
        if dt.tzinfo is None:
            dt = dt.replace(tzinfo=timezone.utc)
        return dt.astimezone(timezone.utc)
    except ValueError:
        return None


def parse_flexible_date(raw: str | None) -> datetime | None:
    """Parse ISO-8601, dc:date, or RFC-822/2822 dates into UTC datetime."""
    if not raw:
        return None
    trimmed = raw.strip()
    if not trimmed:
        return None

    iso_cand = re.sub(r"[\r\n\t]+", "", trimmed)
    iso_cand = re.sub(r"\s*([TtZz])\s*", r"\1", iso_cand)
    iso_dt = parse_iso_utc(iso_cand)
    if iso_dt is not None:
        return iso_dt

    try:
        dt = email.utils.parsedate_to_datetime(trimmed)
        if dt is not None:
            if dt.tzinfo is None:
                dt = dt.replace(tzinfo=timezone.utc)
            return dt.astimezone(timezone.utc)
    except (TypeError, ValueError, IndexError):
        pass

    m = _RFC_DATE_RE.search(trimmed)
    if m:
        month = _MONTHS.get(m.group(2).lower()[:3])
        if month is not None:
            try:
                base = datetime(
                    int(m.group(3)),
                    month,
                    int(m.group(1)),
                    int(m.group(4)),
                    int(m.group(5)),
                    int(m.group(6) or "0"),
                    tzinfo=timezone.utc,
                )
            except ValueError:
                return None
            tz = (m.group(7) or "").strip()
            offset_min = _parse_tz_offset_minutes(tz)
            if offset_min:
                base = base - timedelta(minutes=offset_min)
            return base
    return None


def _parse_tz_offset_minutes(tz: str) -> int:
    if not tz:
        return 0
    m = re.match(r"^([+-])(\d{2})(\d{2})$", tz)
    if m:
        sign = -1 if m.group(1) == "-" else 1
        return sign * (int(m.group(2)) * 60 + int(m.group(3)))
    return _TZ_OFFSETS_MIN.get(tz.upper(), 0)


def clean_text(raw: str) -> str:
    if not raw:
        return ""
    return _WS_RE.sub(" ", raw).strip()


def strip_html(raw: str) -> str:
    if not raw:
        return ""
    text = _HTML_TAG_RE.sub(" ", raw)
    text = html.unescape(text)
    return clean_text(text)


def extract_paragraphs_from_html(raw_html: str, max_paragraphs: int = 45) -> list[str]:
    """Extract clean readable paragraphs from an article HTML page."""
    if not raw_html:
        return []
    cleaned = _STRIP_BLOCKS_RE.sub(" ", raw_html)
    m = _ARTICLE_MAIN_RE.search(cleaned)
    if m and len(m.group(2)) > 300:
        cleaned = m.group(2)

    out: list[str] = []
    seen: set[str] = set()
    for match in _BLOCK_TAG_RE.finditer(cleaned):
        text = strip_html(match.group(2))
        if len(text) < 20:
            continue
        if len(text) > 2200:
            text = text[:1600]
        if text not in seen:
            seen.add(text)
            out.append(text)
            if len(out) >= max_paragraphs:
                break
    return out


def is_valid_http_url(url: str) -> bool:
    """Return True only for syntactically valid http(s) URLs with a hostname."""
    if not url:
        return False
    raw = url.strip()
    if not raw or any(ch.isspace() for ch in raw):
        return False
    try:
        parts = urlsplit(raw)
    except ValueError:
        return False
    if parts.scheme.lower() not in ("http", "https"):
        return False
    return bool(parts.hostname)


def normalize_url(url: str) -> str:
    """Normalize http(s) URL for cross-source deduplication while preserving semantics."""
    if not url:
        return ""
    raw = url.strip()
    if not raw:
        return ""
    try:
        parts = urlsplit(raw)
    except ValueError:
        return raw.lower().rstrip("/")

    scheme = parts.scheme.lower()
    if scheme == "http":
        scheme = "https"
    netloc = parts.netloc.lower()
    if netloc.startswith("www."):
        netloc = netloc[4:]
    if netloc.endswith(":80") and parts.scheme.lower() == "http":
        netloc = netloc[:-3]
    elif netloc.endswith(":443") and parts.scheme.lower() == "https":
        netloc = netloc[:-4]

    path = re.sub(r"/{2,}", "/", parts.path)
    if path != "/" and path.endswith("/"):
        path = path[:-1]

    query_pairs = [
        (k, v)
        for k, v in parse_qsl(parts.query, keep_blank_values=False)
        if not k.lower().startswith("utm_") and k.lower() not in TRACKING_PARAMS
    ]
    query_pairs.sort(key=lambda kv: (kv[0].lower(), kv[1]))
    query = urlencode(query_pairs, doseq=True)

    return urlunsplit((scheme, netloc, path, query, ""))


def normalize_title(title: str) -> str:
    """Normalize title preserving all Unicode letters & digits (not just ASCII+CJK)."""
    if not title:
        return ""
    norm = unicodedata.normalize("NFKC", title).lower()
    return _NON_WORD_RE.sub("", norm)


def content_hash(title: str, summary: str, content: str, url: str = "") -> str:
    payload = (
        f"{clean_text(title)}\n{clean_text(summary)}\n"
        f"{clean_text(content)}\n{url.strip()}"
    )
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()[:24]


def tokenize_for_fts(text: str) -> str:
    """Tokenize multilingual text (CJK + Latin/accented/Cyrillic/Arabic/etc.) for FTS5.

    - Non-CJK Unicode words are emitted lowercased (handled natively by unicode61).
    - Each CJK run emits its unigrams (1-char queries) followed by consecutive bigrams
      in order (2+ char exact phrase queries).
    """
    if not text:
        return ""
    norm = unicodedata.normalize("NFKC", text).lower()
    tokens: list[str] = []
    for match in _CJK_OR_WORD_RE.finditer(norm):
        cjk, word = match.groups()
        if word:
            tokens.append(word)
        elif cjk:
            tokens.extend(cjk)
            if len(cjk) >= 2:
                tokens.extend(cjk[i : i + 2] for i in range(len(cjk) - 1))
    return " ".join(tokens)


def build_fts_query(raw_query: str) -> str:
    """Convert a user query (Chinese, English, multilingual, mixed like 'OpenAI发布',
    optional OR / -exclude) into a safe SQLite FTS5 MATCH expression."""
    if not raw_query or not raw_query.strip():
        return ""
    norm = unicodedata.normalize("NFKC", raw_query).strip()
    parts = norm.split()

    expr_tokens: list[str] = []
    for part in parts:
        upper = part.upper()
        if upper == "OR" and expr_tokens and expr_tokens[-1] not in ("OR", "NOT"):
            expr_tokens.append("OR")
            continue

        negated = False
        if part.startswith("-") and len(part) > 1:
            negated = True
            part = part[1:]

        sub_exprs: list[str] = []
        for match in _CJK_OR_WORD_RE.finditer(part.lower()):
            cjk, word = match.groups()
            if word:
                safe_w = word.replace('"', "")
                if safe_w:
                    sub_exprs.append(f'"{safe_w}"')
            elif cjk:
                if len(cjk) == 1:
                    sub_exprs.append(f'"{cjk}"')
                else:
                    bigrams = " ".join(cjk[i : i + 2] for i in range(len(cjk) - 1))
                    sub_exprs.append(f'"{bigrams}"')

        if not sub_exprs:
            continue

        combined = sub_exprs[0] if len(sub_exprs) == 1 else f"({' AND '.join(sub_exprs)})"
        if negated:
            if expr_tokens and expr_tokens[-1] != "OR":
                expr_tokens.append(f"NOT {combined}")
        else:
            expr_tokens.append(combined)

    while expr_tokens and expr_tokens[-1] == "OR":
        expr_tokens.pop()
    return " ".join(expr_tokens)


def extract_title_tokens(title: str) -> list[str]:
    """Extract distinctive tokens (Unicode words + CJK bigrams) for near-duplicate grouping."""
    if not title:
        return []
    norm = unicodedata.normalize("NFKC", title).lower()
    tokens: set[str] = set()
    for match in _CJK_OR_WORD_RE.finditer(norm):
        cjk, word = match.groups()
        if word:
            if len(word) >= 2 and word not in _ENGLISH_STOPWORDS:
                tokens.add(word)
        elif cjk:
            if len(cjk) == 1:
                tokens.add(cjk)
            else:
                for i in range(len(cjk) - 1):
                    tokens.add(cjk[i : i + 2])
    return sorted(tokens)


def extract_numbers(title: str) -> frozenset[str]:
    """Extract normalized numeric tokens from a title (e.g. '4', '5', '10%')."""
    if not title:
        return frozenset()
    norm = unicodedata.normalize("NFKC", title)
    return frozenset(m.group(0).replace(",", "") for m in _NUMBER_RE.finditer(norm))


def has_negation(title: str) -> bool:
    """Detect whether a title expresses negation/denial/cancellation."""
    if not title:
        return False
    norm = unicodedata.normalize("NFKC", title)
    return bool(_NEGATION_EN_RE.search(norm) or _NEGATION_ZH_RE.search(norm))


def titles_conflict(title_a: str, title_b: str) -> bool:
    """Return True if two titles have conflicting numbers or opposite negation polarity."""
    if has_negation(title_a) != has_negation(title_b):
        return True
    nums_a = extract_numbers(title_a)
    nums_b = extract_numbers(title_b)
    if nums_a and nums_b and nums_a != nums_b:
        return True
    return False


def title_similarity(tokens_a: set[str], tokens_b: set[str]) -> float:
    """Compute similarity score in [0, 1] between two title token sets."""
    if not tokens_a or not tokens_b:
        return 0.0
    inter = len(tokens_a & tokens_b)
    if inter == 0:
        return 0.0
    union = len(tokens_a | tokens_b)
    jaccard = inter / union
    dice = (2.0 * inter) / (len(tokens_a) + len(tokens_b))
    if inter >= 3:
        return max(jaccard, dice * 0.92)
    return jaccard
