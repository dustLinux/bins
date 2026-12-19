# bins

Static (musl-first) cross-compiled Linux CLI binaries, built and released via GitHub Actions.

## What's inside

This repo builds portable Linux CLI binaries using:
- **Zig (`zig cc` / `zig c++`)** for C/C++ musl cross-compilation
- **Go** (`CGO_ENABLED=0`) for Go projects
- **Rust** (`*-unknown-linux-musl`) for Rust projects
- **Repackage** mode for upstream-official static/toolchain distributions when rebuilding is impractical

> Some requested items (notably `pip`, full `rust`/`go` toolchains, `adb`) are not a "single musl-built binary" problem. The manifest marks them as `repackage`/`experimental` and uses practical alternatives where noted.

## Quick install (TUI / CLI)

```bash
# TUI (downloads dialog to tmpdir if needed)
./bins.sh

# CLI
./bins.sh list
./bins.sh install ripgrep fd jq
./bins.sh install --all
./bins.sh install --target aarch64-linux-musl ripgrep
```

The script detects your OS/arch, fetches release assets from this repo, verifies SHA256 (when available), and installs binaries into `~/.local/bin` (or a custom dir).

## Targets (build matrix)

| Target | Arch | Notes |
|---|---:|---|
| `x86_64-linux-musl` | amd64 | Tier 1, native smoke test |
| `aarch64-linux-musl` | arm64 | Tier 1, QEMU smoke test |
| `armv7-linux-musleabihf` | armv7 | Tier 2 (opt-in per tool) |

## Requested tools

| Tool | Kind | Strategy | Status |
|---|---|---|---|
| curl | C | zig cc + musl (minimal TLS/static deps recipe) | planned |
| wget | C | zig cc + musl | planned |
| adb | C++/AOSP | repackage official platform-tools (source build experimental) | experimental |
| gVisor (`runsc`) | Go | `CGO_ENABLED=0` static build | planned |
| proot | C | zig cc + musl (ptrace-dependent) | experimental |
| pip | Python | **not a static binary**; provide `uv` (Rust musl) as replacement | special |
| rust (`rustup-init`) | Rust toolchain bootstrap | repackage official static `rustup-init` | planned |
| zig | toolchain | repackage official static release | planned |
| golang (go) | toolchain | repackage official tarball | planned |
| tmux | C | zig cc + musl + libevent/ncurses | planned |
| htop | C | zig cc + musl + ncurses | planned |

## Popular essentials (baseline)

| Tool | Strategy | Status |
|---|---|---|
| busybox | C / zig cc musl | planned |
| ripgrep (`rg`) | Rust musl | planned |
| fd | Rust musl | planned |
| fzf | Go static | planned |
| jq | C / zig cc musl | planned |
| yq (mikefarah) | Go static | planned |
| bat | Rust musl | planned |
| zstd | C / zig cc musl | planned |
| rsync | C / zig cc musl | planned |
| socat | C / zig cc musl | planned |
| pigz / xz | C / zig cc musl | planned |
| sqlite3 | C / zig cc musl | planned |
| strace | C / zig cc musl | planned |
| tree | C / zig cc musl | planned |
| pv | C / zig cc musl | planned |
| rclone | Go static | planned |
| lazygit | Go static | planned |
| doggo | Go static | planned |
| uv | Rust musl | planned |
| starship | Rust musl | planned |
| eza | Rust musl | planned |

See `manifest/tools.json` for the full machine-readable list.

## Repo layout

```text
.
??? bins.sh                        # TUI/CLI installer (downloads dialog to tmpdir if needed)
??? .github/workflows/
?   ??? build.yml                  # matrix build + smoke test + release artifacts
?   ??? opencode-issue-triage.yml  # triage new issues with OpenCode
?   ??? opencode-update.yml        # scheduled version check + update PR/issue
??? .opencode/agent/
?   ??? bins-research.md           # research subagent (what to add / how to build)
?   ??? issue-triage.md            # triage subagent
??? manifest/tools.json            # source of truth (versions, targets, strategy)
??? recipes/                       # per-tool build helpers (optional overrides)
??? scripts/
?   ??? build-one.sh               # build one tool for one target
?   ??? smoke-test.sh              # basic static/run smoke test
?   ??? check-versions.py          # upstream version checker (used by update workflow)
??? docs/ADDING_TOOLS.md
```

## CI/CD

### `build.yml`
- Triggers: `workflow_dispatch`, `push`, `pull_request`, tags (`v*`).
- Reads `manifest/tools.json`, builds selected tools/targets.
- Installs Zig (C/C++ musl), Go, Rust as needed per tool.
- Runs smoke tests (`file` static check, QEMU for cross, `--version` when safe).
- Uploads artifacts and publishes GitHub Release on tags with `SHA256SUMS`.

### `opencode-issue-triage.yml`
- Triggers on new/edited issues (and `/opencode` comments).
- Uses OpenCode with `.opencode/agent/issue-triage.md` to classify issues and suggest next steps.

### `opencode-update.yml`
- Scheduled + manual.
- Checks upstream versions vs `manifest/tools.json`.
- Uses OpenCode research subagent (`.opencode/agent/bins-research.md`) to propose updates/additions and opens/updates an issue with an actionable plan.

## Policy / notes

- Default goal: **static musl Linux binaries**.
- When source build is impractical (full toolchains, AOSP adb), use verified upstream repackaging and record checksums.
- "pip" is intentionally mapped to `uv` as the practical static binary alternative.
- Experimental tools (`proot`, `adb` source build, `gvisor` deep tests) may be manual-only until stabilized.
