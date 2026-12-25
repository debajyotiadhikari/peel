# Contributing to Peel

Thank you for helping make Peel better! Every change should uphold our core guarantee: **no broken, corrupt, or silently wrong files ever reach disk.**

## Local Development

```bash
brew install rust ffmpeg webp exiftool
./scripts/build_app.sh
open build/Peel.app
```

## Rules for Adding a New Format

1. Add the format variant to `crates/core-engine/src/lib.rs`.
2. Add reliable magic-byte or header detection in `crates/core-engine/src/probe.rs` (never trust extensions blindly).
3. Add explicit typed routing in `crates/core-engine/src/matrix.rs`.
4. Add post-conversion validation in `crates/core-engine/src/verify.rs`.
5. Test **both** valid conversion **and** corrupt/empty rejection with zero leftover `.peel-tmp-*` files.
6. Run `cargo test --workspace` and `./scripts/build_app.sh` with **zero compiler warnings**.

## Pull Requests

Keep PRs focused, include before/after screenshots for UI changes, and list the exact format pairs you verified on macOS.
