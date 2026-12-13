# Third-party components

This repository is a **build recipe**: it ships patches against QEMU plus the
henge translation core. Every component keeps its own licence and copyright;
the repository as a whole is distributed under **GPL-2.0** (see `LICENSE`)
because every part below is GPL-2.0 compatible.

## QEMU

- Upstream: <https://gitlab.com/qemu-project/qemu>
- Pinned: **v11.1.3** (`005c61c0ef6f6ae615283440b4bb7be51b2c6ddd`)
- Licence: **GPL-2.0** (`COPYING` in QEMU); a few files are LGPL-2.1-or-later
- What is shipped here: **patches only** (`0003`, `0005`). No QEMU source tree
  is redistributed; `apply.sh` starts from your own checkout of the pinned tag.

## henge engine (`accel/henge/engine/`)

- Upstream: <https://github.com/ammaarreshi/WindowsiOS> @ `0071d69`
  (2026-11-11, "feat(ios): add 1-tap Microsoft Paint launcher")
- Sibling project (same engine, actively developed):
  <https://github.com/Leviidev/Henge>
- Licence: **GPL-2.0** — both upstreams ship the GPLv2 text.
- What is shipped: `patches/0001-henge-engine.patch`, a **modified** copy of the
  upstream engine. Modifications, as required by GPL-2.0 §2(a):

  | Where | What |
  |---|---|
  | `accel/henge/engine/local-edits.patch` | the eight files changed while bridging the engine to QEMU (ID registers, PSCI, clock alignment, RAM add/remove, MMIO fallback); carried inside the patch so a refresh cannot drop them |
  | `accel/henge/engine/VENDORED-FROM` | provenance, upstream commit and licence pointer |
  | later local work | an opt-in translation cache (`HV_AOT_*`, default off) with its self-test, plus measurement counters (TLB walks/refills, IJC demotions, flush causes, walk sources). The exact file list is the `+++ b/` set of `0001-henge-engine.patch` |

  The vendored copy is dated **2026-11-15** against QEMU v11.1.3.
- That directory is **self-describing**: it carries its own `LICENSE` and
  `THIRD_PARTY_NOTICES.md` (both inside `0001-henge-engine.patch`), so taking
  `accel/henge/engine/` alone still tells you the origin, the licence and the
  modification record.

## libslirp

- Upstream: <https://gitlab.com/qemu-project/libslirp>
- Licence: **BSD-3-Clause** (see the subproject's `COPYRIGHT`)
- What is shipped: `patches/0004-libslirp-dns-env.patch` (DNS servers from the
  environment, because Android has no `/etc/resolv.conf`). Applied inside
  `subprojects/slirp`, which QEMU unpacks from its wrap file.

## libvhost-user

- Part of QEMU's `subprojects/`; licence **GPL-2.0-or-later**
- What is shipped: hunks inside `patches/0003-henge-upstream-hooks.patch`
  (henge hook points only).

## Android platform code (`0005`)

- AAudio audio backend (`audio/aaudio.c` and the audio/qapi wiring), memfd
  framebuffer backend (`ui/memfd.c`, `system/vl.c`), and bionic build fixes
  (`block/file-posix.c`).
- Written for this project; distributed under **GPL-2.0** like the rest of the
  repository.

## Notes

- The henge engine executes guest code **1:1 on the host CPU**; the guest CPU
  model shown to the OS is an ID string, not a performance hint.
- `build.sh` links the engine into `libqemu-system-aarch64.so`. Distributing a
  **binary** of that library makes GPL-2.0's source-offer obligation apply: keep
  this repository (plus the pinned QEMU tag) reachable from wherever the binary
  is distributed.
