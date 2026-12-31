# AAPP Cheat Sheet

One page. For the full story see [README.md](README.md), [MANUAL.md](MANUAL.md), and [COOKBOOK.md](COOKBOOK.md).

AAPP keeps **planning, agent rules, and git hooks out of your source tree** — in separate
git worktrees — and stops an AI agent from editing files your plan never declared.

**Reading a form:** `aapp <noun> <action> <target> [ <keyword> <value> ]... [ <token> ]... "<text>" [ json ] [ quiet ]` · no brackets = required · `[ … ]` = optional · `( a | b )` = one of · `[ x [ x ]... ]` = zero or more · `x [ x ]...` = one or more ([How to read a command line](docs/reference/02-cli-commands-and-verbs.md#how-to-read-a-command-line)).

---

## ⚡ The Daily Working Loop (Run Anytime in Shell or Chat)

AAPP supports both conversational AI agent workflows and pure-human standalone terminal commands:

| Command | CLI? | Role & Purpose |
| :--- | :---: | :--- |
| `aapp status [ short \| plans ]` | **✅ Yes** | 4-pillar context recovery briefing (`short` for 1-line remote pulse; `plans` for the plan board and queue); unblocks a plan once its blocker's fix commit is in the plan's parent branch |
| `aapp status json` \| `aapp issue list [ <n> \| all \| queue ] json` | **✅ Yes** | The briefing, or the issue list, as one JSON document for scripts (P-94); fields in `docs/reference/08-output-json.md` |
| `aapp draft [slug]` | **✅ Yes** | Scaffold blueprint from template, stamp ID & date, write refine checklist to `.plans/pickup/scratch/` |
| `aapp draft <slug> issue <num>` | **✅ Yes** | Promote issue `#<num>`: Target Issue, Planned row and link in the draft commit |
| `aapp group draft <slug>` | **✅ Yes** | A group plan (`🧩 Group Plan`, with its `## 📋 Amendments Ledger`); its specification ends at `<!-- AAPP-GROUP-SPEC:END -->` |
| `aapp group add <gid> <pid> ( top \| last \| before <id> \| after <id> ) "<text>"` | **✅ Yes** | An existing plan joins the group at its place in `## 3. Members & Order`, the text its description; `group order <gid> <pid> <position>` moves it, `group remove <gid> <pid>` takes a member not started out |
| `aapp group <gid> [ verbose ]` / `next <gid>` / `check <gid>` / `spec <gid>` / `list [ all ]` | **✅ Yes** | The member pipeline (status by name, tails, progress), the next member, integrity findings, the specification a member reads at start and resume, the groups |
| `aapp amend request <pid> ( file <path> [ land-now ] \| heading "<h>" ) "<reason>"` | **✅ Yes** | The plan you work on asks for a file outside its Target Files, or (in a group) a correction of the group's text; the ledger follows `<pid>`: its group's (member and group id name one), else its own `### Amendments`; the request belongs to `<pid>`; one open request per file and requester |
| `aapp amend archived <pid> file <path> [ file <path> ]... "<reason>"` | **✅ Yes** | A small correction to an archived plan (`done/`, `release/*/plans/`): a `C<k>` line in that plan's own `### Amendments` and a line in the plans queue's `## 🔧 Corrections`; on an archived plan `approve`, `refuse`, `withdraw` and `status` act on its corrections (`1`, `C1`, `c1`); approved, it is made in a mini plan from the development branch and lands there with its own changelog line. A new module, design change or refactor is a new plan |
| `aapp amend approve <pid> <n> [ <n> ]... [ land-now ]` / `refuse <pid> <n> "<reason>"` | **✅ Yes** | A person or managing agent decides (`73`, `R73`, `73..75`, `all`; `aapp.amendmentApprovalRequired` off: a file is approved when requested) |
| `aapp amend withdraw <pid> ( R<n> \| DEV-<n> \| C<n> ) "<reason>"` / `decision <pid> <n> "<reason>"` / `status <pid> [ json ]` | **✅ Yes** | The requester closes its own unused request (an approver, an archived requester's), or the plan withdraws its own deviation, the line kept; a bare number is refused; a decision applies an approved heading request to the group plan; status shows any plan's ledger |
| `aapp amend deviation <pid> [ file <path> ] "<reason>"` | **✅ Yes** | Logs when and why the plan departs from its own §2, always in its own `### Amendments` |
| `aapp commit request <n> "<msg>"` | **✅ Yes** | Approved request R<n>'s one commit of **code** (`aapp commit` commits code; `aapp plan commit` commits a plan file): in the requester's worktree it lands with the requester's `done`; approved `land-now`, in `.workspace/amend-P<ledger>-R<n>` it lands on the ledger plan's branch at once and closes R<n>; a correction C<k>, in `.workspace/amend-P<n>-C<k>`, lands on the development branch. After a `pre-done` veto, `aapp commit amend` in the mini plan folds the fix in and lands again |
| `aapp plan commit <id> "<msg>"` | **✅ Yes** | Commit hand/agent edits to a blueprint file in `.plans/` (`plan(refine): …`). **Not for code**: use `aapp commit` for staged code in the code worktree |
| `aapp plan rename <id> <new-slug>` | **✅ Yes** | Rename a plan file; issue and road-map links follow |
| `aapp pickup commit "<msg>"` \| `aapp issue commit "<msg>"` | **✅ Yes** | Commit validated hand edits to `pickup.md`, or existing rows of `ISSUES.md` and `issues_road_map.md` (new rows: `aapp issue log`) |
| `aapp pickup [ list [ <n> \| all ] [ category <cat> ] [ older-than <N>d ] [ sort age ] [ search <text> ]... ]` \| `add [ file <path> ] "<title>" "<description>"` \| `add stdin` \| `edit <key> [ file <path> ] "<title>" "<description>"` \| `delete <key>` \| `draft <key> [ plan <slug> \| issue <sev> <type> ]` \| `categories` | **✅ Yes** | Manage the ideas in `.plans/pickup.md`, one commit each (`pickup(<command>): …`); `<key>` an exact title or a `list` index; `draft` promotes an idea to a plan or an issue (`<sev>` and `<type>` exactly as `ISSUE_SEVERITIES` and `aapp.issueTypes` write them) |
| `aapp plan closes <id> ( add \| remove ) <num>` | **✅ Yes** | List a further issue the plan sorts (`Also Closes:`), or take it off; `aapp done` closes it with the plan's commit (P-86) |
| `aapp plan block <id> <num>` | **✅ Yes** | Block a plan on active issue `#<num>` (Status + `Blocked On:`) |
| `aapp plan unblock <id> <num>` | **✅ Yes** | Remove closed issue `#<num>` from a plan's `Blocked On:` by hand: for a fix that reached the plan's parent branch as another commit (squash, cherry-pick, rebase) |
| `aapp plan rebase <id> [ abort ]` | **✅ Yes** | Rebase a plan's worktree onto its parent branch; a conflict waits there: resolve and `git add` the files (markers left in them are refused), then run it again, or `abort` to undo the rebase |
| `aapp plan queue <id> [ top \| normal \| low \| before <id> \| remove ]` | **✅ Yes** | Order `.plans/plans_road_map.md` (a person's decision) |
| `aapp issue branch <num> <name>` | **✅ Yes** | Name the branch issue `#<num>`'s fix must land on (the development branch clears it) |
| `aapp tdd ( <id> \| <slug> )` | **✅ Yes** | Declare a plan's failure-first tests (§3 identifiers, §4 test files) before freeze |
| `aapp plan [ <id> ]` | **✅ Yes** | Educational planning switchboard; with a plan, its commands first (a query naming no plan and no plan word is refused, with the nearest word; anything after the plan is refused) |
| `aapp plan conflict-check <id> [ <id> ]...` | **✅ Yes** | Can these plans run at the same time? Folders and patterns count by what they can match; a group id counts as its members, so one group id is enough; fewer than two plans is refused; exit 1 on a collision |
| `aapp plan conflict-free [ <id> ]` | **✅ Yes** | No id: every pending plan against the plans in development; a plan id: every other plan against it; a group id: its members in waves for parallel agents |
| `aapp plan abort <id> [ keep-branch ] [ keep-review ] [ force ] [ force-cleanup ] [ confirm ] [ reason "<text>" ]` | **✅ Yes** | Abandon a plan: archived to `aborted/`, worktree and branch removed, its issue back to 🟡 `Incubated`; a group plan takes its open members and feature branch after a confirmation |
| `aapp plan status <id> [ tasks \| questions \| amendments \| review \| targets \| commits \| members \| all ] [ json ]` | **✅ Yes** | One plan, live or archived: a summary line per part (branch, commits, issues, tasks, questions, amendments, review, targets; a group's members), each naming its token; a token lists its part, `all` every part |
| `aapp plan list [ queue ] [ json ]` | **✅ Yes** | The plans in `current/` in lanes from the status registry, queued plans first; `queue`: the plans queue (`.plans/plans_road_map.md`) by level |
| `aapp review draft ( <id> \| <slug> )` | **✅ Yes** | Design review: write a plan's (or a topic's) RFC in `.plans/pickup/`, from the template; local, not committed (`/aapp-review`) |
| `aapp review flag <id> [ file <path> ] "<finding>"` | **✅ Yes** | Implementation review: sign a finding into the ⚡ or 🏁 plan's §7 (a finding takes a 🏁 plan back ⚡), from any checkout |
| `aapp review fix <id> F<n> "<task>"` / `fix done <id> F<n>` / `fix decline <id> F<n> "<reason>"` | **✅ Yes** | The implementer answers a finding from the plan's own checkout: a task in §8, ticked, or declined with a reason |
| `aapp review check <id>` | **✅ Yes** | Lists open findings and unticked fixes; exit 1 while any is open |
| `aapp freeze <id>` | **✅ Yes** | Lock blueprint blast radius & design into frozen backlog spec |
| `aapp start <id> [ worktree <path> [ branch <name> ] ]` | **✅ Yes** | Bind execution buffer & transition to ⚡ In Development (refused while a queued Plan Blocker names a Target File; a plan blocked only on closed issues is unblocked first; a plan already ⚡ is resumed: the buffer bound, a missing scratch file written, the plan untouched); with `aapp.planWorktrees on` (or `worktree`), in the plan's own branch and worktree, all or nothing |
| `aapp group refresh <gid>` | **✅ Yes** | In development: merge the sections other landings changed since their base lines into the group plan and close its refresh lines; a conflict waits in the plan until resolved, then `refresh` again |
| `aapp group landing <gid> ( feature \| parent )` | **✅ Yes** | Before freeze: where members start and land, the group's `* **Landing:**`; `feature` (default) its feature branch, `parent` the group's parent, no feature branch, each member landing there with its own `done` |
| `aapp group merge <gid>` | **✅ Yes** | Bring the parent into the group's feature branch, in `.workspace/P<n>`; a conflict waits there, and `merge` again commits it once resolved and staged (markers left are refused); members in development then rebase onto the feature branch |
| `aapp group start <gid> [ base <branch> ]` | **✅ Yes** | Cut the group's feature branch from its parent (a `parent` group cuts none); members then start from it; `aapp group done <gid>` gates and merges it into the parent, or writes a `parent` group's sections on the parent (`aapp start` and `aapp done` resolve a group by kind) |
| `aapp freeze-start <id> [ worktree <path> [ branch <name> ] ]` | **✅ Yes** | Atomically freeze blueprint and activate execution buffer (same pending-fix gate and plan worktree) |
| `aapp commit [ changelog "<text>" ] [ note "<text>" ] [ agent <A> vendor <V> model <M> ] "<msg>"` | **✅ Yes** | Commit staged code in the code worktree and record SHA into active plan; the message last (**not for plan edits**: use `aapp plan commit`). `amend [ msg "<msg>" ]` and `record ( <sha>… \| none )` repair the plan's `Commits:` |
| `aapp commit adopt <sha> [ <sha> ]... [ plan <id> ]` | **✅ Yes** | Check commits that skipped the kit's checks (`--no-verify`, a clean `cherry-pick` or `revert`) against the plan's Target Files and record them, also in the active plan's `Commits:`; with `plan <id>` the check and the record only, for any plan. The command a refused `aapp done` names |
| `aapp done <id> [ squash \| ff \| hook \| no-integrate ]` | **✅ Yes** | Archive an implemented plan, repair its issue links, and land a worktree plan in its Base's parent: by `aapp.integrate`, or the strategy named; under `manual` it asks in a terminal and errors without one (name a strategy, or `no-integrate`); on an archived plan it retries the landing |
| `aapp done <id> … [ target <branch> ] [ no-cleanup ] [ force-cleanup ] [ override-hotfix-cap ]` | **✅ Yes** | `target <branch>`: land a plan in no group elsewhere when its parent is gone (must contain `<branch>`); `no-integrate`: archive only (one landing word at most, and not with `target`) |
| `aapp release <version-or-bump> [ check ] [ yes ] [ push ] [ unverified ] [ no-archive ] [ no-changelog ]` | **✅ Yes** | Milestone release bundling, tag ledgers, changelog rollup & hook-based versioning; `json` last for the release document |
| `aapp issue hotfix [ plan ] [ file <path> [ file <path> ]... ] [ branch <name> ] [ note "<text>" ] "<symptom>"` | **✅ Yes** | Log a blocking bug, queue it, block the plan (one commit; >`aapp.maxEmergencyHotfixes` blocks for good); its fix lands on the plan's parent branch when every file is one of the plan's Target Files, otherwise where the team's `aapp-issue-branch` plugin says (or the development branch), or on `<name>` |
| `aapp issue fix ( <num> \| next-blocker ) [ file <path> [ file <path> ]... ] [ group <gid> ] [ force ] [ reason "<text>" ]` | **✅ Yes** | Temporary mini plan for one fix; files outside Location require one `reason` for them all; held to at most 3 files (`aapp.fixMaxFiles`) and 25 lines (`aapp.fixMaxLines`); collision notice on active plan overlap (`aapp.fixCollision`); made in `.workspace/fix-<num>`; `close` lands it as one commit (P-82) |
| `aapp issue fix <num> group <id>` | **✅ Yes** | A group-caused bug: the issue is retargeted to the group's landing branch (its feature branch, or its parent), the fix opens in `.workspace/fix-<num>` cut from it; `close` lands it there |
| `aapp active [ <id> \| swap \| clear ]` | **✅ Yes** | Inspect, swap, or clear active plan execution buffer |
| `aapp test [ <selector> [ <selector> ]... ] [ list ] [ strict ] [ bail ] [ jobs <n> ]` | **✅ Yes** | Run kit suites by area (`core`/`verb`), `<file>`, index `<n>`, or `<text>` substring (`list` shows indices); the modifiers come after the names; `json` gives the counts and failed tests |
| `aapp test verb [ <name> [ <name> ]... ]` | **✅ Yes** | Run contract-derived verb suites (`t/verb/<name>.t` or `t/verb/<name>/*.t`) plus `core` |
| `aapp test file <name> [ <name> ]...` | **✅ Yes** | Run the named test files only (a core file when named), never the whole core: a quick run of one test file |
| `aapp test … jobs <n>` | **✅ Yes** | Run up to `<n>` suites at once (`aapp.testMode` `parallel`/`linear`, `aapp.testWorkers`; default: CPU count rounded down to a multiple of 4) |
| `aapp note ( status \| stage … \| push [ <remote> ] \| pull [ <remote> ] )` | **✅ Yes** | Inspect, stage, push, or pull general and AI Git notes; `note stage ( msg "<msg>" \| msg-file <path> ) [ text "<text>" ] [ agent <A> vendor <V> model <M> ]` |
| `aapp issue queue <num> [ urgent \| low \| remove ]` | **✅ Yes** | A person clears an issue for work in a level of `## 📋 Queued` (Normal by default; another level moves it), or takes it off; `aapp issue fix` opens only queued issues and plan blockers (P-89) |
| `aapp issue list queue [ json ]` | **✅ Yes** | The work queue in the order of work: Plan Blockers (once per plan blocked), then Urgent, Normal, Low; uncapped |
| `aapp issue abort <num> [ keep-branch ] [ force ] [ force-cleanup ] [ confirm ] [ reason "<text>" ]` | **✅ Yes** | By state: an open fix ends (`force` only; the issue stays queued); without one, the issue is withdrawn (wrong, invalid, unwanted): archived as `aborted`, its plan goes through `plan abort`, plans it blocked resume |
| `aapp issue log <sev> <type> [ file <path> [ file <path> ]... ] [ branch <name> ] [ note "<text>" ] "<symptom>"` | **✅ Yes** | Log an issue: the id (the tracker's, or the kit's counter) and the row in `ISSUES.md`, one commit (no road-map line; queue with `aapp issue queue`); `<sev>` as the kit writes it (`High`), `<type>` one word of `aapp.issueTypes` as the list writes it (default `CORE`); `note` is kept outside Git |
| `aapp issue close <id> [ sha <sha> ] [ summary "<text>" ]` \| `list [ <n> \| all ] [ confirm ]` \| `list note <num>` | **✅ Yes** | Close an issue; list the open ones (syncing with a provider that lists); show one with its description and notes |
| `aapp issue note <num> "<text>"` | **✅ Yes** | Add a note to an issue (never committed) |
| `aapp companion ( add \| list \| status \| push \| remove ) …` | **✅ Yes** | Other repositories worked on with this one: an AAPP repository is hosted as a linked worktree, others as `checkout`, `worktree` or `clone`; a companion's own guard decides writes in it; `aapp status` shows companions and parents |

AI agent counterparts: `/aapp-status`, `/aapp-digest [idea]`, `/aapp-freeze [plan]`, `/aapp-start [plan]`, `/aapp-done [plan]`, `/aapp-pause [reason]`, `/aapp-release`, `/aapp-plan` (and `/plan`), `/aapp-tdd [plan]`.

Plans are `P-[num]`, issues are `#[num]`. `aapp freeze P-9`, `aapp freeze 9`, and `aapp freeze guard-path` all resolve to the same blueprint.

---

## 🔄 Team Sync & Emergency Controls

| Command | Role & Purpose |
| :--- | :--- |
| `aapp push [ <remote> ] [ builtin \| hook ]` | Push active worktrees (`.plans`, `.agents`, `.githooks`) to remote |
| `aapp pull [ <remote> ] [ builtin \| hook ]` | Pull remote updates for active worktrees with non-negotiable `--ff-only` |
| `aapp sync [ <remote> ] [ builtin \| hook ]` | Bi-directional sync: pull updates followed by push |
| `aapp offline ( mount \| unmount [ force ] \| on \| off \| status \| sync )` | The `.offline` worktree: issues and draft plans staged while a provider is unreachable (or skipped with `on`), under temporary ids; `sync` publishes them and gives them their real ids. Never pushed |
| `aapp pause hold [ shared ] [ reason "<text>" ]` | Emergency brake: quarantine in-flight changes into stashes across worktrees |
| `aapp pause status` | Show whether the project is paused, and the pause |
| `aapp pause resume` | Disengage brake, verify commit drift, and restore stashes by SHA |
| `aapp companion add <name> ( <path> [ worktree ] \| <url> ) [ track ] [ parent <parent-name> ]` | AAPP repository: hosted at `.workspace/companion/<name>` on `companion/<parent-name>`, cut from its development branch, kit linked. Others: checkout, worktree or clone. `track`: names in `.agents/PROJECT.MD` |
| `aapp companion status [ <name> ]` | Offline telemetry: active branch, dirty count, ahead/behind vs upstream (hosted: vs its development branch), last fetch |
| `aapp companion push <name>` | Bounded push: delegates to companion's upstream tracking branch (refuses dirty) |
| `aapp companion remove <name> [ force ]` | Unlinks checkout, or cleans worktree/clone (guards uncommitted files and unpushed commits, hosted: commits not landed, unless force) |
| `aapp companion list` | List all registered companion repositories, modes, and paths |

---

## 🛠️ Setup & Maintenance

| Command | Role & Purpose |
| :--- | :--- |
| `aapp init` | Initialize or update AAPP worktrees; seeds and syncs `.plans/adoption.md` checklist |
| `aapp install` | Install AAPP globally into `~/.local/bin` and configure PATH |
| `sudo ./aapp install` | Install for the whole machine: `/usr/local`, owned by the user `aapp`; log `/var/log/aapp/kit.log` |
| `aapp upgrade` | Upgrade global AAPP binaries & templates from upstream |
| `sudo /usr/local/bin/aapp upgrade` | Upgrade the machine's kit |
| `aapp develop` | Link local development clone globally via symlinks (not beside a machine install) |
| `aapp uninstall` | Remove global AAPP binaries and shared directories |
| `sudo /usr/local/bin/aapp uninstall` | Remove the machine's kit; its log and the user `aapp` stay |
| `aapp install system`, `upgrade system`, `uninstall system` | The same as root without `sudo` (container, CI) |
| `aapp config set <key> <value> [ system \| user \| project ] [ repo <path> \| all ]` | Set a setting where it belongs, its value checked; one that only root may write: prints the `sudo` line |
| `aapp config add <key> <value> …` / `aapp config unset <key> …` | One more value of a key that takes several / take a setting out |
| `aapp config get <key>` / `aapp config list [ all ]` | A setting, where it comes from and values that are not read / the settings that are set, with `all` the defaults too |
| `aapp version` | Show installed AAPP version (`-v`, `--version`) |
| `aapp help` | Show the notation legend and the grouped command catalog (`-h`, `--help`) |
| `aapp help <verb>` | Print each of that verb's forms and its arguments, wrapped, from its installed contract |
| `aapp help <verb> full` | Print the verb's whole contract (arguments, refusals, effects, tests) |

`aapp init` is idempotent — re-run it after any template change to propagate engines into `.githooks/` and `.agents/`. It never overwrites your own content and updates `.plans/adoption.md` verification ticks.

---

## 🪝 Extensibility Catalog: Lifecycle Hooks & Action Plugins

Centralizes hook triggers and plugin contracts structured around execution timing:

| Timing Tier | Prefix | Role & Semantics | Canonical Events |
| :--- | :---: | :--- | :--- |
| **Pre-Mutation Gates** | `pre-*` | **Gating**: Runs *before* disk mutation or Git commit. Exit code `0` = pass; non-zero = **hard abort** with zero state change. | `pre-freeze`, `pre-start`, `pre-done`, `pre-refine`, `pre-sync` |
| **Action Delegates** | `on-*` | **Delegating**: Executes or replaces the core operation (e.g. custom transport). | `on-start`, `on-freeze`, `on-done`, `on-refine`, `on-sync`, `on-integrate`, `on-release`, `on-pickup` |
| **Post-Mutation Observers** | `post-*` | **Observing**: Runs *after* state is securely recorded. Broadcasts telemetry or triggers downstream sync. | `post-freeze`, `post-start`, `post-done`, `post-abort`, `post-refine`, `post-sync`, `post-pause`, `post-resume` |

**`aapp` in a git hook of a `.plans` commit:** use `post-commit`; it borrows the committing command's lock and commits at once. Never commit from `pre-commit`: git then refuses the outer commit ([Lent Locks](docs/reference/04-plugin-and-hook-engine.md#3-lent-locks-p-180)).

### Extension Management Commands

| Command | Role & Purpose |
| :--- | :--- |
| `aapp hooks list` | The hooks registered on this machine, each script checked against its SHA-256 |
| `aapp hooks events` | The lifecycle events catalog: gates, delegates, observers |
| `aapp hooks test <event> [ <plan-id> ]` | Dry run of an event's handlers: `"dry_run": true` in the payload, `AAPP_DRY_RUN=1` in the environment; a handler that ignores it acts for real |
| `aapp hooks add <path> event <e> [ timeout <s> ] [ mode gate\|notify \| local ]` | Register a script, or again after a change: commits its line in `.agents/hooks/registry.tsv`, then writes this machine's registry; `local`: for yourself, on this machine only. Machine install: with `sudo` |
| `aapp hooks add` | Register the team's hooks this machine lacks or has otherwise (new clone, CI, after a pull) |
| `aapp hooks remove <path> event <e>` | Take a hook out of both registries |
| Test gate | `examples/hooks/test-gate.sh.sample` on `pre-done`: `done` refuses unless `TEST_CMD` passes; with `DOCS_PATHS` set, a plan that changed only those files runs `DOCS_TEST_CMD` instead |
| `aapp plugins list` | List kit-reserved plugins (`lib/plugins.tsv`, installed or not), then your own from `.agents/skills/` |

Action plugin entrypoints reside at `.agents/skills/{name}/run` (extension-agnostic executable: binary, `.sh`, `.py`). Kit-reserved names live in the shipped registry `lib/plugins.tsv` (never edit it; avoid the `aapp-` prefix for your own). Standard providers: `aapp-planid`, `aapp-issue-tracker` (JSON envelope on stdin, one JSON object on stdout).

---

## 🤖 Attribution & Metadata (AI Switchboard)

Attribution mode is the setting `aapp.aiAttribution`:

| Command | Mode / Role | Purpose & Behavior |
| :--- | :--- | :--- |
| `aapp ai lax` | Lax attribution | Switch to lax attribution (validates trailers if present; human commits pass freely) |
| `aapp ai strict` | Strict attribution | Switch to strict attribution (enforces valid trailers on every commit) |
| `aapp ai notes [ on \| off ]` | Local-first attribution | Alone, switch to local-first git notes mode (`refs/notes/commits`) — pristine commit messages; `on` / `off` toggle parallel AI Git Notes beside any mode |
| `aapp ai none` | Pure human | Disable AI attribution (pure human authoring) |
| `aapp ai credits` | Contributors block | Generate or update alphabetical `AI Contributors` block in `README.md` |
| `aapp ai status` | Status inspection | Display current AI attribution mode and pending notes |

---

## ⚙️ Settings (`aapp config`)

Every setting, with its default and every value it accepts, is in the [Configuration Reference](docs/reference/03-configuration-matrix.md); where it may stand and which value counts, in the [Configuration Hierarchy](docs/reference/15-configuration-hierarchy.md). By group:

| Group | Keys |
| :--- | :--- |
| [Attribution & Notes](docs/reference/03-configuration-matrix.md#attribution--notes) | `aiAttribution`, `aiNotes`, `aiNotesGuard`, `aiAlias`, `aiAgent`/`aiVendor`/`aiModel` (per worktree), `aiCredits`, `notesRemote`, `noteTTL` |
| [Commits & Changelog](docs/reference/03-configuration-matrix.md#commits--changelog) | `commitMode`, `changelogMode`, `subjectMaxLen`, `commitLineMaxLen`, `bodyMaxLen`, `maxBodyLines`, `changelogMaxLen`, `docs` |
| [Plans & Worktrees](docs/reference/03-configuration-matrix.md#plans--worktrees) | `planWorktrees`, `planBranch`, `planWorktreePath`, `planSession`, `planId`, `planState.<slug>`, `pickupTitleMax` |
| [Groups & Amendments](docs/reference/03-configuration-matrix.md#groups--amendments) | `amendmentApprovalRequired` |
| [Issues & Fixes](docs/reference/03-configuration-matrix.md#issues--fixes) | `issueId`, `issueFixWait`, `fixMaxFiles`, `fixMaxLines`, `fixCollision`, `issueAutoClose`, `maxEmergencyHotfixes`, `issueArchiveMax`, `issueSyncWindow`, `issueCacheMax` |
| [Integration](docs/reference/03-configuration-matrix.md#integration) | `integrate`, `integrateCleanup`, `lockWait`, `autoRebase`, `quarantineIgnored` |
| [Branches, Remote & Sync](docs/reference/03-configuration-matrix.md#branches-remote--sync) | `devBranch`, `protectedBranches`, `protectStable`, `remote`, `syncWorktrees`, `syncStrategy`, `pullStrategy` |
| [Write Guard](docs/reference/03-configuration-matrix.md#write-guard) | `allowPath` |
| [Hooks & Plugins](docs/reference/03-configuration-matrix.md#hooks--plugins) | `allowLocalHooks`, `pluginTimeout` |
| [Offline](docs/reference/03-configuration-matrix.md#offline) | `offlineEnabled`, `offlineOnly`, `offlineIdOffset` |
| [Status & Output](docs/reference/03-configuration-matrix.md#status--output) | `statusOutputWidth`, `statusItemsMax`, `statusTextMax`, `jsonLocalPath` |
| [Release & Templates](docs/reference/03-configuration-matrix.md#release--templates) | `tagPrefix`, `initialVersion`, `releaseBranch`, `testCommand` |
| [Companion](docs/reference/03-configuration-matrix.md#companion) | `companion.<name>.path`, `companion.<name>.mode`, `companion.<name>.root`, `companionParent.<name>.path` (written by `aapp companion`) |
| [Logging](docs/reference/03-configuration-matrix.md#logging) | `logFile` |

Set one with `aapp config set planWorktrees on`. **Guarded** keys count, with a machine install, from the system's `main.conf` only: `governance`, `governanceHandler`, `governanceTimeout`, `amendmentApprovalRequired`, `issueAutoClose`, `integrate`, `testCommand`, `planSession`, `allowLocalHooks`, `protectStable`, `protectedBranches`, `devBranch`, `requireGpgSigning`, `fixMaxFiles`, `fixMaxLines`, `maxEmergencyHotfixes`, `allowPath`, `logFile`.

---

## 📂 Where things live

Four worktrees, none of them on your code branch:

```
.plans/     plans branch      blueprints, issues, pickup     ← your planning brain
.agents/    agents branch     AGENTS.md, skills              ← agent behaviour rules
.githooks/  githooks branch   the enforcement engines        ← never edit by hand
.claude/    (gitignored)      bridge to Claude Code          ← generated by aapp init
```

Four pillars — what `aapp status` reads:

| Pillar | File | Holds |
| :--- | :--- | :--- |
| Shipped | `CHANGELOG.md` | what already landed |
| Issues | `.plans/ISSUES.md` | open defects (resolved ones move to the archive) |
| Plans | `.plans/plans_road_map.md` & `.plans/current/` | queued plans and active blueprints |
| Pickup | `.plans/pickup.md` | raw ideas, unprocessed; `.plans/pickup/` beside it holds private material and never leaves the machine |

---

## 🚦 Plan status — these six words only

```
🟣 Under Review  →  📝 Refining  →  🔷 Frozen  →  ⚡ In Development  →  🏁 Implemented      🟥 BLOCKED
```

`🟥 BLOCKED` withdraws all commit rights for that plan.

---

## 🛑 "My write was refused"

Two layers enforce the Blast Radius:
- **Write-time** — refuses the edit before it happens (agent file-writing tools)
- **Commit-time** — refuses the commit (`git commit`)

**The one rule that matters: do not route around a refusal.** Not with a heredoc, not with
`sed`, not by disabling the hook. A refusal means the file is outside the plan you were given.

Do this instead:
1. The file *should* be in scope → add it to `### 📂 Target Files` in the plan, then retry.
2. The file *shouldn't* be in scope → you've found a real boundary. Stop and ask.
3. It's an unrelated bug you hit mid-plan → log it in `.plans/ISSUES.md` and carry on.

---

## 💡 Things newcomers trip on

- **Freezing is what grants write access.** A blueprint sitting in the Incubator is a
  document, not a permit.
- **Never edit `.githooks/` or `.agents/skills/aapp-*` directly.** They're regenerated.
  Edit `templates/` and run `aapp init`.
- **`/aapp-digest` takes one idea, not the whole pickup file.** It's a queue you draw from
  deliberately, not a batch to process.
- **Cloned repos without `aapp` are in Inspection-Only mode.** If `git commit` warns of
  INSPECTION-ONLY mode, install AAPP globally (`aapp install`) to unlock commits.
