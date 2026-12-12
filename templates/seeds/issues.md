# 🐛 Issues: Active Technical Backlog

> **Rows are written by `aapp issue log`, never by hand:** `aapp issue log <sev> <type> [ file <path> [ file <path> ]... ] [ note "<text>" ] "<symptom>"` takes the id and writes the row (queueing for work is a person's step with `aapp issue queue <num>`).
>
> **Active Backlog Only:** Every row below is an unresolved defect or gap. When resolved, issues are relocated to `.plans/done/000-issues-archive.md` and their line, if they were on the work queue (`issues_road_map.md`), goes.

| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status | Branch |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| #1 | `Medium` | `CORE` | YYYY-MM-DD | `src/core.py:42` | Example issue description stating exact symptom. |  | 🟡 `Incubated` |  |
| #2 | `High` | `CLI` | YYYY-MM-DD | `src/cli.py:110` | Example issue whose fix spans multiple modules. | [P-2](current/P2-cli-refactor.md) | 🔵 `Planned` |  |

---

### 📋 Schema & Metadata Specification

* **`#`**: The issue's id, prefixed with `#`: a number (`#1`, `#49`; unpadded positive integers), or a tracker's own key where one keeps the issues (`#PROJ-101`: a capital letter, then capitals or digits, a dash, digits).
* **`Sev` (Severity)**: Technical impact:
  - `Critical`: Breaks core runtime, causes data corruption, or bypasses security/write-guards.
  - `High`: Major functionality failure or unexpected crash.
  - `Medium`: Isolated feature failure, CLI ergonomics, portability issue.
  - `Low`: Formatting, cosmetic, or documentation drift.
* **`Type` (Extensible Domain Taxonomy)**: One word of the project's list, `aapp.issueTypes` (default `CORE`), written in the list's letters; `aapp issue log` refuses any other.
  - **Recommended Core Vocabulary** (for the list):
    - `CORE`: Core execution engine, runtime algorithms, language internals.
    - `CLI`: Command-line interface, argument parsing, terminal output, prompts.
    - `UI`: User interface, web views, components, layout, styling, UX.
    - `DB`: Database, ORM, schemas, migrations, persistent storage.
    - `NET`: Networking, API endpoints, HTTP/gRPC, socket protocols, remote sync.
    - `SEC`: Security, authentication, authorization, write guards, sandboxing.
    - `HOOK`: Git hooks, tool use interceptors, lifecycle plugins.
    - `DOCS`: Documentation, README, user manuals, starter templates.
    - `TEST`: Test suites, regression harnesses, CI/CD pipelines, assertions.
    - `PERF`: Performance, memory leaks, latency, caching, stream buffering.
  - **Extensibility Rule**: Projects may declare custom domain tags (e.g., `ML`, `AUDIO`, `3D`). Linters warn on unknown tokens, never block.
* **`Date`**: Date discovered (`YYYY-MM-DD`).
* **`Location`**: File path and line reference (`path/to/file.ext:123`).
* **`Symptom / Problem`**: What is wrong, in one line of at most 250 characters. **No real data**: nothing copied from a live system (record contents, log lines, identifiers, host names). Real data goes in the note (`aapp issue log … note "<text>"`, or later `aapp issue note <num> "<text>"`), which is kept outside Git and never in this file.
* **`Target Plan / Fix`**: Written by verbs only, never notes: empty until the issue is promoted (`aapp draft <slug> issue <num>` writes `[P-xx](current/…)`) or blocks a plan (`aapp issue hotfix` writes `blocks [P-xx](…)`). A direct fix writes its changelog entry at its first commit (`aapp commit changelog "<what the fix changed>" "<msg>"`), and `aapp issue commit` refuses any other text here.
* **`Status`**: `🟡 Incubated` (recorded, unscheduled) · `🔵 Planned` (promoted to a blueprint) · `🟠 In Progress` (active execution).
  *(Note: `✅ Resolved` does NOT exist in this table; resolved items are relocated to `.plans/done/000-issues-archive.md`).*
* **`Branch`**: The branch the issue's fix must land on. Empty means the development branch (`aapp.devBranch`). Optional, and written by verbs only: leave it empty when logging a row. `aapp issue branch <num> <name>` names a branch; `aapp issue hotfix` names the blocked plan's parent branch, or `<name>` with `branch <name>`. `aapp issue fix` opens on it, `aapp issue close` requires the fix commit in it, and a plan blocked on the issue resumes once that commit is in the plan's parent branch.
