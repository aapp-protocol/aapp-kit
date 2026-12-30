# 🗺️ Plan P-256: Upgrade Release Ref
* **Created:** 2026-12-27
* **Last Refined:** 2026-12-30
* **Target Issue:** #49
* **Plan ID:** P-256
* **Changelog:** Fixed: `aapp upgrade` installs the latest release tag, not the default branch, and never replaces the kit by an older one
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
`aapp upgrade` clones the upstream's default branch. That is whatever lies there, not a release, and it can be older than the installed kit (#49).

**Goal:** `upgrade` installs a release. A release is a version tag; its page on GitHub is `<repository>/releases/tag/<tag>`.

**Needs P-263** (who fetches and copies, the swap of a system kit): it starts after that plan is done. This plan decides which version is fetched, P-263 how it gets in.

---

## 2. Technical Blueprint
### 2.1 Which version
- The upstream (`AAPP_UPSTREAM_URL`, else the public repository) is asked for its tags with `git ls-remote --tags --refs`; nothing is cloned for that.
- A release is a tag `v<major>.<minor>.<patch>`. Any other tag is left out, a pre-release (`v1.0.0-rc1`) too.
- The latest is the highest by version number, compared by the one sub `AAPP::Paths` has for release tags.

| The latest release | `aapp upgrade` |
| :--- | :--- |
| is newer than the installed kit | installs it |
| is the installed version, or older | says that nothing newer is released, changes nothing, succeeds |
| does not exist (no such tag) | refuses, naming the upstream |

- An unreachable upstream refuses, as today; it is not taken for one without releases.

### 2.2 Fetching it
- `git clone --depth 1 --branch <tag>`: exactly the tagged commit, from any git server, so a mirror works like GitHub.
- The version in the fetched kit, read as text, must be the tag's. Else it refuses: the next upgrade would find the same tag newer again.
- The first line names both versions and the link: the release page for a GitHub address, else the address and the tag.
- The `json` document gets `tag` beside `url` and `kit_version`.

### 2.3 With a system kit (P-263)
- The tags are asked for as the user who fetches, never as root, and before anything is created: without a newer release no folder is made.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`: the default branch is no longer a source.
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: The version
- [ ] Task 1.1: `AAPP::Git::Remote`: the tags of a remote address; `clone` of one tag. Test: `test_remote_tags_and_clone`.
- [ ] Task 1.2: The latest release and the comparison with the installed kit. Tests: `test_upgrade_takes_latest_release`, `test_upgrade_never_goes_back`, `test_upgrade_without_release`.
- [ ] Task 1.3: With a system kit: asked as the fetching user, before anything is created. Test: `test_system_upgrade_nothing_newer`.

### Phase 2: Verification & Documentation
- [ ] Task 2.1: Update the documents in Target Files.
- [ ] Task 2.2: The full suite passes (`aapp test`).
- [ ] Task 2.3: Log every finding outside the Target Files as an issue (`aapp issue log`).

### Required Tests
*The upstream is a local repository with tags; no test reaches the network.*
- `t/core/git/remote.t::test_remote_tags_and_clone` (new): the tags of an address, annotated and light ones each once; an address without tags gives none, an unreachable one fails; a clone of a tag holds the tagged commit, not the branch's tip.
- `t/core/install.t::test_upgrade_takes_latest_release` (new): `v0.10.0` wins over `v0.9.1`; a pre-release, another tag and the default branch's tip are not taken; the link and the tag are in the output and the document.
- `t/core/install.t::test_upgrade_never_goes_back` (new): the same and an older release change nothing and succeed.
- `t/core/install.t::test_upgrade_without_release` (new): no release tag, an unreachable upstream, and a kit whose version is not its tag's each refuse with their own message; the installed kit is as it was.
- `t/core/install.t::test_system_upgrade_nothing_newer` (new): no folder is made, and root runs no git.
- `t/core/install.t::test_update_alias_runs_upgrade` (changed): `update` still runs `upgrade`.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Runner/Upgrade.pm` -> the release, the comparison, the messages.
- [ ] `lib/AAPP/Git/Remote.pm` -> the tags of an address; `clone` of a tag.
- [ ] `lib/AAPP/Paths.pm` -> the comparison of release tags, callable from outside.
- [ ] `lib/AAPP/SystemInstall.pm` -> asks before it creates the folder (P-263 creates the file).
- [ ] `t/core/git/remote.t` -> test above.
- [ ] `t/core/install.t` -> tests above.
- [ ] `lib/docs/core/git.md` -> the two functions, test contract.
- [ ] `lib/docs/core/install.md` -> test contract.
- [ ] `lib/docs/core/system_install.md` -> when nothing newer is released (P-263 creates the file).
- [ ] `CHEATSHEET.md` -> `aapp upgrade`.
- [ ] `lib/verbs.tsv` -> what `upgrade` does.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `upgrade`.
- [ ] `docs/reference/03-configuration-matrix.md` -> `AAPP_UPSTREAM_URL`: its release tags count.
- [ ] `docs/reference/08-output-json.md` -> `tag` in the document of `upgrade`.
- [ ] `docs/recipes/getting-started/adopt-existing-repo.md` -> upgrading.

Shares files with P-263, P-264, P-265 and P-268: not in development at the same time.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Release.pm` -> how a release is made stays as it is.

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
* [ ] **Question 1 (Naming a release):** should `aapp upgrade <tag>` install one release by name? It would allow repairing a damaged kit of the same version, pinning CI to a version, and going back on purpose. Without it `upgrade` only ever goes to a newer release.

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-12-30:** Designed: the latest release tag is fetched, never an older kit.
* **2026-12-27:** Plan initialized from `pickup.md`.
* **2026-12-27:** Refined blast radius and locked module boundaries.

