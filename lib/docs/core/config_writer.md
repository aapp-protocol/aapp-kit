# config_writer

`AAPP::ConfigWriter` (`lib/AAPP/ConfigWriter.pm`): writes a setting where it belongs. `aapp config` uses it, and an
admin script may call it. It asks nothing, does not exit and starts no `sudo`.

- **`set($key, $value, \%opt)`, `add($key, $value, \%opt)`, `unset($key, \%opt)`:** one value in place of all, one
  more value of a key that takes several, every value away.
    - `place`: `system` or `user` (their `main.conf`) or `project` (its git config); left out, the system's for a
      guarded key on a system install, else `project`
    - `repo`: a main checkout; `all`: every repository of the machine, in a `main.conf` only; without either the
      current repository, but root must name one
- **The answer:** `(RETURN_OK, $message, { key, place, repo, file, changed })`; `(RETURN_DENY, $message, the same)`
  when only root may write there; `(RETURN_FAIL, $message)`. Without `RETURN_OK` nothing was changed.
- **Checked before any write** (`AAPP::Settings`): the key, the value, the place, the repository. A guarded key goes
  to the system's file only on a system install; `unset` may clear one elsewhere. A key git holds per worktree is
  refused.
- **Who writes:** the effective user. Root writes the system's file itself; the user's file and git config are
  written in a process of the project's owner (`AAPP::SystemInstall::project_owner`, `answer_of`), git config with
  the group of the `.git` folder. Root runs no git.
- **A `main.conf`:** under a lock on `main.conf.lock` beside it, `new_text` changes the lines of that key for that
  repository only; the text is read back with `AAPP::Config::parse_main_conf` and must give the value asked for
  and all others as before; then it takes the old file's place.
    - the system's: owner root, 0644, its folder 0755; the user's keeps its mode
    - refused: a link as file or folder, a folder above the system's file that others than root can write, a file
      that does not parse

## Tests
Run: `aapp test config_writer`

- `t/core/config_writer.t::test_write_keeps_the_rest` -> comments, order, line ends and other sections stay; the value stands in its line; a new line, a new section and a new file are made; `add` puts one more, `unset` takes out its lines only
- `t/core/config_writer.t::test_write_reads_back` -> values with `#`, `;`, spaces, quotes and backslashes come back as given; one the parser cannot give back is refused
- `t/core/config_writer.t::test_write_refusals` -> a link, a folder others can write, a file that does not parse, a path that is no main checkout, a key, value or place that is not taken: the file is as it was
- `t/core/config_writer.t::test_two_writers` -> writers at the same time lose no value
- `t/core/config_writer.t::test_effective_user` -> root writes the system's file, any other user is told that only root does; the user's file and git config are written by the user; root must name the repository
- `t/core/config_writer.t::test_git_config_as_owner` -> for root the switch is asked for the owner of the `.git` folder with its group, for none when that is root; a failed switch writes nothing
