# kit_files

`AAPP::KitFiles` (`lib/AAPP/KitFiles.pm`): the one list of the paths the kit keeps for itself, and the links a
project holds in place of the kit's files.

- **`refusal($path)`:** why an edit of a path is refused, or undef for any other path. The path may be
  relative to the repository or absolute. On the list: the agent settings (`.claude/settings.json`,
  `.claude/settings.local.json`, `.agents/claude/`), the kit's skills (`aapp`, `aapp-*`, `plan`, in
  `.agents/skills/` and `.claude/skills/`; a project's own `aapp-*` plugins and the hook registry too, since
  the kit runs them), the hooks (`.githooks/`, `.git/hooks/`), `.git/config` and `.cursor/rules/`.
- **Who asks it:** the write guard (on the absolute written path), planning health's pair 5 (a plan's
  Target Files) and `aapp issue fix` (the files a fix declares).
- **`links($kit)`:** the links of a project, each `{ path, target }`: the hook engines in `.githooks/`, and in
  `.agents/skills/` every kit skill with a `SKILL.md`. The kit is `home_of_links()`: the installed one by the
  name it is installed under, so an upgrade or `aapp develop` keeps the links valid.
- **`place($path, $target, $source)`:** makes one link in place of what is there, a copy where links do not
  work; a link that already names the target is left. **`remove($path)`** never follows a link.
- **`wrong_links($root)`:** the links of a project that do not lead to the installed kit; a copy with the
  kit's contents is right. Tests: `t/core/install.t` (links made), `t/verb/status.t` (wrong ones named).

## Tests
Run: `aapp test kit_files`

- `t/core/kit_files.t::test_kit_files_list` -> `refusal` answers for each kind of kit file, by its relative and its absolute path alike; `PROJECT.MD`, `CODEMAP.md`, a project's own skill, plans and the kit's own templates are not on the list
