# config set <key> <value> [ system | user | project ] [ repo <path> | all ] | config add <key> <value> [ system | user | project ] [ repo <path> | all ] | config unset <key> [ system | user | project ] [ repo <path> | all ] | config get <key> | config list [ all ]

## Ingress
- A setting stands in one of three places (`AAPP::ConfigWriter`): the `system`'s `main.conf`, the `user`'s, or the `project`'s git config. `AAPP::Settings` says which of them a key may stand in
- `config set <key> <value>`: gives a setting one value, in place of those it has
    - `<key>` (target, one): a setting, with `aapp.` or without it
    - `<value>` (the word after the key, whatever it is): checked by the setting's type: `true` or `false`, a whole number, one of a list, or one line of text
    - `system`, `user`, `project` (tokens, at most one): the place; left out, the system's file for a guarded key on a system install, else the project's git config
    - `repo <path>` (optional): the main checkout the value is for; left out, the current repository
    - `all` (token, in place of `repo`): every repository of this machine; in a `main.conf` only
- `config add <key> <value>`: one more value for a setting that takes several (`allowPath`, `aiAlias`); otherwise as `set`
- `config unset <key>`: takes the setting, with every value of it, out of that one place. A guarded key may be cleared in any place
- `config get <key>`: one setting
- `config list`: the settings that are set; `all` (token) adds the others with their defaults
- `aapp config` alone answers `aapp config <word>: <its words>; see 'aapp help config'` and changes nothing; an unknown word is refused, naming the words
- `json` and `quiet` are read from the end; any other argument refuses the command before any write

## Preconditions
- Inside a Git repository, or outside one with `repo <path>` or `all`; `get` and `list` run anywhere
- The system's `main.conf` is written by root only
- `set`, `add` and `unset` run under `sudo` on a system install; `get` and `list` do not
- As root `repo <path>` or `all` is given: `repo` for the user's file and git config, where it says whose they are. Root asks git nothing
- During a plugin step, `get` and `list` run; the other words are refused

## Failure modes
- an argument the command's spec does not name, two places, or a missing value -> exit 1, ending `see 'aapp help config'`
- an unknown key, a value its type does not take, `add` for a setting with one value -> exit 1, naming the key and what it takes
- a project's setting with `system` or `user` -> exit 1; a guarded one with `user` or `project` on a system install -> exit 1 for `set` and `add`, since nobody would read it
- a setting git holds per worktree (`aiAgent`, `aiVendor`, `aiModel`) -> exit 1, naming `git config --worktree`
- `all` for git config, `all` beside `repo`, a `<path>` without a `.git` folder of its own (a linked worktree too), no repository to write for -> exit 1
- another user than root for the system's file -> exit 1, `Only root writes <file>. Run: sudo <the full line>`, with the repository's path filled in; without a system install, that the file is edited as root
- a `main.conf` that does not parse -> exit 1, naming the file and line; a link as file or folder, or a system folder others can write -> exit 1
- a refusal writes nothing

## Effects (happy path)
- `set`, `add`, `unset` in a `main.conf`: the lines of that setting for that repository change (`[aapp "repo:<path>"]`, or `[aapp]` with `all`), all others stay; the file is replaced whole. The system's belongs to root with mode 0644, the user's keeps its mode
- in git config: `git config` of the main checkout, `--local`
- as root the user's file and git config are written in a process of the project's owner
- it says what is written, where and for which repository. Result: `key`, `place`, `repo` (empty for every repository), `file`, `changed` (false when `unset` finds nothing)
- `get`: the value or values, where they come from, and each value that is set and not read; for a setting that is not set, its default. Result: `key`, `values`, `source`, `default`, `unread` (each `source`, `values`)
- `list`: a line per value. Result: `settings` (each as `get` gives it)

## Exit
- 0 on success
- 1 on a refusal

## Tests
Run: `aapp test verb config`

- `t/verb/config.t::test_config_set_places` -> each kind of key lands in its place on a home and on a system install; `system`, `user`, `repo` and `all`, `all` outside a repository too; the refusals of a wrong place, `all` for git config, two places and a missing value; a value that is one of the command's words, or empty
- `t/verb/config.t::test_config_unset_project` -> the value that is not read is gone from git config, the system's file is as it was, and the line of `aapp status` is gone
- `t/verb/config.t::test_config_set_prints_sudo_line` -> the line holds the full path of `aapp`, the value quoted for the shell and the main checkout, also from a linked worktree; without a system install it names the file
- `t/verb/config.t::test_config_as_root` -> without `repo` or `all` it refuses; with `repo` only the process of the project's owner runs git, for the system's file nobody does
- `t/verb/config.t::test_config_get_and_list` -> value, origin, default and a value that is not read, as text and under `json`; an unknown key refuses; a plugin step may run both and not `set`
