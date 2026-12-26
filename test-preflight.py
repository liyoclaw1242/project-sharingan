import json
import runpy
import tempfile
from pathlib import Path
from unittest.mock import patch
import preflight as p

base = dict(cpu=25, pressure="normal", free=25*p.GIB, sustained=False, recovering=False, large=False)
tool = dict(hook_event_name="PreToolUse", tool_name="Bash", tool_input={"command":"npm run build"})
for cmd in ["git status", "ls", "Sharingan --json", "python3 preflight.py --check", "cat README.md"]:
    assert not p.needed(dict(tool, tool_input={"command":cmd}))
for cmd in ["./build.sh", "cd app && cargo test", "env X=1 pytest", "docker compose up", "npm run build", "xargs -P 6 tool"]:
    assert p.needed(dict(tool, tool_input={"command":cmd}))
assert p.needed(dict(hook_event_name="UserPromptSubmit", prompt="請跑完整測試"))
assert not p.needed(dict(hook_event_name="UserPromptSubmit", prompt="你好"))
assert p.needed(dict(tool, tool_name="Agent"))
assert not p.advice(base)[0]
assert "一次一項" in p.advice(dict(base,free=6*p.GIB))[1]
for condition in [dict(cpu=94,sustained=True),dict(pressure="critical"),dict(free=p.GIB)]:
    with patch.object(p,"shared_sample",return_value=dict(base,**condition)):
        assert p.hook(tool)["hookSpecificOutput"]["permissionDecision"]=="deny"
        assert "additionalContext" in p.hook(dict(hook_event_name="SubagentStart"))["hookSpecificOutput"]
with patch.object(p,"shared_sample",side_effect=TimeoutError):
    assert "無法確認" in p.hook(tool)["hookSpecificOutput"]["additionalContext"]
with tempfile.TemporaryDirectory() as tmp, patch.object(p,"CACHE",Path(tmp)), patch.object(p,"sample",return_value=base) as sample:
    for _ in range(3):
        assert "可開始" in p.hook(tool)["hookSpecificOutput"]["additionalContext"]
    sample.assert_called_once()
    assert "npm" not in (Path(tmp)/"load").read_text()
    with patch.object(p,"TTL",0):
        p.hook(tool)
        assert sample.call_count==2
with tempfile.TemporaryDirectory() as tmp, patch.object(Path,"home",return_value=Path(tmp)):
    install=runpy.run_path("install-preflight.py")["install"]
    f=Path(tmp)/".claude/settings.json"
    f.parent.mkdir()
    old={"hooks":{"PreToolUse":[{"hooks":[{"command":"existing"}]}]},"other":True}
    f.write_text(json.dumps(old))
    install(False)
    first=f.read_bytes()
    install(False)
    assert first==f.read_bytes()
    install(True)
    assert json.loads(f.read_text())==old
print("PASS classification, advice, denial, fallback, cache and reversible config merge")
