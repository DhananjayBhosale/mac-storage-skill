# Contributing

Bug reports and pull requests are welcome. This skill deletes files on other people's machines, so every change is judged first on safety.

## Before you open a pull request

```bash
shellcheck skills/storage/scripts/*.sh tests/*.sh
tests/run.sh
TEST_BASH=/bin/bash /bin/bash tests/run.sh   # macOS: the system bash is 3.2
```

CI runs the same checks on macOS and Ubuntu.

## Adding a cleanup target

A target belongs in `clean.sh` only if all of this is true:

1. What it removes rebuilds or downloads again **on its own**, without the user doing anything.
2. It lives in a known, fixed location, or the tool reports its location (`npm config get cache`, `go env GOCACHE`).
3. Either the tool has its own cleanup command, or every removed path passes `allowed_path` in `scripts/lib.sh`. (The Gradle build cache is the one exception: it deletes old entries file by file inside `build-cache-*`.)
4. It is skipped while its tool is working.

Then:

- Add the folder to `allowed_path` (exact names, one level below a cache root) or use `run_cmd` with the tool's own command.
- If what it deletes does not rebuild on its own, add it to `OPT_IN_TARGETS` in `clean.sh` so it runs only with `--only`.
- Add tests for the dry run and `--apply`, including a case that must be left alone.
- Add a row to `references/cleanup-catalog.md` and to the catalog table in `README.md`, and a line to `CHANGELOG.md`.

Anything that holds user work, needs a manual reinstall, or is shared between projects in a way you cannot check goes to the scan and the catalog as a human decision instead.

## Test hooks

The tests never touch your real files. They use a throwaway home folder and these variables:

| Variable | Effect |
|---|---|
| `STORAGE_SKILL_OS` | `Darwin` or `Linux`: apply that system's rules on any machine. |
| `STORAGE_SKILL_PROCS` | A file that replaces the process list in `clean.sh`, so "tool is busy" cases are repeatable. Honoured only together with `STORAGE_SKILL_TEST=1`, and the output then says "test mode". |
| `TEST_BASH` | The bash that runs the scripts under test. |

## Style

- Bash that runs on macOS's bash 3.2: no associative arrays, no `mapfile`, no `${var,,}`.
- Read-only commands in `scan.sh`. Nothing in it may write to disk except its own temporary folder.
- Plain, short messages. Sizes from `hr`.
