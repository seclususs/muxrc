# Dialects

Termux `sh` is dash (verify on device). `(t)` marks tested behavior: dash 0.5.12 and 0.5.13.5 (built from upstream tarballs), busybox ash 1.36.1, bash 4.3.0 and 4.4.18 (built from upstream tarballs) and 5.2, and zsh 5.9. Other cells follow documented behavior.

## Matrix

| Feature | POSIX sh (dash) | bash | zsh |
|---|---|---|---|
| `[[ ]]` | no: `[[: not found` at run time, `dash -n` accepts it (t) | yes | yes |
| Arrays | no; use `set --` or newline lists | 0-indexed | 1-indexed; `${a[0]}` empty (t) |
| Associative arrays | no | `declare -A` | `typeset -A` |
| `local` | accepted, not POSIX (t) | yes | yes |
| `echo -e` | prints `-e` (t) | works | works |
| `echo "a\tb"` | tab (t) | literal `\t` (t) | tab (t) |
| `read -p prompt` | not POSIX (`-r` only); dash accepts it (t) | prompt | coprocess error (t) |
| `<<<`, `<(cmd)`, `$'..'`, `${v//a/b}` | no: `<<<` and `<()` are parse errors, `${v//a/b}` fails at run time; `$'..'` is literal text in dash 0.5.12 and expanded in 0.5.13.5 (t) | yes | yes |
| `cmd &> f` | no: runs `cmd` in background, output not redirected, creates empty `f` (t) | yes | yes |
| `source`, `function f {}` | no; use `.`, `f() {}` | yes | yes |
| `pipefail` | absent in dash 0.5.12 (t), present in 0.5.13.5 (t) | yes | yes |
| Unquoted `$var` splitting | yes | yes | no (t) |
| `cmd \| while read` variables | lost (t, also busybox) | lost (t) | kept (t) |
| `$LINENO` | empty in dash 0.5.12 (t); set in dash 0.5.13.5 and busybox ash (t) | yes | yes |
| Unmatched glob | stays literal (t) | literal | error `no matches found` (t); `(N)` qualifier |
| `set -e` in `a && b` | not triggered (t) | not triggered | not triggered |
| `"${a[@]}"` of empty array under `set -u` | no arrays | error before 4.4 (4.3.0 (t)); valid from 4.4 (4.4.18, 5.2 (t)) | valid (t) |
| `${v,,}`, `${v^^}` | `bad substitution` (t, also busybox) | yes, bash 4+ (4.3.0, 4.4.18, 5.2 (t)) | `bad substitution` (t); use `${(L)v}` or `${v:l}` (t) |

Files with bash shebangs keep bash (`dialect.*` in `repo-map`). Start from POSIX sh and use bash features only when needed.

## POSIX sh (Termux dash)

### Replace bashisms

| Instead of | Use |
|---|---|
| `[[ $a == b* ]]` | `case $a in b*) ... ;; esac` |
| `[ a == b ]` | `[ a = b ]` |
| `${v//a/b}`, `${v:1:2}` | `sed`, `case`, or trims `${v#p}` `${v%s}` |
| arrays | `set -- "$@" item`; newline lists read with `while IFS= read -r` |
| `echo -e`, `echo -n` | `printf '%s\n'`, `printf '%s'` |
| `read -p "x"` | `printf 'x' >&2; read -r v` |
| `source f` | `. f` |
| `function f { }` | `f() { }` |
| `cmd &> f` | `cmd > f 2>&1` |
| `<<< "$s"` | `printf '%s\n' "$s" \| cmd` or a here-document |
| `<(cmd)` | temp file or pipe |
| `(( i++ ))` | `i=$((i + 1))` |
| `$RANDOM`, `$EUID`, `$OSTYPE` | `$$`, `$(id -u)`, `uname -s` |
| `local -r`, `declare` | `local`, `readonly` |
| `set -o pipefail` | `(set -o pipefail) 2>/dev/null && set -o pipefail` |
| `trap ... ERR` | `trap ... EXIT` plus explicit status checks |

### Patterns

```sh
# Arguments
while [ $# -gt 0 ]; do
  case $1 in
    -h | --help) usage; exit 0 ;;
    --) shift; break ;;
    -*) die "unknown option: $1" ;;
    *) break ;;
  esac
  shift
done

# Numeric check
case $n in '' | *[!0-9]*) die "not a number: $n" ;; esac

# Capture and check
out=$(cmd) || die "cmd failed"

# Strip a CR (works in every dash; $'\r' needs a dash newer than 0.5.12)
cr=$(printf '\r'); v=${v%"${cr}"}

# Variables out of a loop: avoid the pipe subshell
cmd > "${tmp}/out"
while IFS= read -r line; do count=$((count + 1)); done < "${tmp}/out"

# Idempotent append
grep -qxF "$line" "$file" 2> /dev/null || printf '%s\n' "$line" >> "$file"

# Termux detection
[ -n "${TERMUX_VERSION:-}" ] && echo "running in Termux"
```

Quote `"${var}"`, put `--` before operands, use `<< 'EOF'` for literal here-documents and prefer `command -v` over `which`.

## zsh (Termux)

### Startup files and modules

Load order (zsh manual): `.zshenv` (every shell: no output, never assume a tty), `.zprofile` (login), `.zshrc` (interactive), `.zlogin` (login). `ZDOTDIR` defaults to `$HOME` and `zsh -f` skips them. Keep `.zshenv` minimal and place interactive logic in `.zshrc` modules (discover module loading by searching `source` in the project rc file). Modules guard against double sourcing, define functions only and avoid output, prompts or slow work at source time.

### Function hygiene

- First line `emulate -L zsh` (localizes options and resets zsh defaults).
- Use `local`/`typeset` for locals and `typeset -g` for intended globals.
- Write output with `print -r -- "$x"` and errors with `print -u2`; avoid `echo` (zsh expands escapes by default).
- Never name variables after special parameters: `path`, `status`, `argv`, `commands`, `functions`, `aliases`, `options`, `parameters`, `pipestatus`, `prompt`, `reply`, `fpath`, `cdpath`, `manpath`.
- Check command presence without a fork: `(( $+commands[tool] ))` (`shfmt` may rewrite hyphenated names inside `$+commands[...]`, so review its diff).
- Sourced file path: `${(%):-%x}`; absolute: `${${(%):-%x}:A}` (`$BASH_SOURCE` does not exist).
- Unmatched globs fail by default; `files=(*.x(N))` yields an empty array.
- No word splitting on `$var`: use arrays, `${(s: :)v}` or `${=v}`.
- Arrays are 1-indexed (`${a[-1]}` last, `${#a}` length).
- Indirect expansion `${(P)name}`, eval-safe quoting `${(q)v}` and lines to array `${(@f)"$(cmd)"}`.
- Prompted read: `read 'v?prompt: '`. `cmd | while read` keeps variables in zsh.
- Hooks: `autoload -Uz add-zsh-hook; add-zsh-hook precmd fn`.

### Startup speed

Measure first with `time zsh -i -c exit`, or `zmodload zsh/zprof` at the top of `.zshrc` and `zprof` at the end. Remove forks (`$(...)`) and external commands from startup, defer plugin loading, cache completion dumps and `zcompile` large files. Re-measure to confirm.

### Checks

Run `zsh -n file` (syntax), `zsh -f -c 'source file'` (load without rc interference) and `trace-run` for traces. ShellCheck does not support zsh and `shfmt` is diff-only (`shfmt -d FILE.zsh`, no flags).
