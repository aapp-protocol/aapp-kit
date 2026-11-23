# 🧩 Group Plan P-187: Post Port Docs Overhaul
* **Created:** 2026-11-22 | **Last Refined:** 2026-11-22
* **Plan ID:** P-187
* **Changelog:** Changed: overhaul user documentation, reference specs, guides, recipes, and manuals to match the pure Perl 5.26+ kit and noun-first CLI
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `e31d0aac` (develop)
* **Worktree:** .workspace/P187 (feature/post-port-docs-overhaul)
* **Feature Branch:** feature/post-port-docs-overhaul
* **Members:** P-137, P-189, P-190, P-191, P-192, P-193, P-195, P-196, P-197, P-198, P-199, P-200, P-201, P-202, P-203
* **Commits:** `1e6e732b`
<!-- A group plan writes no code. `aapp start <group> [base <branch>]` cuts `feature/<slug>` from the parent
     branch; members are planned with `aapp draft <slug> group P-187` (or `aapp plan join <id> P-187`) and
     start from the feature branch. `aapp done <group>` refuses while a member is open, applies the sections
     below, runs the pre-done gate on the feature branch and merges it into the parent. -->

> **Read this whole plan before starting or resuming any member.** §1 says why the group exists and how its success is measured; §2 holds the decisions every member keeps; `## Architecture & Codemap` is the target architecture. A member's own plan is read against them.

---

## 1. Goal
Bring every user-facing document (`docs/reference/`, `docs/concepts/`, `docs/guides/`, `docs/recipes/`, `README.md`, `MANUAL.md`, `CHEATSHEET.md`, `.agents/AGENTS.md`, `.agents/skills/`) into 100% factual alignment with the shipped Perl 5.26+ codebase (`lib/AAPP/`) and verb/core contracts (`lib/docs/`).

**Merge criterion:** Every member plan archived, zero stale bash/`aapp refine`/`state_matrix` references, all `docs` rows in `.plans/pickup/perl-port-findings.md` resolved, zero broken relative links or machine paths, and the `pre-done` gate green on the feature branch.

## 2. Shared Decisions
- **Two-phase member workflow (Check → Update):** Every member plan's `§3` has explicit per-file tasks: first **check** every claim, flag, config key, exit code, JSON field, event name, and command example against `lib/AAPP/` and `lib/docs/{verbs,core}/*.md`; second **update** the document.
- **Clean break from bash:** Document only the Perl 5.26+ runtime, noun-first CLI (`aapp plan`, `aapp issue`, `aapp pickup`, `aapp review`), `AAPP::JSON`, `AAPP::Text`, `AAPP::Config`, and `.git/aapp.log`. Remove all `.sh`, `bash`, `python3`, `aapp refine`, `state_matrix.md`, and `aapp matrix` references.
- **Code & contract boundary:** `lib/AAPP/` and `lib/docs/` are out of bounds for doc members. If code disagrees with `lib/docs/`, log an issue (`aapp issue log`) rather than documenting broken behavior; if a `lib/docs/` contract disagrees with right code, log an issue so the contract is fixed separately.
- **Port findings:** Each member checks `.plans/pickup/perl-port-findings.md` for `docs` rows in its files (e.g., F34 in `16-group-amendments.md`, F35 in `10-integration-and-rebase.md`).
- **Pending code plans coordination:**
  - **Do not wait for `P-109`** (lifecycle event coverage): Wave 2 (`P-197`) documents current shipped events now.
  - **Wait for `P-153` (`aapp group`) and `P-156` (CLI grammar):** `P-196` (`02-cli-commands-and-verbs.md`) and `P-199` (`14-agent-skills-and-slash-commands.md`) wait for `P-153` and `P-156` so command names and grammar are not written twice.
  - **Wait for `P-173` (`🔷 Frozen`, Agent Lifecycle Checklists):** `P-173` (`P-182`, `P-152`, `P-174`) moves templates to `templates/{documents,checklists,seeds}/`, injects/empties `execution-invariants.md` at `start`/`done`, adds `.plans/scratch/<plan-id>.md`, fires `on-refine` with kind `draft`, and updates `aapp-{digest,review,freeze,start}` skills. Sequence `P-195` (`01`), `P-197` (`04`), `P-199` (`14`), and `P-137` after `P-173` (or wait on `P-192` `11-document-governance.md` if `P-173` is imminent).
- **Portability & links:** Use repository-relative links only; zero `file:///` URIs or absolute machine paths.
- **New-verb & new-word coverage sweep:** Every verb in `lib/verbs.tsv` and every subcommand/word under `lib/AAPP/Runner/` (especially newly ported verbs/words with no prior docs: `aapp review`, `aapp help`, `aapp test`, `aapp offline`, `aapp pause status|resume`, `aapp plan amend|restore|rebase|queue|commit|rename|block|unblock|closes|join|leave`, `aapp issue commit|branch|note`, `aapp pickup commit`) must be verified as documented in `P-196` (`02-cli-commands-and-verbs.md`) and `P-137` (`MANUAL.md`, `CHEATSHEET.md`).

## 3. Members & Order
1. **P-189** (`P189-docs-ref-configuration.md`): `docs/reference/03-configuration-matrix.md`, `15-configuration-hierarchy.md` (Wave 1).
2. **P-190** (`P190-docs-ref-attribution-and-json.md`): `docs/reference/05-ai-attribution-and-notes.md`, `08-output-json.md` (Wave 1).
3. **P-191** (`P191-docs-ref-git-integration-companion.md`): `docs/reference/10-integration-and-rebase.md` (covers F35), `12-git-plumbing.md`, `17-companion-development.md` (Wave 1).
4. **P-192** (`P192-docs-ref-governance-and-health.md`): `docs/reference/11-document-governance.md`, `13-planning-health-engine.md` (Wave 1).
5. **P-193** (`P193-docs-ref-ids-and-platform.md`): `docs/reference/18-plan-id-allocation.md`, `19-platform-verification.md` (Wave 1).
6. **P-195** (`P195-docs-ref-lifecycle-and-issues.md`): `docs/reference/01-lifecycle-state-machine.md`, `07-issue-protocol.md` (Wave 2).
7. **P-196** (`P196-docs-ref-cli-verbs.md`): `docs/reference/02-cli-commands-and-verbs.md` — coordinate with `P-153`, `P-156`, `P-165` (Wave 2).
8. **P-197** (`P197-docs-ref-plugins-hooks-telemetry.md`): `docs/reference/04-plugin-and-hook-engine.md`, `06-plugin-protocol.md`, `09-event-telemetry.md` — coordinate with `P-109` (Wave 2).
9. **P-198** (`P198-docs-ref-group-amendments.md`): `docs/reference/16-group-amendments.md` (covers F34) — coordinate with `P-175` (Wave 2).
10. **P-199** (`P199-docs-ref-agent-skills.md`): `docs/reference/14-agent-skills-and-slash-commands.md` — coordinate with `P-173`, `P-153` (Wave 2).
11. **P-200** (`P200-docs-concepts-and-guides.md`): `docs/concepts/*.md`, `docs/guides/01-troubleshooting.md` (Wave 3).
12. **P-201** (`P201-docs-recipes-setup-integrations.md`): `docs/recipes/getting-started/*.md`, `docs/recipes/integrations/*.md` (Wave 3).
13. **P-202** (`P202-docs-recipes-plugins-and-hooks.md`): `docs/recipes/plugins-and-hooks/*.md` (Wave 3).
14. **P-203** (`P203-docs-recipes-workflows-troubleshooting.md`): `docs/recipes/workflows/*.md`, `docs/recipes/troubleshooting/*.md` (Wave 3).
15. **P-137** (`P137-perl-port-documentation-and-manuals.md`): `README.md`, `MANUAL.md`, `CHEATSHEET.md`, `.agents/AGENTS.md`, `.agents/skills/` (Wave 4).

**Order:** Wave 1 (`P-189`, `P-190`, `P-191`, `P-193`, and `P-192` if not waiting on `P-173`) runs in parallel first. In Wave 2: `P-198` (`16-group-amendments.md`) can run after `P-175` or now; `P-197` (`04/06/09`) does not wait for `P-109` (coordinate `on-refine` `draft` with `P-173`); `P-195` (`01/07`) waits for `P-173`; `P-196` (`02`) waits for `P-153` and `P-156`; `P-199` (`14`) waits for `P-153`, `P-156`, and `P-173`. Wave 3 (`P-200`–`P-203`) runs in parallel after Wave 1–2 `docs/reference/` specs are verified. Wave 4 (`P-137`) runs last after Waves 1–3.

## Architecture & Codemap
*Every changed section of `ARCHITECTURE.md` and `.agents/CODEMAP.md`, written out whole in a ```` fence, under the exact heading it has (or will have) in the file. Members do not edit these files; read the sections here as the target architecture. At the group's `done` a section replaces the file's section with the same heading, or is added at the end. `aapp plan commit` records a base line above each fence: `done` refuses a section the file changed meanwhile. Write `No changes.` under a file that keeps its content.*

### ARCHITECTURE.md
No changes.

### .agents/CODEMAP.md
No changes.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `ARCHITECTURE.md` -> Sections from `## Architecture & Codemap`, applied at the group's `done`.
- [ ] `.agents/CODEMAP.md` -> Sections from `## Architecture & Codemap`, applied after the merge.

### 🛑 Out of Bounds (Do Not Touch)

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📋 Amendments Ledger

### Scope Requests

### Decisions

---

## 📦 6. Change Log & Refinement History
* **2026-11-23:** Plan implementation completed and archived to done/.
* **2026-11-22:** Group started: `feature/post-port-docs-overhaul` from `develop`.
* **2026-11-22:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-22:** Group drafted.
