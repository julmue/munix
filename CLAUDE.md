# CLAUDE.md — munux

A model of Linux, built in Haskell. **This is a learning project.**

## Working agreement (important)

- The user implements **everything themselves** — the Nix flake, the cabal file,
  and all Haskell — by following `docs/plan.md`, lego-style.
- **Do not scaffold or write project files for them.** Guide via the plan: what
  to build, why, and how to verify. Give type signatures, data shapes, and hints
  for the model; full contents are OK only for hard-to-guess infra (flake,
  cabal), framed as "you write this."
- They will **ask when they want help** (debugging, review). Don't jump in
  unprompted.
- Record new architecture choices in `docs/decisions.md` (D4, D5, …); keep
  `docs/plan.md` in sync when decisions change the plan.

## What this is

A two-layer model (decision D1): a **pure core** (kernel state + syscalls as
pure state transitions, property-tested, no `IO`) with an **interactive
simulation** layered strictly on top (a REPL you can type at). The sim only ever
calls into the pure core.

The kernel/user boundary (D2) is **syscalls as pure data**: a GADT `Syscall a`
(each constructor carries its result type) with user-space **programs as a freer
monad** over it (`operational`'s `Program`). One program → many interpreters
(pure for tests, IO for the sim, tracing for a free `strace`). mtl was
considered and kept only as a fallback.

## Toolchain (D3 + tooling baseline)

- **Nix flake** via `haskell-flake` + `flake-parts` (D3). `nix develop` = dev
  shell; `nix build`/`nix run .` build & run.
- **GHC 9.10.3** (nixpkgs default → prebuilt HLS/ormolu/hlint), **`GHC2024`**
  language edition, **`StrictData`** + **`OverloadedStrings`** project-wide,
  `-Wall -Wcompat`.
- Dev tools: haskell-language-server, cabal, **ormolu** (format), **hlint**
  (lint), **ghcid**.
- Libraries (D7): **relude** as the prelude (via cabal `mixins`), **text**
  (`Text`, not `String`), **smallcheck** + hspec-smallcheck (not QuickCheck),
  **optparse-applicative** (CLI parsing — host binary + in-model argv via
  `execParserPure`).

## Layout

- `docs/decisions.md` — architecture decision log (read before revisiting any).
- `docs/plan.md` — the guided build plan, Milestone 0 → 10 + extension menu.
- `src/` — the library (pure core + interpreters). `app/` — the sim executable.
  `test/` — hspec/smallcheck. (Created by the user as milestones proceed.)

## Where the build is

Milestone 0 (project setup) onward — check `docs/plan.md` checkpoints for
current progress; the repo state is the source of truth.
