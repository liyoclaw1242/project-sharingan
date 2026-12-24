"""Exercise attribution with ephemeral local processes. No Codex data is modified."""
import json, os, subprocess, sys, uuid
from pathlib import Path
app = Path(__file__).resolve().parent / 'Sharingan.app/Contents/MacOS/Sharingan'
tid = str(uuid.uuid4())
env = dict(os.environ, CODEX_THREAD_ID=tid)
child = 'import subprocess,time; p=subprocess.Popen(["/bin/sleep","5"],env={});print(p.pid,flush=True);p.wait()'
with subprocess.Popen([sys.executable,'-c',child],env=env,stdout=subprocess.PIPE,cwd='/tmp') as p:
    pid = int(p.stdout.readline())
    d=json.loads(subprocess.check_output([app,'--sample']))
    ps={r['pid']:r for r in d['ps']}
    assert ps[p.pid]['direct'] and ps[p.pid]['id']==tid
    assert not ps[pid]['direct'] and ps[pid]['id']==tid
    assert ps[pid]['ppid']==p.pid and ps[pid]['cwd'].endswith('/tmp')
    assert not d['error'] and 0<=d['cpu']<=100
    print('PASS direct, inherited, cwd, parent, CPU, index')
d=json.loads(subprocess.check_output([app,'--sample']))
assert not any(r['id']==tid for r in d['ps'])
print('PASS exit')

# The CLI itself must never count as the caller's workload.
with subprocess.Popen([sys.executable,'-c','import time; time.sleep(30)'],env=env) as worker:
    try:
        output=subprocess.check_output([app,'--json'],env=env,timeout=20)
        report=json.loads(output)
        assert report['schema_version']==1 and report['sample_count']==5
        assert tid.encode() not in output and str(Path.home()).encode() not in output
        assert report['codex']['self']['process_count']==1
    finally:
        worker.terminate()
assert subprocess.run([app,'--bad-flag'],capture_output=True).returncode==64
print('PASS redacted JSON, caller attribution and invalid arguments')
