# 🧩 Group Plan P-173: Agent Lifecycle Checklists
* **Created:** 2026-11-19 | **Last Refined:** 2026-11-19
* **Plan ID:** P-173
* **Changelog:** Added: Agent Lifecycle Checklists
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Feature Branch:** none
* **Members:** P-152, P-174
* **Commits:** none
<!-- A group plan writes no code. `aapp start <group> [base <branch>]` cuts `feature/<slug>` from the parent
     branch; members are planned with `aapp draft <slug> group P-173` (or `aapp plan join <id> P-173`) and
     start from the feature branch. `aapp done <group>` refuses while a member is open, applies the sections
     below, runs the pre-done gate on the feature branch and merges it into the parent. -->

> **Read this whole plan before starting or resuming any member.** §1 says why the group exists and how its success is measured; §2 holds the decisions every member keeps; `## Architecture & Codemap` is the target architecture. A member's own plan is read against them.

---

## 1. Goal
*What the group delivers as a whole, and the merge criterion (by default: every member archived and the pre-done gate green on the feature branch).*

## 2. Shared Decisions
*Decisions every member follows: interfaces, naming, data formats, order constraints.*

## 3. Members & Order
*Which members can run in parallel and which wait for others. Membership itself is the `* **Members:**` line, written by the verbs. What development finds outside a member's Target Files goes through the group's `## 📋 Amendments Ledger` (`aapp plan amend group <id> …`).*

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
* [ ] **Question 1:** [Describe genuine ambiguity or fork in the road requiring human decision]

---

## 📋 Amendments Ledger

### Scope Requests

### Decisions

---

## 📦 6. Change Log & Refinement History
* **2026-11-19:** Group drafted.
