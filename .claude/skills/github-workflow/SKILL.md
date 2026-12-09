---
name: github-workflow
description: Safe Git and GitHub workflow for FoodLink, covering inspecting state, branching, staging only intended files, reviewing diffs, preparing commits and pull requests, and protecting main. Use at the start and end of every task, and whenever committing, pushing, branching, opening a PR, syncing with origin, or when the user asks about Git.
---

# Git and GitHub workflow for FoodLink

Remote: `origin` → `github.com/MuhammadAdeel0072/FoodLink---Smart-Food-Donation-Rescue-App`.
Development target: `main`. Note that `origin/HEAD` points to `iqtedar`, so GitHub's
default branch differs (DEC-16). For PRs, confirm the base branch with the user.
Other local branches (`adeel`, `backup-*`, `review-foodlink-admin`,
`temp-check-foodlink-stash`) and the 3 existing stashes belong to the user. Never delete,
drop or rewrite them.

## 1. Start of every task

```sh
git status
git branch --show-current
git log --oneline -5
git fetch origin            # safe, read-only for the working tree
git rev-list --left-right --count HEAD...origin/main
```
Write down any pre-existing modified or untracked files. They are **not yours**. Don't
stage, revert or "clean up" them.

## 2. Hard rules

Never do these without explicit approval in the current conversation:
- `git commit`, `git push`, `git merge`, `git rebase`, `git cherry-pick`
- `git reset` (any mode), `git clean`, `git checkout -- <path>`, `git restore`,
  `git stash` (push/pop/drop), `git branch -D`, `git tag -d`, `git commit --amend`

Never, even with approval, unless the user personally insists after a warning:
- force-push (`--force`, `-f`, `--force-with-lease`) or overwriting remote history
- `--no-verify`, or skipping signing
- committing secrets (`.env*`, service-account JSON, keystores, `key.properties`)

Approval for one action does not carry over to the next one.

## 3. Preparing a commit (you prepare, the user approves)

1. `git status` and `git diff` on the files you changed. Read the **whole** diff.
2. Run verification: `flutter analyze --no-pub lib test` and `flutter test --no-pub`
   (+ emulator/rules tests if relevant).
3. Make sure no unrelated files are included: `pubspec.lock` (unless the dependency
   change is intended), `legacy/`, `build/`, `.idea/`, `*.iml`, `analysis.txt`,
   `donor_analysis.txt`, screenshots, scratch files.
4. Present to the user:
   - the exact file list to be committed
   - a short summary of each file's change
   - the verification results
   - the proposed message (imperative subject ≤ 72 chars, body says what and why,
     with SRS IDs)
5. Only after approval: `git add <file> <file> ...` **by explicit path** (never
   `-A`, `.` or `-u`), then `git diff --staged --stat` to confirm, then commit.
6. Push only if separately approved: `git push origin <branch>`. If the push is
   rejected as non-fast-forward, stop and report it. Never force.

## 4. Branching

- For multi-step features, suggest a feature branch from an up-to-date `main`:
  `feature/<phase>-<short-name>` (for example `feature/p2-firebase-auth`).
  Ask before creating one.
- Keep branches focused on one phase or feature, so diffs stay reviewable.

## 5. Pull requests

- `gh` CLI is **not installed** on this machine (checked 2026-12-10). Either ask the
  user to install it, or give them the PR title and body to paste.
- PR body: summary, SRS IDs covered, screenshots for UI changes, test evidence, risks,
  follow-ups. End with the attribution line the harness supplies.
- Suggest that reviewers use the `code-reviewer` and `security-reviewer` agents for
  Firebase and rules changes.

## 6. Protecting main (recommendations for the user; this repo can't enforce them)

Suggest GitHub branch protection on `main`: require a PR, require 1 review, block
force-push and deletion, and once CI exists, require the analyze and test checks.
Changing GitHub settings is the user's decision.

## 7. End of task report

Always finish with `git status --short` and a list of what changed, what was **not**
committed, and anything that needs the user's decision.
