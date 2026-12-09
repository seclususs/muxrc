---
name: termux-shell
description: "Writes, lints, formats, sandboxes and traces Termux sh, bash and zsh scripts and wrappers. Use for shell code changes, dialect checks or shell debugging in muxrc."
---

# Termux shell

Termux shell dialect rules, repository mapper, formatter, linter and isolated run/trace harnesses. Runtime facts live in [termux-environment](../termux-environment/SKILL.md).

## Host tools

Project checks use `shfmt` (`format-shell`), `shellcheck`, `dash`, `busybox`, `bash`, `zsh`, `timeout` (or `gtimeout`) and `git`, with a POSIX `sh` or `bash` launcher needed for `sandbox-run` and `trace-run`. On Windows, `zsh` and `dash` usually require WSL or MSYS2.

## 1. Map and dialect

Run [repo-map](scripts/repo-map.sh) ([repo-map.ps1](scripts/repo-map.ps1)) to print `git`, `conf`, `dirs`, `dialect.*`, `shebang`, `def`, `termux_cmds`, `ext_cmds`, `logui.*` and `commits`.

```sh
sh scripts/repo-map.sh [--max N]
```

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\repo-map.ps1 [--max N]
```

- **Existing files:** keep the file's dialect (shebang, else extension). A sourced library must be valid in every caller's shell, so check all `source`/`.` callers' shebangs before editing.
- **New files:** interactive config, functions, aliases, prompt and wrappers belong in a zsh module. Standalone scripts, installers, boot scripts and minimal-env helpers use POSIX sh (`dash` on Termux). Use bash only when project scripts use bash or arrays/`[[ ]]` are needed.
- **Shebang:** match the repo's dominant form (`shebang` in `repo-map`). Without one, use `#!/data/data/com.termux/files/usr/bin/<interpreter>`, which needs no `termux-exec`.
- **Reference:** [dialects.md](references/dialects.md) (shell matrix, POSIX sh patterns and zsh rules).

## 2. Shell patterns

- Use `main "$@"` for executables, and keep sourced modules side-effect-free at source time.
- Fail fast with `set -eu` (sh/bash) and `${1:-}` for optional arguments.
- Write idempotently: check state first, use `mkdir -p` and `ln -sfn`, write via a temp file in the same directory then `mv`, remove temp files in an `EXIT` trap and map signals with `trap 'exit 130' INT` and `trap 'exit 143' TERM`.
- Guard `rm -rf` on variables, avoid `eval` on untrusted input, keep executables and state in `$HOME` or `$PREFIX` (never shared storage) and guard `termux-*` API commands with `command -v` plus a fallback.
- Declare then assign (`local x; x=$(cmd)`), because a combined `local x=$(cmd)` hides the exit status.
- Avoid forks in loops or shell startup, and prefer parameter expansion and builtins (`(( $+commands[tool] ))` in zsh).
- Keep system wrappers and CLI integrations in [wrapper-names.txt](scripts/wrapper-names.txt) free of UI log prefixes (`L002`).

## 3. Format and lint

Format sh and bash files with [format-shell](scripts/format-shell.sh) ([format-shell.ps1](scripts/format-shell.ps1)), then run [lint-shell](scripts/lint-shell.sh) ([lint-shell.ps1](scripts/lint-shell.ps1)). `format-shell` uses `.editorconfig` and never rewrites `.zsh`.

```sh
sh scripts/format-shell.sh --write PATH...
sh scripts/lint-shell.sh [--out FILE] [PATH...]
```

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\format-shell.ps1 --write PATH...
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\lint-shell.ps1 [--out FILE] [PATH...]
```

- `lint-shell` runs ShellCheck (`.shellcheckrc`), `shfmt` diff checks, dialect syntax checks and [patterns.tsv](scripts/patterns.tsv) heuristics (`B001-B026` bashisms, `Z001-Z006` zsh pitfalls, `T001-T005` Termux paths/`su`, `L001-L003` log contract and `C002` numbered comments).
- Suppress confirmed false positives with `# lint-ignore: CODE`.
- ShellCheck skips zsh. Review advisory `shfmt -d FILE.zsh` hunks by hand and never overwrite, because `shfmt` can corrupt `$+commands[a-b]`.

## 4. Sandbox and trace

```sh
sh scripts/sandbox-run.sh --stub-termux --twice -- SCRIPT [ARGS...]
sh scripts/trace-run.sh --shell dash -- SCRIPT [ARGS...]
```

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\sandbox-run.ps1 --stub-termux --twice -- SCRIPT [ARGS...]
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\trace-run.ps1 --shell dash -- SCRIPT [ARGS...]
```

- **Isolated run:** [sandbox-run](scripts/sandbox-run.sh) ([sandbox-run.ps1](scripts/sandbox-run.ps1)) isolates `HOME`, `PREFIX` and `TMPDIR`, stubs `sudo` and `doas`, sets `TERMUX_VERSION=sandbox` and checks idempotency. Run sourced modules through a short driver under `.muxrc/temp/`. CWD, network, literal `/data/data/com.termux` paths and host binaries are not sandboxed.
- **Xtrace debug:** [trace-run](scripts/trace-run.sh) ([trace-run.ps1](scripts/trace-run.ps1)) writes full xtrace logs under `.muxrc/trace/<UTC>/` (`--shell dash|busybox|sh|bash|zsh`). Check [errors.md](references/errors.md) for common symptoms.
- **Device limits:** Host runs cannot prove `termux-exec`, Android permissions, `Termux:API`, `su`, `pkg` or device `dash` behavior.

## Gotchas

- **dash:** arrays, `<<<`, `<(...)` and `function f {}` are parse errors. `[[ ]]`, `${v//a/b}`, `source` and `local -r` fail at runtime. `cmd &> f` runs `cmd` in background, `echo -e` prints `-e` and `dash -n` catches parse errors only. `pipefail` and `$LINENO` are absent in dash 0.5.12 and added in 0.5.13.5+, so probe with `(set -o pipefail) 2>/dev/null && set -o pipefail`.
- **bash vs dash/zsh:** `echo "a\tb"` expands in dash and zsh, not bash, so use `printf '%s\n'`. `cmd | while read` loses variables in dash, busybox and bash, while zsh keeps them.
- **zsh:** arrays are 1-indexed (`${a[0]}` is empty) and unmatched globs error unless `(N)` is used. `read -p` reads a coprocess, so use `read 'v?prompt'`. Never name locals `path`, `status`, `argv` or `commands`, and start reusable functions with `emulate -L zsh`.
