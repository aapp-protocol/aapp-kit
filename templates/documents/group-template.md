# 🧩 Group Plan P-XX: [Group Name]
* **Created:** [YYYY-MM-DD]
* **Last Refined:** [YYYY-MM-DD]
* **Plan ID:** P-XX
* **Changelog:** Added: [Group Name]
* **Commit Mode:** atomic
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Landing:** feature
* **Members:** none
* **Commits:** none
<!-- AAPP-PROTOCOL v0.9.0 -->

*A group plan writes no code. `aapp group start P-XX [ base <branch> ]` cuts `feature/<slug>` from the parent branch; a member is planned with `aapp draft <slug>`, placed with `aapp group add P-XX <pid> <position> "<text>"` and starts from the feature branch. `aapp group done P-XX` refuses while a member is open, applies the sections below, runs the pre-done gate on the feature branch and merges it into the parent. With `aapp group landing P-XX parent` (before freeze) no feature branch is cut: members start from the parent and land there one by one.*

> **Read this plan's specification before starting or resuming any member:** everything above the specification's end line (after `## Architecture & Codemap`), or `aapp group spec P-XX`. §1 says why the group exists and how its success is measured; §2 holds the decisions every member keeps; `## Architecture & Codemap` is the target architecture. A member's own plan is read against them.

---

## 1. Goal
*What the group delivers as a whole, and the merge criterion (by default: every member archived and the pre-done gate green on the feature branch).*

## 2. Shared Decisions
*Decisions every member follows: interfaces, naming, data formats, order constraints.*

## 3. Members & Order
*Which members can run in parallel and which wait for others. Each member is one numbered line (its order, `**P-<id>**`, its file in backticks in brackets, then `: ` and its text), written with the `* **Members:**` line by `aapp group add`, `order` and `remove`. What development finds outside a member's Target Files goes through the group's `## 📋 Amendments Ledger` (`aapp amend <action> <member-id> …`). The last member carries the group's clean-up: the leftovers its members could not finish (each logged as a deviation); a large group ends with a dedicated clean-up member. Work that can run only after the group lands goes to a plan outside the group, run right after its `done`.*

## Architecture & Codemap
*Every changed section of `ARCHITECTURE.md` and `.agents/CODEMAP.md`, written out whole in a ```` fence, under the exact heading it has (or will have) in the file. Members do not edit these files; read the sections here as the target architecture. At the group's `done` a section replaces the file's section with the same heading, or is added at the end. `aapp plan commit` records a base line above each fence: `done` refuses a section the file changed meanwhile, and `aapp group refresh <gid>` takes the change in while the group is in development. Write `No changes.` under a file that keeps its content.*

### ARCHITECTURE.md
No changes.

### .agents/CODEMAP.md
No changes.

### Remove
*Sections the group deletes, one line each: `` - `ARCHITECTURE.md` · § ## <heading> ``. `done` deletes the section with its subsections. A rename is the old heading here → the new section under its file. Leave the list empty when nothing goes.*

<!-- AAPP-GROUP-SPEC:END -->

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `ARCHITECTURE.md` -> Sections from `## Architecture & Codemap`, applied at the group's `done`.
- [ ] `.agents/CODEMAP.md` -> Sections from `## Architecture & Codemap`, applied after the merge.

### 🛑 Out of Bounds (Do Not Touch)

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. Write `*(None — design is fully specified)*` only when the group has no open questions at draft time.*
*Do NOT invent already-decided questions or answer questions yourself.*
*Once the developer answers a question, do NOT delete it — check it off and record the decision taken (`* [x] **Question N:** ... — **Decision:** <decision taken>`) so the decision trail stays in the plan.*
* [ ] **Question 1:** [Describe genuine ambiguity or fork in the road requiring human decision]

---

## 📋 Amendments Ledger

### Scope Requests

### Decisions

---

## 📦 6. Change Log & Refinement History
* **[YYYY-MM-DD]:** Group drafted.
