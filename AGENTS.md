# AGENTS.md

Project rules for this repository (SwitchyOS, codename open).

## Hard rules
- Never write to block devices (`dd`, `mkfs`, `parted`, `wipefs`, `sgdisk`, etc.). Only build image files under `dist/` or explicitly named files.
- Never touch the Switch eMMC/NAND.
- Never commit proprietary firmware to the repository. Document firmware only as a locally user-supplied file or as an artifact legally retrievable at runtime.
- Never invent anything: every URL, commit, and config option must be verified. Mark unverified items as `UNVERIFIED` and never present them as facts.
- A third-party file counts as documented when the release URL, tag, and self-computed SHA256 are recorded. If the provider supplies a checksum, it must match.
- Open items that can only be settled by a hardware test do not block the build; record them as `UNVERIFIED`.
- One phase at a time. At the end of each phase: short report, open risks, manual test step, then stop.

## Technical scope
- Target device: Nintendo Switch V1 (Erista, Tegra X1 / ODNX02-A2, 4x Cortex-A57, ARMv8.0-A, 4 GB shared RAM)
- Boot: Hekate (L4T) from SD card
- Kernel: linux-nx 7.x (l4t-community), not L4T 4.9
- Userspace: Arch Linux ARM aarch64. No ARMv8.1+/LSE assumptions without verification on A57.
- Build host: x86_64 (CachyOS)
- Desktop (proposal): KDE Plasma

## Workflow
- Stop and ask before destructive or irreversible actions.
- Keep changes small and traceable.
- Put sources in `docs/`; build scripts must be verifiable and idempotent.
- Write all Markdown documentation in English.
- The remote `origin` is already set up. After each finished task, commit with an English message and run `git push origin main`.
- Before committing, check `git status`. Never commit binaries, images, logs, firmware, passwords, or Wi-Fi credentials.
- Never force-push, rewrite history, change repository visibility, or edit git config. If a push fails, stop and report the error.
