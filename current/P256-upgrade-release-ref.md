# 🗺️ Plan P-256: Upgrade Release Ref
* **Created:** 2026-12-27
* **Last Refined:** 2026-12-30
* **Target Issue:** #49
* **Plan ID:** P-256
* **Changelog:** Fixed: `aapp upgrade [ <tag> ]` downloads a release, the latest without a tag, and checks its SHA-256; it no longer clones the default branch, and goes to an older kit only when asked by name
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

**Goal:**
- `upgrade` installs a release: the latest, or the one named by its tag. It downloads one archive and checks its SHA-256.
- A machine that only runs the kit needs no repository of it, for the first install too.
- A release carries its archive and the checksum as files of its own: GitHub publishes no checksum for the source archive it builds, and its `tarball` link gives the default branch, not the latest release.

**Needs P-263** (who fetches and copies, the swap of a system kit): it starts after that plan is done. This plan decides what is fetched, P-263 how it gets in.

---

## 2. Technical Blueprint
### 2.1 What a release holds
| File | Content |
| :--- | :--- |
| `aapp-kit-<version>.tar.gz` | one folder `aapp-kit-<version>/` with what an install needs: `aapp`, `lib/`, `templates/`, `examples/`, `docs/`, `LICENSE`, `README.md` and the kit's three guides; no tests, no history |
| `SHA256SUMS` | one line: the archive's SHA-256 and its name, as `sha256sum -c` reads it |

- `scripts/kit-release-archive.sh <tag> <folder>` makes both from the tag with `git archive`. It refuses when the `aapp` of the tag has another version.
- The developer runs it, and attaches both files to the release while it is a draft; then it is published. So the latest release is never without its files.
- `SHA256SUMS` has the same name in every release: `releases/latest/download/SHA256SUMS` is the link that tells whether there is a newer one. Drafts and pre-releases are never the latest.

### 2.2 `aapp upgrade [ <tag> ]`
- **The address** is `AAPP_UPSTREAM_URL`, else the public repository, an ending `.git` left off:
    - without a tag: `<address>/releases/latest/download/SHA256SUMS`; the archive's name in it gives the version
    - with a tag: `<address>/releases/download/<tag>/SHA256SUMS`
    - then the archive, from `<address>/releases/download/<tag>/`
- An address is `https://`, or a folder with the same layout: a mirror, or a machine without a network.

| | The release | `aapp upgrade` |
| :--- | :--- | :--- |
| no tag given | newer than the installed kit | installs it |
| no tag given | the same version, or older | says that nothing newer is released, changes nothing, succeeds |
| a tag given | newer, the same or older | installs it; an older one is named as such |
| either | not there | refuses, naming the address and the tag |

- **Checked before anything is unpacked:** the archive's SHA-256 against `SHA256SUMS`. When it differs, or the file does not have its one line, the upgrade refuses and the installed kit stays as it was.
- After unpacking: one folder of the expected name, holding a kit whose version, read as text, is the release's.
- The first line names both versions and the release's page. The `json` document gets `tag` and `sha256` beside `url` and `kit_version`.

### 2.3 The downloader (`AAPP::Download`)
- A module of its own with one exported function; it knows nothing of the installer, the installed kit or root:
    ```perl
    my ( $rc, $release ) = release_fetch( $address, $dir, { tag => 'v1.2.0', newer_than => '1.1.0' } );
    ```
    - `$release` is `{ tag, version, sha256, page, archive }`, `archive` being the path of the tarball in `$dir`; or the message, when it fails.
    - The tarball is handed out only when its SHA-256 is the one in `SHA256SUMS`; else it is deleted and the call fails.
    - Without `tag` it is the latest release. With `newer_than`, a release that is not newer is answered without `archive`: only `SHA256SUMS` was read.
- The caller goes on from there: `upgrade` unpacks the tarball and hands the folder to the installer, where the clone's folder went in.
- The first that is there of `curl`, `wget`, `fetch` (FreeBSD), and Perl's `HTTP::Tiny` where it can speak `https`: Perl's core has no TLS of its own. Without any it refuses, naming them.
- Certificates are always checked, a redirect stays on `https`, and there is a time limit. Programs are started with a list of arguments, never through a shell.
- `upgrade` unpacks with `tar` into a new empty temporary folder, which is removed afterwards.
- `git` has no part in `upgrade`.

### 2.4 With a system kit (P-263)
- Asking, downloading, checking and unpacking are done by the user who fetches, never by root; the first of them comes before anything is created, so without a newer release no folder is made.
- A named release that knows no system install is refused.

### 2.5 The first install
- The documents show it without `git`: download the two files, `sha256sum -c`, unpack, `./aapp-kit-<version>/aapp install`. A clone stays the way for those who work on the kit.

### 2.6 What the checksum does not stop
- It lies beside the archive: it finds a damaged, cut or exchanged download, not a release made by someone who has taken over the repository. That needs a signature, which the releases do not have.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`: `upgrade` clones nothing; `AAPP_UPSTREAM_URL` names an address with releases, not a git repository. The release `v0.9.0` holds no files, so the first release made this way is the first one `upgrade` finds.
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: The release
- [ ] Task 1.1: `scripts/kit-release-archive.sh`. Tests: `test_release_archive`, `test_install_from_archive`.
- [ ] Task 1.2: How a release is made is written down: the script, the draft with both files, publishing.

### Phase 2: The upgrade
- [ ] Task 2.1: `AAPP::Download` with `release_fetch`. Tests: `test_release_fetch`, `test_download_programs`, `test_download_checks_sha256`.
- [ ] Task 2.2: `upgrade` with and without a tag. Tests: `test_upgrade_takes_latest_release`, `test_upgrade_never_goes_back`, `test_upgrade_named_release`, `test_upgrade_refusals`.
- [ ] Task 2.3: With a system kit. Test: `test_system_upgrade_release`.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Update the documents in Target Files.
- [ ] Task 3.2: The full suite passes (`aapp test`).
- [ ] Task 3.3: The developer attaches both files to a pre-release; `upgrade <tag>` installs it over the network.
- [ ] Task 3.4: Log every finding outside the Target Files as an issue (`aapp issue log`).

### Required Tests
*The upstream is a folder with releases; no test reaches the network. The download programs are stand-ins that record their arguments.*
- `t/core/kit_release_hook.t::test_release_archive` (new): one folder with the listed content and nothing else; `SHA256SUMS` fits; a tag whose `aapp` has another version refuses.
- `t/core/kit_release_hook.t::test_install_from_archive` (new): the unpacked archive installs and runs without a repository.
- `t/core/download.t::test_release_fetch` (new): the latest and a named release give the tarball's path and its SHA-256; with `newer_than` the same and an older one give no `archive`, and only `SHA256SUMS` was asked for; an unknown tag fails with a message.
- `t/core/download.t::test_download_programs` (new): each program in turn, its arguments, a failing one, none at all; an address that is neither `https://` nor a folder refuses.
- `t/core/download.t::test_download_checks_sha256` (new): a changed archive, a missing, an empty and a two-line `SHA256SUMS` fail, and no tarball is left in the folder.
- `t/core/install.t::test_upgrade_takes_latest_release` (new): the kit is the release's; the page, the tag and the SHA-256 are in the output or the document; `git` is not called.
- `t/core/install.t::test_upgrade_never_goes_back` (new): without a tag the same and an older release change nothing and succeed; `v0.10.0` is newer than `v0.9.1`.
- `t/core/install.t::test_upgrade_named_release` (new): the same version repairs a kit with a missing file; an older one is installed and named as such.
- `t/core/install.t::test_upgrade_refusals` (new): no release, a release without files, an unknown tag, a word that is no tag, a kit whose version is not the release's; the installed kit is as it was.
- `t/core/install.t::test_system_upgrade_release` (new): root downloads nothing; without a newer release no folder is made; a release without system install is refused.
- `t/core/install.t::test_update_alias_runs_upgrade` (changed): `update` still runs `upgrade`.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `lib/AAPP/Download.pm` -> `release_fetch`: the tarball of a release and its SHA-256.
- [ ] `NEW FILE` -> `t/core/download.t` -> its tests.
- [ ] `NEW FILE` -> `lib/docs/core/download.md` -> its contract.
- [ ] `NEW FILE` -> `scripts/kit-release-archive.sh` -> the two files of a release.
- [ ] `lib/AAPP/Runner/Upgrade.pm` -> the release, the comparison, the messages.
- [ ] `lib/AAPP/Paths.pm` -> the comparison of release tags, callable from outside.
- [ ] `lib/AAPP/Constants.pm` -> the time limit of a download.
- [ ] `lib/AAPP/SystemInstall.pm` -> asks before it creates the folder (P-263 creates the file).
- [ ] `t/core/install.t` -> tests above.
- [ ] `t/core/kit_release_hook.t` -> tests above.
- [ ] `lib/docs/core/install.md` -> test contract.
- [ ] `lib/docs/core/kit_release_hook.md` -> test contract.
- [ ] `lib/docs/core/system_install.md` -> when nothing newer is released (P-263 creates the file).
- [ ] `lib/verbs.tsv` -> what `upgrade` does.
- [ ] `README.md` -> the first install from a release.
- [ ] `CONTRIBUTING.md` -> how a release is made.
- [ ] `CHEATSHEET.md` -> `aapp upgrade [ <tag> ]`.
- [ ] `ARCHITECTURE.md` -> `AAPP::Download`; how a release is made.
- [ ] `.agents/CODEMAP.md` -> `AAPP::Download`.
- [ ] `docs/concepts/04-security-and-threat-model.md` -> what the checksum stops and what not.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `upgrade`.
- [ ] `docs/reference/03-configuration-matrix.md` -> `AAPP_UPSTREAM_URL`: the layout of a mirror.
- [ ] `docs/reference/08-output-json.md` -> `tag` and `sha256` in the document of `upgrade`.
- [ ] `docs/reference/19-platform-verification.md` -> the download program on each system.
- [ ] `docs/recipes/getting-started/adopt-existing-repo.md` -> installing from a release, upgrading.
- [ ] `docs/recipes/integrations/github-actions-ci.md` -> installing from a release.

Shares files with P-263, P-264, P-265 and P-268: not in development at the same time.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Release.pm` -> how a release is made stays as it is.

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
* [x] **Question 1 (Naming a release):** should `aapp upgrade <tag>` install one release by name, the same version or an older one too? — **Decision:** yes; without a tag it gets the latest.
* [x] **Question 2 (How it is fetched):** by `git`, or by download? — **Decision:** by download from the release's address, checked by SHA-256; a server needs the last stable version, not the repository.

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-12-30:** The downloader is a module with one function, apart from the installer.
* **2026-12-30:** Questions 1 and 2 decided: a release can be named; it is downloaded and checked by SHA-256. The developer attaches the archive and `SHA256SUMS` to the release.
* **2026-12-30:** Designed: the latest release tag is fetched, never an older kit.
* **2026-12-27:** Plan initialized from `pickup.md`.
* **2026-12-27:** Refined blast radius and locked module boundaries.

