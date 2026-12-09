---
name: termux-customization
description: "Configures Termux .properties (check-termux-config), colors, fonts, zsh init, aliases, prompt, startup speed and boot/services. Use for theming, shell init or Termux config."
---

# Termux customization

Termux configuration, theming and zsh startup rules. Shell linting uses [termux-shell](../termux-shell/SKILL.md) and Android path limits live in [termux-environment](../termux-environment/SKILL.md).

## Placement

| Goal | Location | Apply |
|---|---|---|
| Extra keys, cursor, bell, keyboard, fullscreen | `~/.termux/termux.properties` | `termux-reload-settings` (some require app restart) |
| Colors | `~/.termux/colors.properties` | `termux-reload-settings` |
| Font | `~/.termux/font.ttf` | `termux-reload-settings` |
| Aliases, functions, prompt, completion | zsh module sourced by `.zshrc` | new shell |
| Variables for all shells | `.zshenv` (minimal) | new shell |
| System-command wrapper | wrapper function (native output, no log prefixes) | new shell |
| Boot task | executable script in `~/.termux/boot/` (Termux:Boot) | reboot (keep script in `$HOME`) |
| Long-running service | `termux-services` (`runit`) | per `termux-services` docs |

## Validate and apply

Validate `.properties` files with [check-termux-config.sh](scripts/check-termux-config.sh) ([check-termux-config.ps1](scripts/check-termux-config.ps1) on Windows):

```sh
sh scripts/check-termux-config.sh FILE...
```

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\check-termux-config.ps1 FILE...
```

- Install config links idempotently with `ln -sfn`, and back up existing user files before replacing them.
- Tell the user how to apply changes (`termux-reload-settings`, new session or app restart).

## Rules and gotchas

- **Startup speed:** Measure before and after (`time zsh -i -c exit`, `zprof` in [dialects.md](../termux-shell/references/dialects.md#startup-speed)). Remove forks from startup, defer heavy plugins, cache completions and keep prompts free of blocking git or network calls.
- **Security:** `allow-external-apps` lets external Android apps execute commands in Termux, so change it only on explicit request.
- **Java `.properties` syntax:** Trailing spaces become part of the value (`true ` != `true`), trailing `\` continues lines, `#` and `!` start comments and CRLF corrupts values. Unknown keys are silently ignored, so verify keys against [properties.md](references/properties.md).
- **`extra-keys`:** Nested array of strings or `{key: 'X', popup: {...}}` objects. Validate bracket and quote balance with `check-termux-config`. Because [termux-keys.tsv](scripts/termux-keys.tsv) snapshots an upstream template, an unknown-key `WARN` means check the Termux wiki before assuming a typo.
- **Colors and styling add-on:** Colors use `#RGB` or `#RRGGBB` for `color0`-`color15`, `foreground`, `background` and `cursor`. Warn the user that the Termux:Styling add-on can overwrite `colors.properties` and `font.ttf`.
- **Shared storage and boot:** Never place executable or symlinked configs in shared storage. Boot scripts run without a tty, so avoid prompts and call `termux-wake-lock` early when needed.
