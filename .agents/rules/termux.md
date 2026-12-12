---
trigger: always_on
description: "Termux skill routing, target constraints and muxrc log/comment conventions."
---

# Termux

Project routing and conventions for `muxrc`.

| The task is | Use |
| --- | --- |
| to write, lint, format, sandbox or trace shell scripts and wrappers | [termux-shell](../skills/termux-shell/SKILL.md) |
| to verify or rely on Termux and Android runtime behavior | [termux-environment](../skills/termux-environment/SKILL.md) |
| to configure Termux `.properties`, colors, fonts, zsh init or boot tasks | [termux-customization](../skills/termux-customization/SKILL.md) |

## Target and execution

- **Target:** Termux on Android (`aarch64` primary, plus `arm`, `i686`, `x86_64`), rooted or non-root. Use `$PREFIX`, `$HOME` and `$TMPDIR`, never FHS paths (`/usr`, `/etc`, `/tmp`, `/bin`). All files use LF line endings.
- **Isolated runs:** Never run project scripts directly on the host; use `sandbox-run` or `trace-run` in [termux-shell](../skills/termux-shell/SKILL.md) (`-n` syntax checks and `lint-shell` are the exception). A host run checks syntax and logic only, not Termux or Android runtime behavior.
- **Scratch files:** Harness outputs and temporary test drivers live under `.muxrc/` (gitignored).
- **Shell standards:** Follow [termux-shell](../skills/termux-shell/SKILL.md) for dialect rules, formatting, linting and wrapper checks.

## Output contract by code role

Follow existing `log_*` calls shown by `repo-map` in [termux-shell](../skills/termux-shell/SKILL.md). Defaults when none exist:

- **Installers and general utilities:** flat lowercase log text (no indent) on stderr with prefixes `[*]` info, `[+]` success, `[-]` warn/skip, `[!]` error and `[?]` prompt.
- **System-command wrappers and CLI integrations:** no prefixes and no project logger. Keep native wording, streams and exit codes. Identify wrappers by role, not file name, and verify output and exit code before and after changes.

## Log text

A Termux phone screen is narrow (~50 columns at default font, ~37 zoomed).

- Keep each `log_*` message at most 36 characters (4-char prefix plus text fits 40 columns).
- State one short fact per log call: no cause chains, step narration or repeated success messages. Put paths on their own line.

## Comments

- Explain only the non-obvious *why* (a Termux/Android constraint, workaround or hazard).
- No numbered or step comments (`# 1.`, `# Step 2:`, `# First,`).
- Section banners use `#` borders equal to the title length (`#######` / `# title` / `#######`).
