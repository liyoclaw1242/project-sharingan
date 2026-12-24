# Sharingan

## Check this Mac

Run the installed app in read-only mode when a user asks about local load.

```sh
"$HOME/Applications/Sharingan.app/Contents/MacOS/Sharingan" --json
```

- Allow about five seconds. Parse stdout only after exit 0. Expect schema_version 1.
- Summarize the reason and recommended action in the user's language. A top consumer is a clue, not proof of a fault.
- A null codex.self means no verified local match. Do not guess from a shared directory. Quiet threads can be waiting for input.
- Never infer permission to stop work, restart apps or delete caches from a report.
- Do not use the private --sample output in chat, logs, fixtures or commits.

## Maintain the app

- main.m samples macOS and hosts WebKit. report.js owns attribution, priority and redacted exports. index.html renders the local UI.
- Keep exported strings on a fixed allowlist. Add tests for both human and JSON output when changing diagnostics.
- Run ./build.sh, node test-ui.js and python3 test.py on macOS. Native test commands are in README.md.
- Keep local captures under .check/ and review git diff --cached before committing.
