# 📖 Asymmetric Agent Planning Protocol (AAPP) — Technical Manual

> **The executive technical manual and navigational portal for zero-drift autonomous agent workflows.**
>
> 🍳 **Practical Recipes**: For task-oriented how-to guides, see the [AAPP Cookbook](COOKBOOK.md).  
> ⚡ **Quick Reference**: For daily terminal commands and quick lookups, see [CHEATSHEET.md](CHEATSHEET.md).  
> 🏠 **Repository Overview**: For project pitch and installation quickstart, see [README.md](README.md).

---

## 🏛️ 1. Core Architectural Axioms

**Runtime Requirements:** `git` and `perl` (`>= 5.26`, core modules only).

The AAPP runtime enforces four fundamental axioms mechanically through Git plumbing and verification hooks:

1. **Zero Context Pollution (Orphan Worktrees)**:
   Agent behavioral rules (`.agents/`), planning scratchpads (`.plans/`), and enforcement engines (`.githooks/`) reside on isolated Git orphan branches mounted as concurrent worktrees. Planning artifacts, debate scratchpads, and agent instructions never touch application source history.
   *Specification*: [Worktree Architecture](docs/concepts/01-worktree-architecture.md) · [Git Plumbing Mechanics](docs/reference/12-git-plumbing.md).

2. **The Blast Radius Lock (Deterministic Containment)**:
   Autonomous agents are strictly confined to the explicit `### 📂 Target Files` declared in the active blueprint. Layer 1 (`blast-radius-guard`) intercepts write tool operations before touching disk, and Layer 2 (`aapp-pre-commit`) validates staged changes at commit time.
   *Specification*: [Blast Radius Engine](docs/concepts/02-blast-radius-engine.md) · [Security & Threat Model](docs/concepts/04-security-and-threat-model.md).

3. **The Two-Lane Separation Law (Issues vs. Plans)**:
   Defects in existing shipping code are tracked in the flat issue ledger (`.plans/ISSUES.md`). New features, capabilities, and multi-file refactors are tracked as blueprints in `.plans/current/`. The lanes never merge. Resolved issues are physically relocated to archive ledgers.
   *Specification*: [Two-Lane Governance](docs/concepts/03-two-lane-governance.md) · [Issue Protocol](docs/reference/07-issue-protocol.md).

4. **The Clean Break Invariant (Zero Backward Fallbacks)**:
   In refactors, migrations, and schema upgrades, clean breaks are the mandatory default. Autonomous agents never unilaterally introduce backwards-compatibility shims, legacy aliases, or dual-syntax parser regexes unless explicitly registered in the blueprint's Section 2.
   *Specification*: [Document Governance](docs/reference/11-document-governance.md) · [Integration & Rebase](docs/reference/10-integration-and-rebase.md).

---

## 🧭 2. Master Specification Map (The Diátaxis Directory)

AAPP organizes technical documentation following the Diátaxis architecture:

### 💡 Conceptual Specifications (`docs/concepts/`)
High-level architectural deep-dives explaining mechanics, design rationale, and trust models:
* [01. Worktree Architecture & Storage Primitives](docs/concepts/01-worktree-architecture.md): Orphan branches, detached commits, and worktree isolation.
* [02. Dual-Layer Blast Radius Enforcement](docs/concepts/02-blast-radius-engine.md): Write-time interception and commit-time verification gates.
* [03. Two-Lane Governance (Issues vs. Plans)](docs/concepts/03-two-lane-governance.md): Issue ledgers, relocation invariants, and plan promotion.
* [04. Security Boundaries & Threat Model](docs/concepts/04-security-and-threat-model.md): Pair-programming containment and shell containment boundaries.

### 📚 Reference Manuals (`docs/reference/`)
Authoritative, exhaustive specifications, schemas, tables, and lookup dictionaries:
* [01. Lifecycle State Machine](docs/reference/01-lifecycle-state-machine.md): Plan statuses, state transitions, and execution gates.
* [02. CLI Commands & Verbs Reference](docs/reference/02-cli-commands-and-verbs.md): All 35 CLI verbs across 4 tested tiers with parameter variations.
* [03. Configuration Reference](docs/reference/03-configuration-matrix.md): Every `aapp.*` setting, grouped by role, with its default and every value it accepts; the environment variables the kit reads.
* [04. Plugin & Hook Engine](docs/reference/04-plugin-and-hook-engine.md): the machine's and the team's hook registry, `aapp hooks add`, dual delivery, and the lifecycle events.
* [05. AI Attribution Suite & Notes](docs/reference/05-ai-attribution-and-notes.md): Emailless semantic trailers, Git notes asymmetry, and switchboard modes.
* [06. Action Plugin Protocol](docs/reference/06-plugin-protocol.md): JSON envelope exchange contract for external action plugins.
* [07. Issue Tracker Protocol](docs/reference/07-issue-protocol.md): External tracker integration, event payloads, and sync loops.
* [08. JSON Output Schemas](docs/reference/08-output-json.md): Structured telemetry schemas for programmatic CLI consumers.
* [09. Event Telemetry & Logging](docs/reference/09-event-telemetry.md): Append-only out-of-tree event audit logging contracts.
* [10. Worktree Integration & Rebase](docs/reference/10-integration-and-rebase.md): Rebase rules, squash integration, and worktree cleanup.
* [11. Three-Tier Document Governance](docs/reference/11-document-governance.md): Engine templates, hybrid files, and pure domain data tiers.
* [12. Git Plumbing & Worktree Mechanics](docs/reference/12-git-plumbing.md): Detached orphan commits, remote synchronization, and worktree repair.
* [13. Planning Health Engine](docs/reference/13-planning-health-engine.md): The ledger and plan integrity checks, what each refuses, and which verbs run them.
* [14. Agent Skills & Slash Commands](docs/reference/14-agent-skills-and-slash-commands.md): The kit's skills, their slash commands and CLI actions, how they reach each agent, custom skills and context efficiency.
* [15. Configuration Hierarchy](docs/reference/15-configuration-hierarchy.md): Where a setting stands, which value counts, and `aapp config`, which shows and writes them.
* [16. Group Amendments](docs/reference/16-group-amendments.md): How a plan asks for a file or a correction outside its own plan (`aapp amend`, the ledger found from the plan named), approval, the amendment commit, request states, requests returning to their plans at a group's `done`, and small corrections to an archived plan (`aapp amend archived`).
* [17. Companion Development](docs/reference/17-companion-development.md): Working on several repositories at once: hosted AAPP companions, the other topologies, the write guard, status and push.
* [18. Plan ID Allocation](docs/reference/18-plan-id-allocation.md): The Plan ID counter, the `aapp-planid` provider a team needs, its contract, and what happens when it fails.
* [19. Platform Verification](docs/reference/19-platform-verification.md): Where the kit is tested, the known risks elsewhere, how to check it on your machine and how to report (always the last page).
* [20. Lifecycle Governance](docs/reference/20-lifecycle-governance.md): Governance modes (`hitl`, `lax`, `strict`, `autonomous`), external handler JSON IPC contracts, and mode-aware RFC review guidance.
* [21. Review Process](docs/reference/21-review-process.md): Design reviews via local RFCs (`aapp review draft`) and implementation reviews via signed findings, fixes, and pre-done checks (`flag`, `fix`, `check`).

### 🍳 Practical Recipes & Operations
* [AAPP Cookbook](COOKBOOK.md): Hands-on recipes organized by topic under `docs/recipes/`.
* [Troubleshooting Guide](docs/guides/01-troubleshooting.md): Diagnosing and recovering from common errors, blocks, and desynchronizations.

---

## ⚡ 3. Quick Operational Cheat Matrix

### Reading a command line
Every command is written in one order, `aapp <noun> <action> <target> [ <keyword> <value> ]... [ <token> ]... "<text>" [ json ] [ quiet ]`, and every form uses one notation (`[ … ]` optional, `( a | b )` one of, `...` repeated). An unknown argument refuses the whole command before any write, pointing to `aapp help <verb>`. The order, the notation, texts, quotes and refusals are explained in [How to read a command line](docs/reference/02-cli-commands-and-verbs.md#how-to-read-a-command-line).

| Objective | CLI Command | Slash Command | Enforced Precondition |
| :--- | :--- | :--- | :--- |
| **Morning Briefing** | `aapp status` | `/aapp` or `/aapp-status` | Clean git status |
| **Draft Plan** | `aapp draft <slug> [issue <n>]` | `/aapp-plan` | Free incubator drafting |
| **Declare TDD Tests** | `aapp tdd <id>` | `/aapp-tdd` | Plan in `📝 Refining` |
| **Freeze Design** | `aapp freeze <id>` | `/aapp-freeze` | Questions resolved |
| **Activate Execution** | `aapp start <id>` | `/aapp-start` | Plan in `🔷 Frozen` |
| **Design Review** | `aapp review draft <id>` | `/aapp-review` | Plan in `🟣 Under Review` or `📝 Refining`; the RFC is local |
| **Implementation Review** | `aapp review flag <id> [ file <path> ] "<finding>"` | `/aapp-review` | Plan in `⚡ In Development` or `🏁 Implemented`; the implementer answers with `aapp review fix`; a finding takes an implemented plan back `⚡ In Development` |
| **Plan-Bound Commit** | `aapp commit "<msg>"` | — | Inside Target Files |
| **Close & Archive** | `aapp done <id>` | `/aapp-done` | Plan in `⚡ In Development` or `🏁 Implemented`; verification complete |
| **Plan Group** | `aapp group draft <slug>`, `group add <gid> <pid> <position> "<text>"`, `group landing <gid> ( feature \| parent )`, `group start <gid>`, `group done <gid>`; `aapp group <gid>` shows the member pipeline, `group spec <gid>` the specification a member reads | — | A member added before it starts; the landing set before freeze: `feature` (default) members land on the group's feature branch, `parent` on the group's parent, no feature branch cut; `aapp start` / `aapp done` on a group run `group start` / `group done` |
| **Fix Queued Bug** | `aapp issue fix <num>` | `/aapp-fix` | Cleared on roadmap |
| **Correct an Archived Plan** | `aapp amend archived <pid> file <path> "<reason>"`, then `aapp amend approve <pid> <k>` and, in its mini plan, `aapp commit request <k> "<msg>"` | — | The plan in `done/` or `release/*/plans/`; a small correction only (no new module, design change or refactor); it lands on the development branch with its own changelog line, recorded as a `C<k>` line in that plan |
| **Emergency Brake** | `aapp pause hold [ reason "<text>" ]` | `/aapp-pause` | Quarantines stashes |

### Execution Invariants

- A plan turns `🏁 Implemented` by itself when its work is finished: every §3 task closed, no review finding open or planned and, in atomic commit mode, its one commit recorded (a group: every member archived). Whichever comes last, the last tick, deviation or `aapp commit`, makes the switch. Closing the last item is the final step: it is refused, naming the files, while a Target File is uncommitted, so commit everything first. An uncommitted file in `.agents` only gives a warning: every session shares that checkout, and the change may be another's. No verb sets it by hand. It keeps its Target Files from other plans but writes and commits no code; unticking a task (`aapp plan commit`), withdrawing the deviation that closed one or flagging a finding (`aapp review flag`) takes it back `⚡ In Development`. `aapp done` archives it as before.
- A §3 task is closed when ticked, or when dropped by a deviation: `aapp amend deviation <id> task <n.m> "<reason>"` turns the line into `- [-] Task <n.m>: … (DEV-<k>)` in the deviation's commit; `aapp amend withdraw <id> DEV-<k>` opens it again. A hand edit to `[-]` is refused by the design lock. `aapp done` refuses a plan (or a member) with an open task, listing each.
- Every code commit that passes the kit's checks is recorded in the clone it was made in. One that skipped them (`--no-verify`, `SKIP_BLAST_RADIUS=1`, a clean `git cherry-pick` or `git revert`) is not: Git's output names the command to run, `aapp status` lists it, and `aapp done` refuses the plan until `aapp commit adopt <sha>… [ plan <id> ]` has checked the commit against the plan's Target Files. A commit pulled from another clone that is on a plan's branch is checked the same way. Commits older than the record count as recorded ([12. Git Plumbing](docs/reference/12-git-plumbing.md#the-commit-record)).
- A drafted plan carries an empty protocol block: the `<!-- AAPP-PROTOCOL:START … -->` and `<!-- AAPP-PROTOCOL:END -->` markers under its header fields.
- `aapp draft` writes the kit's refine checklist (`templates/checklists/refine-checklist.md`) into the plan's local scratch file, `.plans/pickup/scratch/<id>.md`, once: a helper the digest, review and freeze skills read through, with room for the agent's dated notes; what it turns up goes into the plan. `aapp plan commit` writes it again only when the file is missing. A group plan (`aapp group draft`) keeps it until its `done`.
- `aapp start` fills the protocol block with the kit's execution invariants (`templates/checklists/execution-invariants.md`, headed by their version) and replaces the scratch file's checklist with the execution skeleton.
- `aapp done` and `aapp plan abort` empty the block again (markers kept) and remove the scratch file.
- The invariants are the kit's: an upgrade changes them for every project, and nothing is copied into a project. A project's own execution rules (a test runner, a build check, a linter) go in `.agents/PROJECT.MD`; the invariants' last item points the agent there.

---

## 🚦 4. Lifecycle Governance & Review Gates

AAPP provides pluggable governance policies to prevent autonomous AI agents from unilaterally chaining lifecycle transitions (`draft` → `freeze` → `start` → `done`) without human review.

### Governance Modes (`aapp.governance`)

- **`hitl` (Human-in-the-Loop, default)**: Standard collaborative development. Enforces skill turn-yield boundaries between lifecycle phases. If `aapp.governanceHandler` is configured, lifecycle gates query the external authority; if unconfigured, human review is enforced via turn yields.
- **`strict`**: Mandatory gatekeeping for production or sensitive repositories. Transition verbs (`freeze`, `start`, `done`, `abort`) fail closed unless an external program (`aapp.governanceHandler`) returns Exit 0.
- **`lax`**: Low-risk prototyping. Dynamic warnings are emitted, but hard refusals are relaxed.
- **`autonomous`**: Headless batch runners (`/goal`, CI/CD, overnight daemons). Gates auto-approve as long as internal invariants (blast radius, green tests, zero open questions) pass.

### External Authority Contract (`aapp.governanceHandler`)

External authorities (web consoles, orchestrators, daemons) communicate with AAPP via stdio JSON IPC:
- **Ingress**: AAPP passes a JSON payload detailing the requested transition (`action`, `plan_id`, `plan_title`, `current_status`, `target_status`, `target_files`, `unresolved_open_questions`) to the handler's STDIN.
- **Egress**: Exit 0 signals approval. Exit non-zero signals refusal, with optional JSON on STDOUT providing structured diagnostics (`reason`, `review_url`, `prompt_instruction`).
- **Configuration**:
  - `aapp config set governance <mode>`
  - `aapp config set governanceHandler <path-or-command>`
  - `aapp config set governanceTimeout <seconds>` (default: 10s)
  - With a machine install these count from the system's `main.conf` only: the command prints the `sudo` line to run.

### Group Amendment Verification Protocol (`verify_amendment`)

When refining design-locked sections of a group plan in development, `AAPP::Hooks::PreCommit` queries the governance handler for authorization tokens:
- External authority signs off on amendment decision `R<n>` and issues a verification `token`.
- Pre-commit hook invokes the governance handler with action `verify_amendment`, exempting authorized changes from the design lock without requiring `git commit --no-verify`.
- Falls back to manual CLI approval (`aapp amend approve <pid> <n>`) when no handler is configured.

---

## 🧭 Continuous Navigation
- 🍳 [Cookbook Catalog](COOKBOOK.md)
- ⚡ [Daily Cheatsheet](CHEATSHEET.md)
- 🏠 [Repository Overview](README.md)
