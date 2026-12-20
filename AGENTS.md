# AGENTS.md

Instructions for OpenCode and other coding agents in `dustLinux/bins`.

## Repo

Static musl cross-compiled Linux binaries plus a POSIX `/bin/sh` installer.

- `manifest/tools.json` — tools, versions, strategies, target list.
- `scripts/build-one.sh` — builds one `<tool> <target>` pair.
- `scripts/smoke-test.sh` — static check + `--version` via qemu for foreign arches.
- `recipes/<tool>/build.sh` — per-tool C/C++ override.
- `bins.sh` — installer with `dialog --checklist` (`[Select]` / `[Next]`).
- `.github/workflows/build.yml` — matrix build; `workflow_dispatch` supports `target=all`.
- `.github/workflows/opencode*.yml` — `/oc`, triage, model tests, self-healing PRs.
- `opencode.json` — Kaminet provider config (env substitution only).
- `scripts/kaminet-models.sh` — model list/rotation/test helper.

## Rules

- Use static musl builds; default targets are `x86_64-linux-musl` and `aarch64-linux-musl`.
- Go: `CGO_ENABLED=0`. Rust: `*-unknown-linux-musl` + static CRT (`rust-lld` for cross links, `zig cc` for native C deps). C/C++: `zig cc`/`zig c++` with musl target. Fragile toolchains: repackage official releases.
- Smoke-test every binary with `scripts/smoke-test.sh`.
- Never weaken checks to make CI green. Fix dependencies, mappings, or recipes.
- Kaminet API key lives only in the GitHub secret `KAMINET_API_KEY`. Never print, commit, or hardcode it.
- Rotate models with `sh scripts/kaminet-models.sh next` (`BINS_ROTATION_SEED`).
- Rank limits, `/verify` key blocks, and "no working providers" are external — report them, do not change code.
- Keep installer/helper scripts POSIX `/bin/sh`; build helpers may use bash.

When asked to change something: read the relevant files, make the smallest safe patch, verify syntax (`bash -n`, JSON/YAML parse), and summarize root cause + files changed + verification.
