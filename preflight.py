"""Read-only Sharingan load check for Codex and Claude Code command hooks."""
import fcntl
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time

APP = Path.home() / "Applications/Sharingan.app/Contents/MacOS/Sharingan"
CACHE = Path.home() / "Library/Caches/local.sharingan.monitor/agents"
TTL = 12
GIB = 1024 ** 3
PROMPT = re.compile(
    r"大型|全量|完整測試|全部測試|重構|壓測|壓力測試|編譯|建置|打包|批次|平行|並行|"
    r"轉檔|渲染|訓練|大量|多個代理|多個\s*agent|"
    r"\b(build|compile|parallel|batch|benchmark|render|train|stress test|full suite|refactor)\b", re.I)
HEAVY = re.compile(
    r"(?:^|[\s;&|(`/\x22\x27])(?:"
    r"xcodebuild|make|gmake|ninja|gradlew?|mvnw?|pytest|vitest|jest|playwright|"
    r"ffmpeg|blender|handbrakecli|ollama|whisper|stress(?:-ng)?|parallel|"
    r"(?:build|train|render|benchmark|stress[-_]test|test[-_]all)\.(?:sh|py|js)|"
    r"(?:npm|pnpm|yarn|bun|npx)\s+(?:run\s+)?(?:build|test|install|ci|playwright|vitest|jest|next build)|"
    r"(?:swift|cargo|go|dotnet)\s+(?:build|test|bench|check|publish)|"
    r"(?:docker|podman)\s+(?:compose\s+)?(?:build|up|pull|run)|"
    r"cmake\s+--build|pip3?\s+install|uv\s+sync|brew\s+(?:install|upgrade)|"
    r"(?:claude|codex)\s+(?:exec|-p|--print)|xargs\b[^\n]*?\s-P\s*\d+"
    r")(?=$|[\s;&|)`\x22\x27])", re.I)
EVENTS = ("UserPromptSubmit", "SubagentStart", "PreToolUse")
AGENTS = {"Agent", "Task", "spawn_agent", "collaboration.spawn_agent"}
TOOLS = AGENTS | {"Bash", "exec_command", "shell", "shell_command", "functions.exec", "exec"}


def needed(event):
    name = event.get("hook_event_name")
    if name == "SubagentStart":
        return True
    if name == "UserPromptSubmit":
        return bool(PROMPT.search(str(event.get("prompt", ""))))
    tool = event.get("tool_name")
    if name != "PreToolUse" or tool not in TOOLS:
        return False
    if tool in AGENTS:
        return True
    data = event.get("tool_input", {})
    if isinstance(data, dict):
        data = data.get("command") or data.get("cmd") or data.get("code") or ""
    command = str(data).strip()
    if (re.match(r"^(echo|printf|cat|grep|rg|git (status|log|diff|commit))\s", command)
            and not re.search(r"[;&|\n`]|\$\(", command)):
        return False
    return bool(HEAVY.search(command))


def metrics(report):
    if report["schema_version"] != 1:
        raise ValueError()
    system = report["system"]
    cpu, pressure, free = (system[k] for k in ("cpu_pct", "memory_pressure", "free_disk_bytes"))
    if (type(cpu) not in (int, float) or not 0 <= cpu <= 100 or
            type(free) is not int or free < 0 or
            pressure not in ("normal", "warning", "critical")):
        raise ValueError()
    return dict(cpu=round(cpu, 1), pressure=pressure, free=free,
                sustained=report["reason"] == "high_cpu",
                recovering=report["reason"] == "recovering",
                large=report["reason"] == "large_job")


def sample():
    result = subprocess.run([str(APP), "--json"], stdin=subprocess.DEVNULL,
                            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                            timeout=9, check=True)
    return metrics(json.loads(result.stdout))


def shared_sample():
    # Serialize concurrent launches. Never store requests, paths or thread data.
    CACHE.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (CACHE / "load").open("a+") as stream:
        deadline = time.monotonic() + 10
        while True:
            try:
                fcntl.flock(stream, fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except BlockingIOError:
                if time.monotonic() >= deadline:
                    raise TimeoutError()
                time.sleep(.1)
        stream.seek(0)
        try:
            data = json.load(stream)
            if 0 <= time.time() - data["at"] < TTL:
                return data["load"]
        except (ValueError, KeyError, TypeError):
            pass
        try:
            load = sample()
        except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError):
            # Briefly cache failure too, so concurrent agents do not pile up.
            load = None
        stream.seek(0)
        stream.truncate()
        json.dump({"at": time.time(), "load": load}, stream)
        return load


def advice(load):
    cpu, pressure, free = load["cpu"], load["pressure"], load["free"] / GIB
    label = {"normal": "正常", "warning": "偏高", "critical": "危急"}[pressure]
    status = f"寫輪眼｜CPU {cpu:.1f}%・記憶體壓力{label}・可用 {free:.1f} GiB。"
    if pressure == "critical" or free < 2 or (load["sustained"] and cpu >= 90):
        return True, status + "暫緩大型工作與新代理。先做輕量工作，等 30 秒重新檢查一次。若仍吃緊請回報，勿連續重試。"
    if (pressure == "warning" or free < 10 or cpu >= 75 or load["sustained"]
            or load["recovering"] or load["large"]):
        return False, status + "縮小批次、一次一項，先不要新增並行工作。大型工作前再檢查。"
    return False, status + "可開始，分批執行；擴大並行前再檢查。"


def hook(event):
    if not needed(event):
        return None
    name = event["hook_event_name"]
    output = {"hookEventName": name}
    try:
        load = shared_sample()
        if not load:
            raise ValueError()
        hold, message = advice(load)
    except (OSError, ValueError, KeyError, TypeError, OverflowError, subprocess.SubprocessError):
        hold = False
        message = "寫輪眼暫時無法確認負載。先採單工小批次，避免擴大並行。"
    if hold and name == "PreToolUse":
        output.update(permissionDecision="deny", permissionDecisionReason=message)
    else:
        output["additionalContext"] = message
    return {"hookSpecificOutput": output}


if __name__ == "__main__":
    os.umask(0o077)
    if sys.argv[1:] == ["--check"]:
        print(hook({"hook_event_name": "SubagentStart"})["hookSpecificOutput"]["additionalContext"])
        sys.exit(0)
    try:
        result = hook(json.load(sys.stdin))
        if result:
            print(json.dumps(result, ensure_ascii=False))
    except (ValueError, AttributeError, TypeError):
        pass
