---
name: code-review
description: Audits diffs and whole shell files via diff-collect, verifies callers and references, and gates defects on evidence. Use for reviews, audits, 'what changed', or pre-commit.
---

# Code review

Read-only: report findings, do not edit. On a request to review and fix, report verified issues first, then fix them (through `code-writing`, or `termux-customization` for configuration files); confirm with the user before major or destructive fixes.

## Modes
- Review: verified issues, ordered by impact.
- Change analysis ("what changed", "analyze the diff"): what changed, where, and why.

Both modes use the same evidence procedure. When reviewing your own changes, read the collected diffs, files on disk, and the plan rather than relying on memory, and state what was checked from disk.

## Evidence procedure
1. Scope: `git --no-pager status --short`. With no diff (clean tree or existing-code request), review the named files or those listed by `lint-shell --list` (`code-writing`), skip steps 2-3, and read each file whole.
2. Collect the diff to disk: `sh .agents/skills/code-review/scripts/diff-collect.sh` (or `powershell -NoProfile -ExecutionPolicy Bypass -File .agents/skills/code-review/scripts/diff-collect.ps1`). Options: `--staged`, `--unstaged`, `--range A..B`, `--include-agent`, `--out DIR`, `--chunk N`. Default scope excludes `.agent`, `.agents`, and `.artifacts`.
3. Verify `verify=ok` (`verify=mismatch` means re-run or read changed files directly), add `--include-agent` if `excluded=N` omits edited agent files, and read every collected diff range and `skipped` row in `MANIFEST.tsv` completely.
4. Read each in-scope file whole in its current state, plus callers of changed functions, files sourcing a changed library (with their shebang), project configs (`.editorconfig`, `.shellcheckrc`), and `--help` text or docs when present.
5. Reference check: verify every command, option, function, variable, path, URL, package, and version exists and works (search definitions, `command -v` + `--help`, primary sources). Check behavioral claims in comments/docs/commits against `sandbox-run`, `trace-run`, or SSH device checks; a missing dependency or unproven required assumption is a real issue, otherwise note it as unverified.
6. Run `lint-shell` (`code-writing`) on changed files and read every ERROR, WARN, and `SUMMARY`.
7. Review spec compliance (every hunk matches the request or plan without unrequested behavior) and code quality (`Checklist` below). For change analysis, state what changed, where (`file:line`), behavior effect, and stated/inferred intent.
8. Summarize the findings (or state that none were found) and note any skipped files or unverified checks.

`diff-collect` writes under `.artifacts/diff` by default; pass `--out` inside the workspace if the viewer cannot open that path.

## Evidence gate
Report an item as a defect only when all three hold; otherwise mention it separately as unverified without editing it:
1. Fact: `path:line` and what the code does.
2. Evidence: a failing reproducer run through a harness (`systematic-debugging` step 2, with shell and version), a cited rule or primary source violation, or a deterministic check for non-behavioral defects (unused code with zero references, ShellCheck error). Lint INFO, style preferences, and "could fail" are not defects.
3. Intent check: no recorded commit or comment justifies the code, or new evidence contradicts it.
   No issues found is a valid result.

## Checklist
- Correctness & safety: requested behavior, verified command/path assumptions, exit codes, edge cases, quoting, `--` before operands, no untrusted `eval`, guarded `rm -rf`, `mktemp` + trap, no secrets, no silent overwrites, idempotency, fail-fast.
- Termux & dialect: `$PREFIX`/`$HOME`/`$TMPDIR`, valid shebang, no exec/chmod/symlink in shared storage, `termux-*` guarded, no root assumptions; no bashisms in sh, no bash habits in zsh, `local x; x=$(...)`, `pipefail` probed in sh.
- Logging, comments & style: stderr logs, native wrapper output (`L002`), <= 36 char log text (`L003`), no numbered comments (`C002`), exact `#` banners, ShellCheck/shfmt clean.
- Scope & performance: no unnecessary abstractions/options/duplicated helpers, no forks in loops or startup; draft commit matches repo style.

## Gotchas
- `git diff` in the terminal can be cut by output limits and omits untracked files; `diff-collect` avoids both and validates against `--numstat`.
- A clean lint does not prove correctness: read the logic. Reading it can also find nothing wrong.
- Review the code on disk, not the author's description.
- Findings outside the diff are valid when the change breaks them (callers, docs, consumers) or when auditing existing code; do not demand unrelated changes.
- Focus on real bugs and compatibility issues rather than minor polish.
