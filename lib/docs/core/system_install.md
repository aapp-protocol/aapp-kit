# system_install

`AAPP::SystemInstall` (`lib/AAPP/SystemInstall.pm`): puts the kit under the system prefix, owned by the user
`aapp`, readable by all and writable by nobody else. `install`, `upgrade` and `uninstall` use it.

- **`sudo_caller(\%env)`:** the user behind `sudo` (`SUDO_UID`) or `doas` (`DOAS_USER`, a name), from the user
  database; undef for a plain user, for root without `sudo` and for root calling `sudo`.
- **`place_refusal($caller)`:** why the kit cannot be protected here, asked before anything changes: a folder
  above the kit or its link that the caller (without one: anyone but root) can write, a disk that keeps no
  owner, or a missing user `aapp` that cannot be created.
- **`system_user()`, `user_command($os, $uname)`:** the user `aapp`, as it is or created by the system's own tool,
  called by its full path.
- **`switch_user($uid, $gid)`:** makes the process another user's for good: groups, group, user; it refuses when
  root can be regained.
- **`install({ caller, as, fill })`:** a new folder beside the installed kit; `fill` puts the kit into it, in a
  process of the caller (`as => 'caller'`) or of `aapp`, or as root itself (`as => 'root'`); then root takes the
  folder, checks it, sets owner and modes from the top down, and renames it into place. A link, a file with a
  second name, or an incomplete kit refuses. A failure leaves the installed kit as it was.
- **`hooks_folder()`:** the folder `hooks` of the machine's hook registries below the system's settings folder
  (`aapp`, 0755), made by `install` once the kit is in place, so by an upgrade too; registries in it stay.
- **`register_hooks($code)`:** `aapp hooks add` and `remove` on a system install, for root: `$code`, the project's
  part, runs as the owner of the nearest `.git` (`project_owner`; root itself where the project is root's), and a process of `aapp` changes the registry. Root runs no
  git and takes from the answer only a repository name and registry lines, each checked.
- **`project_owner($dir)`:** the owner of the nearest `.git` above a folder, from the file system, with the group of
  that `.git`; no git runs.
- **`answer_of($user, $code)`:** `run_as` with an answer: the hash `$code` gives comes back as JSON. The process reads
  paths and settings as any command of that user does.
- **`make_log($caller)`:** the log's folder (root, 0755) and file (root, group `aapp`, 0660), and the caller made
  a member of that group by the system's tool (`group_command`), or what to do by hand. `uninstall` leaves both.
- **`run_as($user, $code)`:** runs code in a process of its own that is another user's for good, with that user's
  home (`aapp` has none: a temporary one).
- **`uninstall($caller)`:** removes the kit and its link; the user `aapp` stays. It refuses where the caller can
  write a folder above them (`open_folder($caller, @paths)`, which other writers of root ask too).
- **`target($verb, $word)`:** the system's kit or the home's: the system's under `sudo`, or as root with the word
  `system`; refused without the rights, with the command that has them (`command_line($verb)`, `aapp` by its
  full path).
- **`root_run($command, $word)`:** asked by `aapp` before a command runs as root: under `sudo` all but
  `@ROOT_COMMANDS` and, with a system kit there, `@ROOT_WORD_COMMANDS` (`hooks add` and `remove`, `config set`,
  `add` and `unset`) refuse;
  those, and the refusal, read the system's settings only and ask no git.
- **`home_install($caller)`:** what is left of a home install beside a system kit.
- **`%SYS`:** the questions to the system and the changes of owner and user, so a test puts its own in their place.

## Tests
Run: `aapp test system_install`

- `t/core/system_install.t::test_sudo_caller` -> the user behind `sudo` and behind `doas`; none for a plain user, for root without `sudo`, for root calling `sudo`, or for a value that is no number
- `t/core/system_install.t::test_system_place_checks` -> refused for a folder above that the caller, one of its groups or everybody can write, without a caller for one anyone but root can write, for a disk that keeps no owner, and for a missing user that cannot be created; the installed kit, owned by `aapp`, is no reason; nothing is changed
- `t/core/system_install.t::test_system_user_by_os` -> the command for Linux, WSL and FreeBSD, by the tools there are; none elsewhere or without the tool; an existing user is used, a missing one created, a failing tool refuses
- `t/core/system_install.t::test_switch_user` -> groups, group and user in that order; a root that can be regained, groups that cannot be cleared, a switch that is not complete and root itself refuse
- `t/core/system_install.t::test_steps_and_failure` -> the folder is given to the caller, filled in a process of the caller, taken by root and given to `aapp`; as `aapp` with a temporary home; as root without a switch; a failed or dying copy, an incomplete kit, a failed switch or a regained root leaves the installed kit and nothing beside it, and copies nothing as root
- `t/core/system_install.t::test_system_hooks_folder` -> made on `install` and set right on an upgrade: owned by `aapp`, 0755 whatever the umask; an existing registry is kept; a link in its place refuses, the folder behind it untouched
- `t/core/system_install.t::test_system_log_made` -> the folder is 0755, the file root's with group `aapp` and 0660, whatever the umask; an existing log keeps its lines, its mode set right; the caller joins the group, a member is not added again; without a caller the command is printed, without a tool what to do; without the group, or with a link in the file's place, no log
- `t/core/system_install.t::test_new_folder_checked` -> a link or a second name of a file in the new folder refuses, the file outside untouched; write and setuid bits are gone, files made under `umask 077` end as 0755 and 0644; a failed second rename brings the old kit back
- `t/core/system_install.t::test_project_owner` -> the owner and the group of the nearest `.git`, from the folder given or the current one; the user's own group where the `.git` has root's; an unknown user and a folder in no repository refuse
