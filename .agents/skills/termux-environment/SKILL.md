---
name: termux-environment
description: "Provides Termux and Android runtime constraints ($PREFIX, dash sh, termux-exec, shared storage, su/root, Termux:API). Use when verifying device behavior; skip for pure shell syntax."
---

# Termux environment

Termux and Android runtime constraints. Verify live device state (`termux-info`, `dpkg -s`, `pkg show`) before relying on version-specific behavior, and read [facts.md](references/facts.md) when you need upstream source URLs or device verification commands.

## Layout and environment

- **Prefix and FHS:** `$PREFIX` is `/data/data/com.termux/files/usr` and `$HOME` is `/data/data/com.termux/files/home`. `$PREFIX/bin` merges `/bin`, `/sbin`, `/usr/bin` and `/usr/sbin`. `$PREFIX/tmp` merges `/tmp` and `/var/tmp` (cleared on app restart) and `$PREFIX/var/run` replaces `/run`. Avoid hard-coded `/tmp`, `/usr`, `/etc`, `/bin` and `/home` (Android's `/etc` points to `/system/etc`).
- **Environment variables:** Termux exports `HOME`, `PREFIX`, `TMPDIR` and `TERMUX_VERSION`. App `v0.119.0+` also introduces `TERMUX__*` variables and deprecates `PREFIX`, so keep `$PREFIX` when supporting older releases.
- **PATH and Android binaries:** `PATH` contains only `$PREFIX/bin` on Android 7+, excluding `/system/bin`. Call Android binaries by absolute path with `LD_LIBRARY_PATH` and `LD_PRELOAD` unset.
- **termux-exec:** Loaded via `LD_PRELOAD` to intercept `exec()` (not direct `execve` syscalls), rewriting `#!/bin/sh` and `#!/usr/bin/env x` to `$PREFIX/bin`. Without it, FHS shebangs fail or hit `/system/bin/*`. `$PREFIX` shebangs work without `termux-exec`. Do not depend on `/system/bin/sh`.

## Shells, packages and storage

- **Shells and packages:** `$PREFIX/bin/sh` is `dash` (essential, `readlink "$PREFIX/bin/sh"` and `dpkg -s dash` on device). `bash` is essential and `zsh` is optional (`pkg install zsh`). libc is bionic (`aarch64`, `arm`, `i686`, `x86_64`). Prefer `pkg` over bare `apt`, and check `TERMUX_APP_PACKAGE_MANAGER` for pacman.
- **Packages:** `termux-tools` provides core utilities (`pkg show termux-tools`), while tools like `git`, `python`, `jq`, `zsh`, `termux-api` and `sudo` are typically optional. Guard external tools with `command -v`.
- **Shared storage:** `termux-setup-storage` links `~/storage/*` into shared storage, which is mounted `noexec`, forbids symlinks, is case-insensitive and rejects `chmod` (`Operation not permitted`). Keep scripts, state and symlink targets in `$HOME` or `$PREFIX`, and run scripts in shared storage as `sh file`.

## Termux:API, boot and Android limits

- **Termux:API and tools:** `termux-*` API commands require the Termux:API app, the `termux-api` package and Android permissions. Always guard them with `command -v` and provide a fallback. `termux-open`, `termux-wake-lock`, `termux-reload-settings`, `termux-setup-storage` and `termux-fix-shebang` ship with `termux-tools`.
- **Boot and settings:** For `.properties` and `~/.termux/boot/` placement rules, use [termux-customization](../termux-customization/SKILL.md). At runtime, Termux:Boot runs scripts only after the Termux:Boot app has been opened once via the Android launcher.
- **Android limits and detection:** Android 12+ enforces a system-wide phantom process limit and kills heavy background child processes (`signal 9`). Detect Termux with `[ -n "${TERMUX_VERSION:-}" ]` and `$PREFIX`, and inspect versions and architecture with `termux-info`.

## Root and non-root

- Termux runs under its own Android uid (`u0_aNNN`) and does not require root.
- `$PREFIX/bin/su` exists on every install (`termux-tools`) as a wrapper that unsets `LD_*`, resets `PATH` to Android directories, searches su binary paths and exits 1 with `No su program found` if absent. Because `command -v su` always succeeds, test actual root with `su -c true` under a timeout (a root manager may prompt).
- Inside `su`, `$PREFIX/bin` and `LD_PRELOAD` are absent, so pass an explicit `PATH` (and `LD_PRELOAD` if needed) to run Termux tools.
- Root-created files in `$HOME` or `$PREFIX` keep root ownership and can break non-root Termux. `pkg`, `apt` and `pacman` refuse to run as root.
- `sudo` (optional `pkg install sudo`) wraps `su` and requires Magisk/SuperSU-compatible `su` flags. Default to non-root code, detect root explicitly and degrade cleanly.

## Decision table

| Situation | Action |
|---|---|
| Temp file | `mktemp` under `$TMPDIR` with `EXIT` trap cleanup |
| Executable or script | Keep in `$HOME` or `$PREFIX` and `chmod +x` there |
| Optional/external command | `command -v x >/dev/null 2>&1 \|\| { echo "x missing: pkg install <pkg>" >&2; exit 1; }` |
| Android API (toast, clipboard, battery) | Guard `termux-*` with `command -v` and fallback |
| Root required | Check `su -c true` with timeout and provide non-root fallback |
| Long background job | Document `termux-wake-lock` and Android 12+ phantom process limits |
