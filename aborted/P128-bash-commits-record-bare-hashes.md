# 🗺️ Plan P-128: Bash Commits Record Bare Hashes
* **Created:** 2026-10-21
* **Last Refined:** 2026-10-21
* **Target Issue:** none
* **Plan ID:** P-128
* **Changelog:** Changed: a plan's `Commits:` line records bare commit hashes, without the branch
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ❌ Aborted
* **Aborted:** 2026-12-27
* **Abort Reason:** Obsolete: written for the bash line, which the Perl port replaced
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
For the bash line of the kit (`develop` / `bashdev`); the Perl port already reads the hash only (P-115 `AAPP::State::plan_commits`).

Since P-39 the header records each commit as `` `sha` (branch) ``. Nothing reads the branch: every reader takes the hash, and since plan worktrees the branch is the plan's own `plan/P<n>-…`, deleted at `done`. The writers stop writing it; the reader takes the hash and ignores anything after it, so lines already written stay readable and nothing is migrated.
```markdown
* **Commits:** `8e51e53`, `3090f15`
```
`* **Base:**` keeps its branch: integration reads it.

---

## 2. Technical Blueprint

1. **Writers drop the branch** (one token each): `lib/cmd_commit.sh` commit/adopt (``"\`$short_s\`"``) and amend (``"\`$new_sha\`"``), `lib/cmd_plan.sh` auto-rebase (``"\`$c_sha\`"``) and squash (``"\`$SQ_NEW\`"``), `templates/aapp-post-rewrite` (``"\`$s\`"``).
2. **The reader takes the hash** (`parse_plan_commits`, `lib/aapp-lib.sh`): the item pattern becomes ``^`([0-9a-fA-F]+)` `` with anything after it ignored; it prints the hash alone. Callers already take the first field.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`: lines written before keep their `(branch)`; the reader ignores it, nothing is rewritten.

---

## 🔨 3. Implementation Steps & Execution Checklist

- [ ] Task 1.1: Tests first: `test_parse_plan_commits` prints the hash for `` `sha` `` and `` `sha` (branch) ``; `aapp commit` records `` `sha` `` with no branch.
- [ ] Task 1.2: §2 items 1 and 2; the contract lines of `commit.md` and `aapp_lib.md` name the bare form.
- [ ] Task 1.3: `./aapp test strict quiet` green.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/aapp-lib.sh` -> `parse_plan_commits` prints the hash only.
- [ ] `lib/cmd_commit.sh` -> Commit, adopt and amend write no branch.
- [ ] `lib/cmd_plan.sh` -> Auto-rebase and squash write no branch.
- [ ] `templates/aapp-post-rewrite` -> Rewritten hashes written without branch.
- [ ] `tests/aapp_lib_test.sh` -> Parser test.
- [ ] `tests/verbs/commit.sh` -> Recorded form after a commit.
- [ ] `lib/docs/verbs/commit.md` -> Records the hash.
- [ ] `lib/docs/core/aapp_lib.md` -> `parse_plan_commits` prints hashes.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/` -> The Perl port reads the hash already (P-115).
- [ ] `.plans/` -> Lines already written stay as they are.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-27:** Plan aborted: Obsolete: written for the bash line, which the Perl port replaced
* **2026-10-21:** Drafted for the bash line: `Commits:` records bare hashes; the P-39 branch record was never read.
