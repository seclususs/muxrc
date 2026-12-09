---
trigger: always_on
description: "Termux routing, target constraints, shell tooling and muxrc log/comment conventions."
---

# Termux

Termux routing and conventions for this repository.

| The task is | Use |
| --- | --- |
| to write, lint, format, sandbox or trace shell scripts and wrappers | [termux-shell](../skills/termux-shell/SKILL.md) |
| to verify or rely on Termux and Android runtime behavior | [termux-environment](../skills/termux-environment/SKILL.md) |
| to configure Termux `.properties`, colors, fonts, zsh init or boot scripts | [termux-customization](../skills/termux-customization/SKILL.md) |

## Target and tooling

- **Target:** Termux on Android (`aarch64` primary, plus `arm`, `i686` and `x86_64`), rooted or non-root. Use `$PREFIX`, `$HOME` and `$TMPDIR`, never FHS paths (`/usr`, `/etc`, `/tmp`, `/bin`). All files use LF line endings.
- **Isolated runs:** Never run project scripts directly on the host outside [sandbox-run](../skills/termux-shell/scripts/sandbox-run.sh) or [trace-run](../skills/termux-shell/scripts/trace-run.sh) (`-n` syntax checks and [lint-shell](../skills/termux-shell/scripts/lint-shell.sh) are the exception). A host run verifies syntax and logic only, not Termux or Android behavior.
- **Scratch files:** `sandbox-run` and `trace-run` write under `.muxrc/` (gitignored).

## Shell standards

- Keep sourced libraries and modules free of side effects at source time.
- Scope variables (`local` where supported), quote `"${VAR}"` and put `--` before operands.
- Send data to stdout, and send logs and errors to stderr (`>&2`).
- Lint sh and bash with [lint-shell](../skills/termux-shell/scripts/lint-shell.sh), and skip ShellCheck on zsh (`zsh -n` plus diff-only `shfmt` advisory). Format sh and bash with [format-shell](../skills/termux-shell/scripts/format-shell.sh), and never auto-rewrite `.zsh`.

## Output contract by code role

Follow [repo-map](../skills/termux-shell/scripts/repo-map.sh) (`logui.*` calls) first. Defaults when none exists:

- **Installers and general utilities:** flat lowercase log text (no indent) with prefixes `[*]` info, `[+]` success, `[-]` warn/skip, `[!]` error and `[?]` prompt.
- **System-command wrappers and CLI integrations:** no prefixes and no project logger. Keep native wording, streams and exit codes. Identify wrappers by role ([wrapper-names.txt](../skills/termux-shell/scripts/wrapper-names.txt) feeds lint `L002`), not file name, and verify output and exit code before and after changes.

## Log text

A Termux phone screen is narrow (~50 columns at default font, ~37 zoomed).

- Keep each log message at most 36 characters (4-char prefix plus text fits 40 columns).
- State one short fact per log call: no cause chains, step narration or repeated success messages. Put paths on their own line.

## Comments

- Explain only the non-obvious *why* (a Termux/Android constraint, workaround or hazard).
- No numbered or step comments (`# 1.`, `# Step 2:`, `# First,`). Lint `C002` flags them.
- Section banners use `#` borders equal to the title length (`#######` / `# title` / `#######`).
