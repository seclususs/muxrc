---
name: platform-detection
description: Probes host OS, shells, and tools (git, ShellCheck, shfmt) via detect-platform to pick .sh/.ps1 scripts and full paths. Run before host commands or on 'not found'.
---

# Platform detection

The host is where code is edited and checked; the target is Termux. Do not assume host OS, shell, or tools.

## Steps
1. Run the detector with no options:
   - POSIX shell present (`uname -s` works: Linux, macOS, WSL, Git Bash, MSYS, Cygwin): `sh .agents/skills/platform-detection/scripts/detect-platform.sh`
   - Windows PowerShell or cmd (`uname` not found): `powershell -NoProfile -ExecutionPolicy Bypass -File .agents/skills/platform-detection/scripts/detect-platform.ps1`; with PowerShell 7: `pwsh -NoProfile -File .agents/skills/platform-detection/scripts/detect-platform.ps1`
2. Read the `key=value` output. `tool.NAME` is the command: call a host tool by that full path, never by its bare name (PowerShell: `& 'C:\Program Files\Git\usr\bin\bash.exe' args`; quote paths with spaces). `cap.*` names a provider, not a command: run the matching `tool.*` path.
3. The output is a snapshot, not memory. When a path, flag, or version is not visible in the current context (long session, checkpoint summary), or a tool fails with "not found", run the detector again. It is read-only and fast.
4. For each step you need, read `cap.*` (best provider, or the fallback). Order and coverage effects: [fallback-matrix.md](./references/fallback-matrix.md).
5. Missing tool or failed detector: use the fallback and carry on without guessing paths; note which checks were skipped.
6. `hint.*` lines are suggestions. Offer them only if the user wants the tool; do not install system packages without approval; verify package ids with the package manager first.

## Output keys
`host.os` linux|macos|windows|android; `host.env` native|wsl|git-bash|msys|cygwin|termux; `host.arch`; `host.pkgmgr` (`pkg` on Termux); `tool.NAME` full path or `-`; `ver.shellcheck`, `ver.shfmt`; `cap.NAME` provider or `none`; `hint.NAME`; `run.scripts` sh|ps1. `--tools a,b` probes extra tools.

## Host command rules
- Every host script exists as `.sh` (needs a POSIX shell) and `.ps1` (Windows PowerShell 5.1+ or PowerShell 7+) with the same options, output, and exit codes. `sandbox-run.ps1` and `trace-run.ps1` are launchers that need a POSIX shell; without one they exit 3 and say so.
- Windows PowerShell 5.1 has no `&&`, `||`, or `?:`: run commands separately. Pass forward slashes to POSIX tools. Its `>` and `Out-File` write UTF-16, so scripts let git or .NET write files. It does not preserve embedded double quotes or empty arguments when it starts a native program (also PowerShell 7 with `$PSNativeCommandArgumentPassing = 'Legacy'`; see about_Parsing): a snippet passed as an argument can run as different text and still exit 0, so put it in a file.
- Git for Windows bundles `sh`, `bash`, `awk`, `sed` but may not put them on PATH; the `.ps1` scripts search its install directories, and `tool.*` prints the path they found.
- `host.env=termux` means you run inside the target: host-only assumptions do not apply.

## Gotchas
- Host `sh` may be bash or dash (`cap.syntax_posix` says which); `dash -n` catches parse errors only (arrays, `<<<`, `<(...)`, `|&`, `function f {}`), while `[[ ]]`, `${v//a/b}`, `source`, `$'..'`, `&>`, `read -p`, and `pipefail` pass `-n`. Also, dash 0.5.12 (Ubuntu 24.04) rejects `set -o pipefail` and leaves `LINENO` empty, whereas Termux dash 0.5.13.5 supports both (details: [dialects.md](../code-writing/references/dialects.md)).
- ShellCheck and shfmt versions differ between hosts and CI. A shfmt release with zsh support reads `.zsh` files as zsh from the extension (`cap.format_zsh=shfmt-diff-only`; 3.14.1 tested); an older one (3.8.0 in Ubuntu 24.04, `cap.format_zsh=manual`) parses them as bash, fails on zsh-only syntax, and can rewrite other syntax wrongly. Even 3.14.1 rejects some zsh (`for k v in ...`): a parse error on a `.zsh` file means unformatted, not defective. Any parser or printer flag (`-ln zsh`, `-i`) makes shfmt ignore `.editorconfig`, so run `shfmt -d FILE.zsh` with no flags.
- macOS and BSD userland differ from Termux's (`sed -i`, `date`, `readlink`, `stat` flags, no `timeout`): results there are indicative. With Homebrew coreutils the harnesses use `gtimeout`.
- Exec bits do not survive Windows hosts or zip files: call scripts through their interpreter.
- Windows: `& .\x.ps1` fails with PSSecurityException ("not digitally signed") under the default execution policy or after a zip download. Use `powershell -NoProfile -ExecutionPolicy Bypass -File x.ps1` (per-file alternative: `Unblock-File`).
- `zsh` is usually absent on Windows: zsh files are then checked by heuristics only (`coverage=partial`); WSL or MSYS2 provide `zsh -n`.
