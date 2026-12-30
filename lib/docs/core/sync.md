# sync

## Forms
- `push [ <remote> ] [ builtin | hook ]`, `pull [ <remote> ] [ builtin | hook ]`, `sync [ <remote> ] [ builtin | hook ]`
- `<remote>` (target, optional): one of the repository's remotes, refused when unknown before any fetch or push; without it, `aapp.remote`, else the first remote, else `origin`
- `builtin` and `hook` (tokens, one of them): the strategy, core git or the on-sync handler; they are words of the command, so they win over a remote of the same name; without one, `aapp.syncStrategy`, else `hook` when an on-sync handler is registered, else `builtin`
- the run is a stream: its progress and git's own lines print as it goes, to stderr under `json`
- the result: `action`, `remote`, `strategy`, `worktrees` (each `name` and `outcome`: `pushed`, `synced`, `updated`, `up to date`, `through the hook`, `skipped: no active branch`, `failed`, `not reached`)

## Tests
Run: `aapp test sync`

- `t/core/sync.t::test_init_seeds_sync_defaults` -> `aapp init` sets `aapp.remote origin`, all three worktrees, `ff-only` pulls and the `builtin` strategy
- `t/core/sync.t::test_push_pull_sync_round_trip` -> `push` puts the kit branches on the remote with upstream tracking; `pull` fast-forwards; `sync` pulls then pushes; a dirty worktree stops `pull` and `sync`; `push <remote>` and `aapp.syncWorktrees` choose where and what
- `t/core/sync.t::test_hook_strategy_and_precedence` -> the `hook` strategy without a handler is refused; a registered on-sync handler gets the action in its environment and the envelope on stdin; git config overrides the registry and a CLI token overrides git config
- `t/core/sync.t::test_push_remote_and_strategy` -> `push origin hook` uses that remote and strategy, its result naming both and each worktree's outcome; `push hook` the default remote with the `hook` strategy; `push nosuch` is refused before any push
- `t/core/sync.t::test_pull_unknown_remote_refused` -> `pull nosuch` is refused before any fetch, naming the remote and `aapp help pull`
- `t/core/sync.t::test_sync_unknown_remote_refused` -> `sync nosuch` is refused before any fetch, naming the remote and `aapp help sync`
- `t/core/sync.t::test_pull_names_registry_changes` -> after `pull`, and once only after `sync`, a new, a changed and a removed hook of the team's registry are each named with the remote and the command, and the machine's registry is as it was; the same from a second remote and through an on-sync handler; nothing when they agree, for a `local` hook, or when `.agents` is not synced
- `t/core/sync.t::test_push_names_changed_hooks` -> a first push names every hook; later a script not registered again, with its command, and each hook the commits to be pushed add, change or remove, also before an on-sync handler; the push succeeds; nothing when no hook changed, for a hook `sync` has just pulled, or when `.agents` is not synced
