"""Install per-user hooks alongside existing ORCA and user configuration."""
import json
import os
from pathlib import Path
import re
import sys
import tempfile

from preflight import EVENTS, TOOLS

HOME = Path.home()
SCRIPT = HOME / "Library/Application Support/Sharingan/preflight.py"
COMMAND = '/usr/bin/python3 -I "$HOME/Library/Application Support/Sharingan/preflight.py"'
START = "<!-- sharingan-preflight -->"
END = "<!-- /sharingan-preflight -->"
RULE = f"""{START}
## Sharingan local load check

Before heavy local work, builds, full tests, large transfers, rendering, training or
starting parallel agents, use the latest Sharingan hook advice (up to 12 seconds).
If missing or stale, run this read-only check first, including for custom tools.

```sh
{COMMAND} --check
```

Follow its guidance. On caution use one worker and small batches. On hold do
light work and recheck once after 30 seconds. If still on hold, tell the user.
Never stop other jobs, restart apps or delete files based on this check.
{END}"""


def configure(data, remove):
    hooks = data.setdefault("hooks", {})
    for event in EVENTS:
        groups = hooks.get(event, [])
        for group in list(groups):
            original = group["hooks"]
            kept = [h for h in original if h.get("command") != COMMAND]
            if len(kept) != len(original):
                if kept:
                    group["hooks"] = kept
                else:
                    groups.remove(group)
        if not remove:
            group = {"hooks": [{"type": "command", "command": COMMAND, "timeout": 15}]}
            if event == "PreToolUse":
                group["matcher"] = "^(" + "|".join(map(re.escape, sorted(TOOLS))) + ")$"
            groups.append(group)
        if groups:
            hooks[event] = groups
        else:
            hooks.pop(event, None)
    return data


def replace(path, before, after):
    if before == after:
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as tmp:
        tmp.write(after)
    try:
        if (path.read_bytes() if path.exists() else b"") != before:
            raise RuntimeError("Configuration changed during install. Retry.")
        os.replace(tmp.name, path)
    finally:
        Path(tmp.name).unlink(missing_ok=True)


def install(remove):
    changes = []
    for directory, config, instructions in [
        (".codex", "hooks.json", "AGENTS.md"), (".claude", "settings.json", "CLAUDE.md")
    ]:
        path = (HOME / directory / config).resolve()
        raw = path.read_bytes() if path.exists() else b""
        settings = json.loads(raw or b"{}")
        if not remove and settings.get("disableAllHooks"):
            raise RuntimeError("Hooks disabled in " + directory)
        updated = configure(settings, remove)
        if updated != json.loads(raw or b"{}"):
            changes.append((path, raw, (json.dumps(updated, ensure_ascii=False, indent=2)+"\n").encode()))
        path = (HOME / directory / instructions).resolve()
        raw = path.read_bytes() if path.exists() else b""
        text = raw.decode()
        if START in text:
            i, j = text.index(START), text.index(END) + len(END)
            text = text[:i] + ("" if remove else RULE) + text[j:]
        elif not remove:
            text += ("\n\n" if text else "") + RULE + "\n"
        changes.append((path, raw, text.encode()))
    if not remove:
        replace(SCRIPT, SCRIPT.read_bytes() if SCRIPT.exists() else b"",
                Path(__file__).with_name("preflight.py").read_bytes())
    for change in changes:
        replace(*change)
    if remove:
        SCRIPT.unlink(missing_ok=True)


if __name__ == "__main__":
    if sys.argv[1:] not in ([], ["--remove"]):
        raise SystemExit("Usage: python3 install-preflight.py [--remove]")
    install("--remove" in sys.argv)
