---
name: code-writing
description: Writes and refactors Termux sh, bash, and zsh scripts or wrappers, plus runs format-shell, lint-shell, and sandbox-run. Use for code edits and cleanups; not for audits.
---

# Code writing

Runtime facts: `termux-environment`. Host tools missing: `platform-detection`.

Use for new or changed shell code (scripts, functions, wrappers, installers, aliases) and for behavior-preserving cleanup (rename, extract, move, split, merge, deduplicate, simplify).

## Dialect
- Existing file: keep its dialect (shebang, else extension). Convert only when asked. A sourced library must be valid in every file that sources it: search for its `source`/`.` lines and read each caller's shebang before judging a construct.
- New file: interactive config, functions, aliases, prompt, wrappers -> zsh module. Standalone script, installer, boot script, helper for minimal environments -> POSIX sh (Termux `sh` is dash). Use bash only when the project's scripts are bash (see `dialect.*` in repo-map) or arrays, associative arrays, or `[[ ]]` are truly needed.
- Never mix: a file with an `sh` shebang contains no bashisms; the lint gate enforces it.
- Shebang: follow the project's dominant form (`shebang` lines of repo-map). Without a convention use `#!/data/data/com.termux/files/usr/bin/<interpreter>` (needs no termux-exec); `/bin/...` and `/usr/bin/env` forms work only through termux-exec.
- Details: [dialects.md](./references/dialects.md), [posix-sh.md](./references/posix-sh.md), [zsh.md](./references/zsh.md).

## Build checklist
- Match existing repo structure; use `main "$@"` entry and single-purpose functions; libraries and modules do no work at source time.
- Fail fast: `set -eu` (sh/bash), `${1:-}` for optional arguments; validate arguments and required commands up front with a clear stderr message and a non-zero exit.
- Idempotent: a re-run changes nothing. Check state first; `mkdir -p`, `ln -sfn`, `grep -qxF line file || printf '%s\n' line >> file`; write via temp file in the same directory then `mv`; back up user files before overwriting; remove temp files in an `EXIT` trap and map signals with `trap 'exit 130' INT` and `trap 'exit 143' TERM` (a cleanup-only trap on `INT TERM` lets the script resume after the signal and loses its status).
- Quote expansions; `--` before user-supplied operands; no `eval` of untrusted data; guard `rm -rf` on variables against empty or prefix-less paths.
- Keep scripts, state, and executables in `$HOME` or `$PREFIX`; shared storage is for data exchange only.
- `termux-*` API tools: guard with `command -v` and provide a fallback (they need the Termux:API app and the `termux-api` package).
- Declare then assign: `local x; x=$(cmd)` (a combined `local x=$(cmd)` hides the exit status).
- Performance: no forks in loops or in shell startup; prefer parameter expansion and builtins over `sed`/`awk`/`cut` for simple string work.

## Output and logging
Find the project's logger and prefix convention with `logui.*` in repo-map. Identify wrappers and integrations by role (search definitions and call sites), not by file name; [wrapper-names.txt](./scripts/wrapper-names.txt) feeds lint `L002`.

## Quality gate (run after every edit)
`sh .agents/skills/code-writing/scripts/lint-shell.sh [paths]` or `powershell -NoProfile -ExecutionPolicy Bypass -File .agents/skills/code-writing/scripts/lint-shell.ps1 [paths]`
- Format modified sh/bash files first: `sh .agents/skills/code-writing/scripts/format-shell.sh --write PATH...` (or the `.ps1` flavor). Without `--write` it prints diffs and exits 1. It runs shfmt via `.editorconfig` with no flags (any flag ignores `.editorconfig`), skips trees without `.editorconfig`, and never writes zsh. `--out FILE` stores the diff; exit 3 means shfmt is missing (format by hand per `.editorconfig`).
- No paths = every shell-like file of the repository (agent directories and `.artifacts/` excluded). Output: `LEVEL file:line [CODE] message` and one `SUMMARY ... coverage=full|partial skipped=...` line. Options: `--dialect`, `--no-external`, `--strict`, `--max-per-rule`, `--root`, `--list` (print dialect and file only), `--out FILE` (write findings to a file and print only SUMMARY; use for more than about 200 lines, for example `.artifacts/lint/report.txt`).
- Uses ShellCheck (+ `.shellcheckrc`), shfmt (+ `.editorconfig`, only when one exists), dialect syntax checks, and heuristics from [patterns.tsv](./scripts/patterns.tsv) (bashisms in sh, zsh pitfalls, FHS paths, banner borders, CRLF, log-prefix evidence) plus built-in checks for numbered comments and log message length. Missing tools give `SKIP` lines and `coverage=partial`: note what was skipped.
- Heuristic hits are leads: confirm against the code. Suppress a confirmed false positive with a trailing `# lint-ignore: CODE`. Here-document bodies are skipped; `H001` means a delimiter never closed and later lines were not checked.
- ERROR must be fixed; WARN fixed or justified. ShellCheck info/style notes count as WARN: judge by new findings in the files you changed, not by the repository total. `INFO` lines (heuristics and advisories) are leads: confirm a failure or a violated rule before editing, and never edit only to silence one.
- `L002` (WARN) = a log prefix or logger call inside a function named like a system command or CLI integration ([wrapper-names.txt](./scripts/wrapper-names.txt); a trailing `*` matches a prefix). Add the project's wrapper and integration names there (find them with repo-map definitions; do not guess), then remove the prefix and keep native output. `L001` (INFO) confirms prefixed output matches the project's convention.
- `C002` (WARN) flags numbered full-line comments (`# 1.`, `# 2)`, `# Step 3:`), and `L003` (WARN) flags `log_*` text over 36 characters (multi-line messages and function definitions are skipped): rewrite the comment or split the log call.
- ShellCheck skips zsh by design. For `.zsh` files the gate prints an advisory `FMT` hunk count or `SKIP shfmt-zsh` when shfmt lacks zsh support (it would parse as bash). Review `shfmt -d FILE.zsh` (no flags) hunks by hand and never overwrite: it can turn `$+commands[a-b]` into `$+commands[a - b]`. Match existing zsh style.

## Test
- Run scripts only through a harness, never directly on the host: `sh .agents/skills/code-writing/scripts/sandbox-run.sh --stub-termux --twice -- path/to/script [args]` (see `--help` for `--stub`, `--seed`, `--env`, `--timeout`, `--keep`). It isolates `HOME`/`PREFIX`/`TMPDIR` and checks idempotency (second run keeps status and files identical), sets `TERMUX_VERSION=sandbox` (scripts checking `uname -o` or `getprop` take host paths), stubs `sudo`/`doas` (exit 127), and does not remap literal `/data/data/com.termux` paths. CWD, absolute host paths, network, and host commands still run live, so read the script for destructive commands first.
- Behavior and facts only the device shows (permissions, termux-exec, Android, Termux:API, `uname -o`, `getprop`, `id`, `su`, `pkg`, `dpkg`, storage) cannot be proven by the sandbox. Check them on the device over SSH (`termux-environment`, Device checks over SSH) and list exact commands for anything not verified.
- Sourced modules and libraries have no entry point: test them through a 3-line driver run in the sandbox (zsh: `source "${0:A:h}/mod.zsh"; fn args`; sh: `. "$(dirname "$0")/mod.sh"; fn args`; add `--dialect`).
- Snippets and reproducers are files: write them under `.artifacts/temp/` and run `-- FILE` through the harness (quote handling differs by host shell: `platform-detection`). Record the shell and its version (`$BASH_VERSION`, `zsh --version`).
- Tests: write a test script under `.artifacts/temp/` only when complex or subtle runtime behavior needs repeatable verification. Behavior-preserving cleanup: Structural cleanup below.

## Structural cleanup (behavior unchanged)
Rename, extract, inline, move, split, merge, deduplicate, or simplify with behavior fixed: same stdout, stderr, exit codes, files written, environment variables set, and defined names (`functions`, `aliases`, variables, hooks, `source` order).
- Baseline first under `.artifacts/temp/`: record `git --no-pager status --short`, `lint-shell` on scope files, and deterministic `sandbox-run` cases (normal, no-args, invalid input, `--help`, plus `declare -F` or `print -rl -- ${(ko)functions}` if dynamic definitions exist) before the first edit.
- Move or refactor one small step at a time, then rerun the baseline checks (compare `time zsh -i -c exit` when moving startup code). Fix or revert a failing step before continuing.
- Search all definitions and callers (`def` in repo-map, `grep`) before renaming or deleting; never rename user-facing commands, aliases, or env vars without approval, and keep wrapper text, streams, and exit codes identical.
- Move code verbatim before editing it in a later step, keeping original load order and source-time effects; remove dead code only when repo search shows no use and the user requested it.

## Gotchas (tested in dash 0.5.12 and 0.5.13.5, busybox ash 1.36.1, bash 5.2, zsh 5.9 unless noted)
- dash: arrays, `<<<`, `<(...)`, `function f {}` are parse errors; `[[ ]]`, `${v//a/b}`, `source`, `local -r` fail at run time; `cmd &> f` runs `cmd` in the background and creates an empty `f`; `echo -e` prints `-e`; `$'..'` is literal text in 0.5.12 and expanded in 0.5.13.5; `read -p` is accepted. `dash -n` catches only the parse errors.
- `echo "a\tb"` expands in dash and zsh but not in bash: use `printf '%s\n'`.
- bash: `"${a[@]}"` of an empty array under `set -u` is an error before 4.4 (4.3.0 tested) and valid from 4.4 (4.4.18, 5.2 tested); Termux ships bash 5.3. `${v,,}` and `${v^^}` work in bash only (zsh: `${(L)v}` or `${v:l}`; dash and busybox: `bad substitution`).
- `cmd | while read` loses variables in dash, busybox, and bash; zsh keeps them: use a temp file or here-document.
- `local x=$(cmd)` hides failure; `set -e` does not fire inside conditions or `&&`/`||` lists.
- `pipefail` is missing in dash 0.5.12 and present in 0.5.13.5, the version in termux-packages master (POSIX.1-2024 adds it): probe with `(set -o pipefail) 2>/dev/null && set -o pipefail`; check the device's `dpkg -s dash`. `LINENO` is empty in 0.5.12 and set in 0.5.13.5.
- zsh: no word splitting of `$var`; arrays are 1-indexed (`${a[0]}` is empty); `read -p` is a coprocess (use `read 'v?prompt'`); `${!v}` unsupported (use `${(P)v}`); an unmatched glob is an error (use `(N)`); never name a variable `path`, `status`, `argv`, `commands`, ... (`local path=` breaks command lookup).
- `emulate -L zsh` first in reusable zsh functions.
- Verify utility flags against Termux GNU coreutils (`pkg show coreutils`); macOS/BSD flags differ (`platform-detection`).
