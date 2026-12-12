---
name: termux-shell
description: "Writes, lints, formats, sandboxes and traces Termux sh, bash and zsh scripts in muxrc. Use for shell code changes, dialect checks or debugging; skip for .properties theming."
---

# Termux shell

Termux shell dialect rules, repository mapper, formatter, linter and isolated run/trace harnesses. Run all skill scripts from the repository root. Runtime facts live in [termux-environment](../termux-environment/SKILL.md).

## Host tools

Project checks use `shfmt`, `shellcheck`, `dash`, `busybox`, `bash`, `zsh`, `timeout` (or `gtimeout`) and `git`, with a POSIX `sh` or `bash` launcher needed for `sandbox-run` and `trace-run`. On Windows, `zsh` and `dash` usually require WSL or MSYS2. When a tool is missing, `lint-shell` prints `SKIP <tool>` (partial coverage) and `sandbox-run`/`trace-run` exit `3`; report the skipped check instead of claiming full verification.

## 1. Map and dialect

Run [repo-map.sh](scripts/repo-map.sh) ([repo-map.ps1](scripts/repo-map.ps1) on Windows) before editing unfamiliar modules or adding helpers to inspect `git`, `conf`, `dirs`, `dialect.*`, `shebang`, `def`, `termux_cmds`, `ext_cmds`, `logui.*` and `commits`:

```sh
sh .agents/skills/termux-shell/scripts/repo-map.sh [--max N]
```

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .agents\skills\termux-shell\scripts\repo-map.ps1 [--max N]
```

- **Existing files:** keep the file's dialect (shebang, else extension). A sourced library must be valid in every caller's shell, so check all `source`/`.` callers' shebangs before editing.
- **New files:** interactive config, functions, aliases, prompt and wrappers belong in a zsh module. Standalone scripts, installers, boot scripts and minimal-env helpers use POSIX sh (`dash` on Termux). Use bash only when sibling scripts use bash or arrays/`[[ ]]` are needed.
- **Shebang:** match the repo's dominant form (`shebang` in `repo-map`). Without one, use `#!/data/data/com.termux/files/usr/bin/<interpreter>`, which needs no `termux-exec`.
- **Dialect details:** read [dialects.md](references/dialects.md) when writing non-trivial POSIX sh or zsh code, checking the shell compatibility matrix or resolving bashism replacements.

## 2. Shell patterns

- Keep sourced libraries and modules side-effect-free at source time (no output, prompts, directory changes or slow work).
- Use `main "$@"` for executables, fail fast with `set -eu` (sh/bash) and `${1:-}` for optional arguments.
- Scope variables (`local` where supported), quote `"${VAR}"`, put `--` before operands and separate declaration from command substitution (`local x; x=$(cmd)`) so exit status is preserved.
- Send data to stdout, and send logs and errors to stderr (`>&2`).
- Write idempotently: check state first, use `mkdir -p` and `ln -sfn`, write via a temp file in the same directory then `mv`, remove temp files in an `EXIT` trap and map signals with `trap 'exit 130' INT` and `trap 'exit 143' TERM`.
- Guard `rm -rf` on variables, avoid `eval` on untrusted input, keep executables and state in `$HOME` or `$PREFIX` (never shared storage) and guard `termux-*` API commands with `command -v` plus a fallback.
- Avoid forks in loops or shell startup, and prefer parameter expansion and builtins (`(( $+commands[tool] ))` in zsh).
- Keep system-command wrappers and CLI integrations in [wrapper-names.txt](scripts/wrapper-names.txt) free of UI log prefixes (`L002`). Add new project wrapper names there when introducing wrappers.

## 3. Format and lint

Format sh and bash files with [format-shell.sh](scripts/format-shell.sh) ([format-shell.ps1](scripts/format-shell.ps1)), then run [lint-shell.sh](scripts/lint-shell.sh) ([lint-shell.ps1](scripts/lint-shell.ps1)). `format-shell` reads `.editorconfig` and never rewrites `.zsh`.

```sh
sh .agents/skills/termux-shell/scripts/format-shell.sh --write PATH...
sh .agents/skills/termux-shell/scripts/lint-shell.sh [--out .muxrc/lint/report.txt] [PATH...]
```

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .agents\skills\termux-shell\scripts\format-shell.ps1 --write PATH...
powershell -NoProfile -ExecutionPolicy Bypass -File .agents\skills\termux-shell\scripts\lint-shell.ps1 [--out .muxrc/lint/report.txt] [PATH...]
```

- `lint-shell` runs ShellCheck (`.shellcheckrc`), `shfmt` diff checks, dialect syntax checks and [patterns.tsv](scripts/patterns.tsv) heuristics (`B001-B026` bashisms, `Z001-Z006` zsh pitfalls, `T001-T005` Termux paths/`su`, `L001-L003` log contract and `C002` numbered comments).
- Write output with `--out .muxrc/lint/report.txt` when linting many files (>200 lines of findings).
- Fix every `ERROR` and any `WARN` in changed files. Suppress confirmed false positives on the offending line with `# lint-ignore: CODE`.
- ShellCheck skips zsh; review advisory `shfmt -d FILE.zsh` hunks by hand and never overwrite, because `shfmt` can corrupt `$+commands[a-b]`.

## 4. Sandbox and trace

Run project scripts in [sandbox-run.sh](scripts/sandbox-run.sh) ([sandbox-run.ps1](scripts/sandbox-run.ps1)) to verify behavior and idempotency under isolated `HOME`, `PREFIX` and `TMPDIR`, or in [trace-run.sh](scripts/trace-run.sh) ([trace-run.ps1](scripts/trace-run.ps1)) to debug failing or misbehaving execution:

```sh
sh .agents/skills/termux-shell/scripts/sandbox-run.sh --stub-termux --twice -- SCRIPT [ARGS...]
sh .agents/skills/termux-shell/scripts/trace-run.sh --shell dash -- SCRIPT [ARGS...]
```

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .agents\skills\termux-shell\scripts\sandbox-run.ps1 --stub-termux --twice -- SCRIPT [ARGS...]
powershell -NoProfile -ExecutionPolicy Bypass -File .agents\skills\termux-shell\scripts\trace-run.ps1 --shell dash -- SCRIPT [ARGS...]
```

- **Sandbox scope:** `sandbox-run` stubs `sudo` and `doas`, sets `TERMUX_VERSION=sandbox` and checks idempotency (`--twice`). Test sourced modules through a short driver under `.muxrc/temp/`. CWD, network, literal `/data/data/com.termux` paths and host binaries are not sandboxed.
- **Xtrace debug:** `trace-run` writes full xtrace logs under `.muxrc/trace/<UTC>/` (`--shell dash|busybox|sh|bash|zsh`). Read [errors.md](references/errors.md) when diagnosing a runtime failure or unexpected trace.
- **Device limits:** host runs cannot prove `termux-exec`, Android permissions, `Termux:API`, `su`, `pkg` or device `dash` behavior.

## Critical traps

- **dash:** arrays, `<<<`, `<(...)` and `function f {}` are parse errors; `[[ ]]`, `${v//a/b}`, `source` and `local -r` fail at runtime; `cmd &> f` backgrounds `cmd`; `pipefail` is absent before dash 0.5.13.5, so probe with `(set -o pipefail) 2>/dev/null && set -o pipefail`.
- **echo vs printf:** `echo -e` prints `-e` in dash, and `echo "a\tb"` expands escapes in dash/zsh but not bash; always use `printf`.
- **zsh:** arrays are 1-indexed (`${a[0]}` is empty), unmatched globs error without `(N)`, `read -p` reads a coprocess (`read 'v?prompt'`), never name locals `path`/`status`/`argv`/`commands`, and start reusable functions with `emulate -L zsh`.
