#!/bin/bash
# SessionStart hook for Claude Code on the web.
# Installs the pinned Rust toolchains so `cargo check`, `cargo test --lib`,
# clippy and rustfmt work out of the box:
#   - rust-toolchain.toml               : root crate (silent-breath-mmio), pinned stable
#   - baremetal-abi/rust-toolchain.toml : baremetal-abi, pinned dated nightly
# The version numbers live only in those two files; this script reads them.
set -euo pipefail

# Only run in the remote (web) environment; local machines already have a setup.
if [ "${CLAUDE_CODE_REMOTE:-}" != "true" ]; then
  exit 0
fi

cd "$CLAUDE_PROJECT_DIR"

channel() { sed -n 's/^channel *= *"\(.*\)"/\1/p' "$1"; }
ROOT_TC=$(channel rust-toolchain.toml)
ABI_TC=$(channel baremetal-abi/rust-toolchain.toml)

# rustup 1.28+ no longer installs the toolchain named in rust-toolchain.toml by
# itself. `toolchain install` with no argument installs the active toolchain of
# the current directory, with the profile and components that file lists
# (clippy/rustfmt for the root; clippy, rustfmt, rust-src and llvm-tools-preview
# for baremetal-abi, whose build-std needs rust-src).
rustup toolchain install --no-self-update
(cd baremetal-abi && rustup toolchain install --no-self-update)

# Make the root pin the default so `cargo` also works outside the repository.
rustup default "$ROOT_TC"

# Pre-download crate dependencies, exactly as recorded in the committed Cargo.lock files.
cargo fetch --locked
# baremetal-abi: its .cargo/config.toml enables -Zjson-target-spec, which cargo needs for the
# .json target spec. A failure only warns; the dependencies are then fetched on the first build.
(cd baremetal-abi && cargo fetch --locked) \
  || echo "session-start: warning: baremetal-abi dependencies were not pre-fetched" >&2

# Warm the build cache for the root crate (mirrors CI: `cargo check --all-targets --locked`).
# The container filesystem is cached after the hook completes, so this makes the
# first in-session `cargo test` / `cargo clippy` near-instant.
cargo check --all-targets --locked

# bootimage is the runner named in baremetal-abi/.cargo/config.toml. Pinned and
# --locked; a failure here only warns, so it cannot stop the session from starting.
cargo "+$ROOT_TC" install --locked bootimage --version 0.10.5 \
  || echo "session-start: warning: bootimage 0.10.5 was not installed" >&2

echo "session-start: Rust $ROOT_TC (root) and $ABI_TC (baremetal-abi) ready."
