# Adding a tool

1. Add an entry to `manifest/tools.json`:
   - `name`, `version`, `strategy` (`go-static`, `rust-musl`, `zig-cc-musl`, `repackage-official`), `source`, `targets`, `smoke`.
2. If the generic builder can't build it, add `recipes/<tool>/build.sh`.
   - The script receives env vars: `TOOL VERSION TARGET ZIG_TARGET DIST WORK ROOT`.
   - It must place the final binary at `$DIST/$TOOL` (or documented location for toolchains).
3. Test locally:
   ```bash
   ./scripts/build-one.sh <name> x86_64-linux-musl
   ./scripts/smoke-test.sh dist/x86_64-linux-musl/<name> x86_64-linux-musl
   ```
4. Open a PR. CI will build changed tools.

## Strategy guide
- **Go**: prefer `CGO_ENABLED=0` static builds.
- **Rust**: use `*-unknown-linux-musl` targets; static CRT.
- **C/C++**: prefer `zig cc -target <triple>-musl` with static deps.
- **Toolchains / hard-to-build**: repackage verified official releases with checksums/signatures.

## Notes on tricky tools
- `pip`: Python code, not a standalone static musl binary. Use `uv`.
- `rust`/`go`/`zig` toolchains: prefer verified official releases/repackage.
- `adb`: prefer official platform-tools repackaging; source build is experimental.
- `proot`/`gvisor`: mark experimental, smoke-test only safe commands.
