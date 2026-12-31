"""Token usage reported by screening and research runs."""
import json
import sqlite3
from contextlib import closing


def turn_usage(activity):
    u = activity.get("usage")
    if not isinstance(u, dict):
        return {}
    prompt, cached, output = (max(0, int(u.get(k) or 0)) for k in
                              ("promptTokens", "cachedTokens", "completionTokens"))
    if u.get("separateCache") or (cached and u.get("totalTokens") == prompt+cached+output):
        u["separateCache"] = True
        prompt += cached
    u["uncachedTokens"] = max(0, prompt-cached)
    # Older activities may contain a local price estimate, not a provider charge.
    u.pop("costCny", None)
    return u


def research_usage(path, start, end):
    groups = {k: dict(turns=0, tokens=0, prompt_tokens=0, cached_tokens=0, completion_tokens=0) for k in ("automatic", "chat")}
    if not path.is_file():
        return groups
    try:
        with closing(sqlite3.connect(path.resolve().as_uri()+"?mode=ro", uri=True, timeout=1)) as db:
            rows = db.execute("""SELECT source,activity FROM turns WHERE json_valid(activity)
                AND json_extract(activity,'$.started')>=? AND json_extract(activity,'$.started')<?""",
                (int(start.timestamp()*1000), int(end.timestamp()*1000)))
            for source, raw in rows:
                group = groups["chat" if source=="user" else "automatic"]
                u = turn_usage(json.loads(raw))
                group["turns"] += 1
                cached = max(0, int(u.get("cachedTokens") or 0))
                prompt = max(0, int(u.get("promptTokens") or 0))
                if u.get("separateCache"):
                    prompt += cached
                output = max(0, int(u.get("completionTokens") or 0))
                group["prompt_tokens"] += prompt
                group["cached_tokens"] += min(prompt, cached)
                group["completion_tokens"] += output
                group["tokens"] += int(u.get("totalTokens") or prompt + output)
        return groups
    except (sqlite3.Error, ValueError, TypeError, OSError):
        return {}
