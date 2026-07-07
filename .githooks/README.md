# Git hooks

Repo-tracked git hooks. They are **not** active until each clone points git at
this directory (git does not enable tracked hooks automatically):

```sh
git config core.hooksPath .githooks
```

Run that once per clone. Verify with `git config --get core.hooksPath`.

## prepare-commit-msg — automatic area tags

Prepends an area tag to the commit subject, derived from the top-level
directories of the **staged** files:

| Staged under                                   | Tag      |
| ---------------------------------------------- | -------- |
| `iadtm_asic`, `Chips`                          | `[ASIC]` |
| `iadtm_fpga`, `Boards`                         | `[FPGA]` |
| `iadtm_ip`, `iadtm_vip`, `xilinx_ip`, `ip`, `IP` | `[IP]`   |
| anything else (docs / config / tooling / merge) | `[REPO]` |

- Commits spanning several areas get several tags, ordered `[ASIC][FPGA][IP]`.
- A message that already starts with `[` is left untouched — the hook never
  double-tags, so it is safe to re-run and safe with hand-written tags.
- Merge and squash messages are skipped.

Note: on `--amend` with no newly staged files the tag falls back to `[REPO]`
(there is nothing staged to classify); tag by hand in that case if needed.
