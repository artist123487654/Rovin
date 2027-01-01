"""Host output language. Device UI settings never write this implicitly."""
import hashlib
import json
import locale
import os
from pathlib import Path

from core.settings import LOCK, atomic

_LANGUAGES = ("zh", "en")
_FILE = "LANGUAGE.json"
_CORE = Path(__file__).resolve().parent


def _read(home):
    try:
        data = json.loads((home / _FILE).read_text("utf-8"))
    except FileNotFoundError:
        return {}
    if not isinstance(data, dict) or data.get("contentLanguage") not in _LANGUAGES:
        raise ValueError("Invalid host language file")
    return data


def content_language(home: Path) -> str:
    """A pre-0.1.4 host with no language setting keeps its existing behavior."""
    return _read(home).get("contentLanguage", "zh")


def language_explicit(home: Path) -> bool:
    return _read(home).get("explicit") is True


def _initial_language():
    override = os.getenv("ROVIN_CONTENT_LANGUAGE", "").strip().lower()
    if override:
        if override not in _LANGUAGES:
            raise ValueError("ROVIN_CONTENT_LANGUAGE must be zh or en")
        return override, True
    value = os.getenv("LC_ALL") or os.getenv("LC_MESSAGES") or os.getenv("LANG")
    if not value and os.name == "nt":
        import ctypes
        value = locale.windows_locale.get(ctypes.windll.kernel32.GetUserDefaultUILanguage())
    if not value:
        value = locale.getlocale()[0] or "en"
    return ("zh" if value.lower().replace("-", "_").split("_")[0] == "zh" else "en"), False


def _templates(lang):
    from core.tools.radar.triage import DEFAULT_TRIAGE_PROMPT, DEFAULT_TRIAGE_PROMPT_EN
    root = _CORE / "templates" / "en" if lang == "en" else _CORE
    files = {
        "workspace/" + name: (root / name).read_text("utf-8")
        for name in ("AGENTS.md", "docs/GUIDE.md", "docs/ME.md", "skills/yourradar/SKILL.md")
    }
    files["TRIAGE_PROMPT.md"] = DEFAULT_TRIAGE_PROMPT_EN if lang == "en" else DEFAULT_TRIAGE_PROMPT
    return files


def _refresh(home, lang, previous):
    """Only replace bundled text. Never follow workspace links outside the home."""
    variants = {code: _templates(code) for code in _LANGUAGES}
    for name, default in variants[lang].items():
        path = home / name
        if path.is_symlink() or path.resolve() != home.resolve() / name:
            continue
        if path.exists():
            try:
                current = path.read_text("utf-8")
            except UnicodeDecodeError:
                continue
            if current == default:
                continue
            bundled = any(current == texts[name] for texts in variants.values())
            if not bundled and hashlib.sha256(current.encode()).hexdigest() not in previous.get(name, ()):
                continue
        path.parent.mkdir(parents=True, exist_ok=True)
        atomic(path, default)


def _save(home, lang, explicit):
    atomic(home / _FILE, json.dumps({"contentLanguage": lang, "explicit": explicit}) + "\n")


def initialize_language(home: Path, previous: dict) -> None:
    with LOCK:
        data = _read(home)
        if data:
            lang = data["contentLanguage"]
        else:
            existing = any((home / name).exists() for name in (
                "workspace/AGENTS.md", "workspace/docs/ME.md", "workspace/skills/yourradar/SKILL.md",
                "radar.db", "runtime.db", "TRIAGE_CONFIG.json", "TRIAGE_PROMPT.md",
            ))
            lang, explicit = ("zh", False) if existing else _initial_language()
            _save(home, lang, explicit)
        _refresh(home, lang, previous)


def set_content_language(home: Path, lang: str) -> None:
    if lang not in _LANGUAGES:
        raise ValueError("Unsupported content language")
    with LOCK:
        _refresh(home, lang, {})
        _save(home, lang, True)
