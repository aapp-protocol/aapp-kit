# note status | note stage ( msg "<msg>" | msg-file <path> ) [ text "<text>" ] [ agent <A> vendor <V> model <M> ] | note push [ <remote> ] | note pull [ <remote> ]

## Ingress
- `note status` (no arguments): the notes remote, merge strategies, rewrite settings, audit guard findings, and the staged note buffers
- `note stage ( msg "<msg>" | msg-file <path> ) [ text "<text>" ] [ agent <A> vendor <V> model <M> ]`: stages a note buffer in `.git/aapp_pending_note.<sha256>`, keyed by the planned commit message
    - `msg "<msg>"` or `msg-file <path>` (one of them): the planned commit message, or the file holding it
    - `text "<text>"` (optional): the note's text; without it the note is the identity alone, or the text read from a piped STDIN
    - `agent <A> vendor <V> model <M>` (together or not at all): the AI identity; the note goes to `refs/notes/ai`, else to `refs/notes/commits`
- `note push [ <remote> ]`: pushes the local notes refs (`refs/notes/commits`, `refs/notes/ai`) to the remote, never forced
- `note pull [ <remote> ]`: fetches the remote's notes into `refs/notes/remote/<remote>/*` and merges them into the local refs (union by default); only the notes refs the remote holds are fetched, and a remote with none says so
- `<remote>` (target, optional): one of the repository's remotes, refused when unknown before any fetch or push; without it, `aapp.notesRemote`
- `aapp note` alone answers `aapp note <word>: <its words>; see 'aapp help note'` and changes nothing; an unknown word is refused, naming the words
- `json` and `quiet` are read from the end; any other argument refuses the command before any write
- configuration keys read:
    - `aapp.notesRemote`: the remote of push and pull (unset = local-first)
    - `aapp.aiNotesGuard`: guard enforcement mode (`warn` or `enforce`)
    - `notes.mergeStrategy`, `notes.ai.mergeStrategy`, `notes.commits.mergeStrategy`: merge strategies
    - `notes.rewriteRef`, `notes.rewriteMode`: rewrite handling on amend/rebase

## Preconditions
- Inside a Git worktree of a Git repository
- For `stage`: the planned commit message, by `msg "<msg>"` or `msg-file <path>`
- For `push` and `pull`: a remote named or configured in `aapp.notesRemote`

## Failure modes
- an argument the command's spec does not name (a bare text after `stage`, any argument after `status`) -> exit 1, the argument named, ending `see 'aapp help note'`
- `stage` without `msg` or `msg-file` -> exit 1, `A planned commit message is required to key the staged note buffer`; both given -> exit 1, `msg and msg-file are one choice`
- `stage` with only part of the identity -> exit 1, `agent, vendor and model come together`
- `push` or `pull` naming an unknown remote -> exit 1, `<remote> '<name>' is not accepted`, before any fetch or push
- `push` or `pull` with no remote named or configured -> exit 1, `No notes remote configured`
- `pull` meeting a merge conflict under the `manual` strategy -> exit 1, `Merge conflict in <ref>`, naming `git notes merge --commit` / `--abort`
- `status` with lossy settings under `aapp.aiNotesGuard=enforce` -> exit 1, `Audit Guard: ENFORCE Violation`

## Effects (happy path)
- setup, by every note command and after a note is attached:
    - each kit notes ref that exists joins `notes.rewriteRef` (a listed ref that does not exist makes git warn on every amend and rebase)
    - `notes.displayRef` contains `refs/notes/ai`
    - `notes.ai.mergeStrategy` is `union` when unset
- `status`: the status block as text. Result: `remote`, `guard`, `merge_strategies` (`commits`, `ai`), `rewrite_refs`, `rewrite_mode`, `findings`, `pending` (each `hash`, `kind`)
- `stage`: writes `.git/aapp_pending_note.<hash>`, the identity as `AI-Agent:`, `AI-Vendor:`, `AI-Model:` lines before the text. Result: `msg_sha`, `ref`, `buffer`
- `push`: a non-forced push of the local notes refs. Result: `remote`, `refs` (the refs pushed)
- `pull`: the notes refs the remote holds, asked first, fetched and merged into the local refs without data loss; a remote with none ends `'<remote>' holds no notes.`. Result: `remote`, `refs` (the refs merged)
- `post-note-<word>` hooks (observers) after the change; events `note.<word>`

## Exit
- 0 on success
- 1 on a refusal, a missing remote, a merge conflict or a guard enforce violation

## Tests
Run: `aapp test verb note`

- `t/verb/note.t::test_note_status_runs_cleanly` -> note status exits 0 and prints status block
- `t/verb/note.t::test_note_stage_requires_message` -> staging without planned commit message exits 1 with diagnostic
- `t/verb/note.t::test_note_bare_advisory` -> `aapp note` alone answers the advisory, which names `stage`, and exits 0
- `t/verb/note.t::test_stage_text_keyword` -> `stage msg <m> text "<t>"` stages the text; a bare text is refused; `stage msg <m>` with the three identity keywords and no `text` passes; `agent` without `vendor` and `model` is refused
- `t/verb/note.t::test_note_stage_creates_buffer` -> staging with message creates hash-keyed buffer file
- `t/verb/note.t::test_note_stage_ai_routes_to_ai_ref` -> staging with agent token formats AI headers
- `t/verb/note.t::test_note_push_refuses_without_remote` -> push without remote exits 1
- `t/verb/note.t::test_note_pull_refuses_without_remote` -> pull without remote exits 1
- `t/verb/note.t::test_note_push_remote` -> `note push origin` pushes the notes refs there; an unknown remote is refused before any push
- `t/verb/note.t::test_note_pull_unknown_remote_refused` -> `note pull nosuch` is refused before any fetch
- `t/verb/note.t::test_note_pull_remote_with_one_ref` -> a remote holding only `refs/notes/commits` is pulled without a warning and the note comes back; a remote with no notes exits 0, saying `'<remote>' holds no notes.`, not that notes were pulled
