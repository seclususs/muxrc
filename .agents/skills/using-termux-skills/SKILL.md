---
name: using-termux-skills
description: Entry skill that separates discussion from tasks, maps repo layout (repo-map), plans checks, routes to domain skills, and verifies completion. Open on conversation or task start.
---

# Using Termux skills

## Mode
Decide the mode from the message. Do not announce it and do not ask the user to pick.
- Discussion (question, explanation, opinion, comparison, brainstorm, status, "why"): answer directly. Ground each project fact in a file opened now (file:line) and each platform fact in a primary source. No implementation or code changes.
- Task (edits files, runs commands, reviews or analyzes diffs or changes, debugs, researches for a deliverable, produces code or config): the flow below.

A discussion that ends in a decision to change something, or any request inspecting diffs or what changed, is a task. When the mode itself is unclear, ask before acting. Each new unrelated task starts here again with fresh project facts.

## Task flow
Read-only reviews go from step 5 straight to `code-review`, then step 10. Small edits run only the steps they need.
1. Host: before the first host command, and again after a "not found" failure, open `platform-detection` and run `detect-platform` (`run.scripts` picks `.sh` or `.ps1`).
2. Project: run `sh .agents/skills/using-termux-skills/scripts/repo-map.sh [--root DIR] [--max N]` (or the `.ps1` flavor) once per conversation, and again if the tree changes outside your edits, to get `git`, `conf`, `dirs`, `dialect.*`, `shebang`, `def`, `termux_cmds`, `logui.*`, and `commits`. Read the config files it lists (and any relevant docs or `--help` text if present).
3. Ambiguity: resolve ambiguous requirements before any work.
4. Route: open each needed `SKILL.md` from `Routing` before editing or running scripts.
5. Facts: search primary sources for missing or possibly stale package, flag, API, version, or platform behavior.
6. Diagnose (bug or failure tasks): use `systematic-debugging` to capture, reproduce, and isolate the root cause before planning or editing.
7. Plan before writing or changing code, scripts, or configuration: list the requirements and the checks that verify them in `.artifacts/temp/plan.md` or the reply. Reopen before major steps, and do not silently widen scope or drop checks.
8. Build: use `code-writing` for shell code and behavior-preserving cleanup, or `termux-customization` for Termux config. Add a test script when needed.
9. Verify against the plan in order: format and lint (`format-shell`, `lint-shell`), config validation (`check-termux-config` for `.properties`), behavior runs (`sandbox-run`), then diff and review (`diff-collect`, `code-review`). Failed checks return to step 6, then step 8 before re-verifying.
10. Done: confirm `Done when` holds, then reply.

## Routing
- What changed; analyze a diff, commit, or audit a whole file: `code-review` (change analysis).
- Review, audit, "find bugs", "is this correct", pre-commit check: `code-review`.
- Error, crash, wrong output, hang, "not working": `systematic-debugging` (+ `termux-environment`).
- Write or change a script, function, wrapper, installer, alias; or restructure without behavior change (rename, extract, move, split, merge, deduplicate, simplify): `code-writing` (+ `termux-environment`).
- Theme, properties, prompt, init, startup speed: `termux-customization` (+ `code-writing`).
- How Termux or Android behaves (paths, storage, packages, permissions, root), or a check that needs the device: `termux-environment` (device checks over SSH).
- A host tool is missing or failing: `platform-detection`.

A request matching several rows opens all of them; `systematic-debugging` comes before implementation skills (`code-writing`, `termux-customization`). A review that also asks for fixes reports verified issues first (`code-review`) before editing. A request for ideas or a roadmap is a discussion; implementing the chosen idea is a task.

## Done when
- Planned checks pass: lint shows no ERROR, `code-review` leaves no unresolved issue, and `check-termux-config` shows no ERROR when `.properties` files changed.
- Behavior checks pass in `sandbox-run` or on the device when runtime behavior changed; otherwise note what could not be tested dynamically and why.
- Ad-hoc commands do not replace planned checks; cite actual commands, results, deviations, and any unverified item before replying.
