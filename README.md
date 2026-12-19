# bins

Static (musl-first) cross-compiled Linux CLI binaries, built and released via GitHub Actions.

## What's inside

This repo builds portable Linux CLI binaries using:
- **Zig (`zig cc` / `zig c++`)** for C/C++ musl cross-compilation
- **Go** (`CGO_ENABLED=0`) for Go projects
- **Rust** (`*-unknown-linux-musl`) for Rust projects
- **Repackage** mode for upstream-official static/toolchain distributions when rebuilding is impractical

> Some requested items (notably `pip`, full `rust`/`go` toolchains, `adb`) are not a "single musl-built binary" problem. The manifest marks them as `repackage`/`experimental` and uses practical alternatives where noted.

## Self-healing CI

`.github/workflows/opencode-ci-fix.yml` listens for failed runs of the build/OpenCode workflows, feeds the failed log to the `ci-fix` subagent, and opens a PR with a minimal patch. External failures (Kaminet key/rank limits, upstream outages) are reported but not "fixed" by weakening checks.

## OpenCode in CI (Kaminet API)

All OpenCode workflows use the Kaminet OpenAI-compatible API configured in `opencode.json`:

- Endpoint: `https://ai.kaminet.xyz/kaminet/v1`
- API key: GitHub Secret **`KAMINET_API_KEY`** (never stored in the repo)
- All models from the gateway are listed in `opencode.json` under `providers.kaminet.models`.

Model rotation across all 28 models is handled by `scripts/kaminet-models.sh`:

- `sh scripts/kaminet-models.sh list` — all model IDs
- `... next` — next model in round-robin (`provider/model`), driven by `BINS_ROTATION_SEED`
- `... test-one` — smoke-test one rotated model via `opencode run`
- `... test-all` — smoke-test **every** model sequentially and write `kaminet-model-report.md`

CI workflows:

- `.github/workflows/opencode.yml` — `/oc` and `/opencode` issue/PR comments; picks a rotated model each run.
- `.github/workflows/opencode-issue-triage.yml` — issue triage; rotates by issue number.
- `.github/workflows/opencode-update.yml` — weekly version research; rotates by run number.
- `.github/workflows/kaminet-test-models.yml` — daily + manual (`mode=all|one`) test of all models, report in job summary and artifact.

> Note: with a low-tier API key, gateway models above your tier return `rank_required` (403). The test-all report records each model's real status.

## Quick install (TUI / CLI)

```bash
# One-liner (TUI via dialog, kconfig-style buttons: [Select] / [Next])
curl -fsSL https://raw.githubusercontent.com/dustLinux/bins/master/bins.sh | sh

# One-liner (install specific tools)
curl -fsSL https://raw.githubusercontent.com/dustLinux/bins/master/bins.sh | sh -s -- install ripgrep fd jq

# One-liner (all baseline tools)
curl -fsSL https://raw.githubusercontent.com/dustLinux/bins/master/bins.sh | sh -s -- install --all

# Pick a specific arch target
curl -fsSL https://raw.githubusercontent.com/dustLinux/bins/master/bins.sh | sh -s -- --target aarch64-linux-musl install ripgrep

# Local usage
./bins.sh            # TUI (dialog; auto-download to tmpdir if missing)
./bins.sh list
./bins.sh install ripgrep fd jq
./bins.sh install --all
```

> If you prefer `wget`: `wget -qO- https://raw.githubusercontent.com/dustLinux/bins/master/bins.sh | sh`

The script detects your OS/arch, fetches release assets from this repo, verifies SHA256 (when available), and installs binaries into `~/.local/bin` (or a custom dir).

## Targets (build matrix)

The repo is configured for **all common musl Linux targets** (build support depends on the tool/toolchain; unsupported combos fail per-target, not globally).

| Target | Arch/ABI |
|---|---|
| `x86_64-linux-musl` | x86_64 |
| `x86_64-linux-muslx32` | x86_64 x32 (C/C++ via zig; Go/Rust limited) |
| `i486-linux-musl` | x86 (i486) |
| `i686-linux-musl` | x86 (i686) |
| `aarch64-linux-musl` | ARM64 |
| `aarch64_be-linux-musl` | ARM64 big-endian |
| `armv7-linux-musleabihf` | ARMv7 hard-float |
| `armv7-linux-musleabi` | ARMv7 soft-float EABI |
| `armv6-linux-musleabihf` | ARMv6 hard-float |
| `armv6-linux-musleabi` | ARMv6 soft-float EABI |
| `armv5-linux-musleabihf` | ARMv5 hard-float |
| `armv5-linux-musleabi` | ARMv5 soft-float EABI |
| `armeb-linux-musleabihf` | ARM BE hard-float |
| `armeb-linux-musleabi` | ARM BE soft-float |
| `riscv64-linux-musl` | RISC-V 64 |
| `riscv32-linux-musl` | RISC-V 32 |
| `loongarch64-linux-musl` | LoongArch64 |
| `powerpc-linux-musl` | PowerPC 32 |
| `powerpc-linux-muslsf` | PowerPC 32 soft-float |
| `powerpc64-linux-musl` | PowerPC64 BE |
| `powerpc64le-linux-musl` | PowerPC64 LE |
| `powerpcle-linux-musl` | PowerPC LE |
| `powerpcle-linux-muslsf` | PowerPC LE soft-float |
| `s390x-linux-musl` | s390x |
| `mips-linux-musl` | MIPS big-endian |
| `mips-linux-muslsf` | MIPS soft-float |
| `mipsel-linux-musl` | MIPS LE |
| `mipsel-linux-muslsf` | MIPS LE soft-float |
| `mips64-linux-musl` | MIPS64 |
| `mips64-linux-muslsf` | MIPS64 soft-float |
| `mips64el-linux-musl` | MIPS64 LE |
| `mips64el-linux-muslsf` | MIPS64 LE soft-float |

CI default is a small Tier-1 set (`x86_64`, `aarch64`) for speed; run workflow manually with `target=all` (or a specific target) for full coverage.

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
