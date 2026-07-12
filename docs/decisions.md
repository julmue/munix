# Design decisions

A running log of the architectural choices behind **munix** (a model of Linux in
Haskell). Each entry records *what* we decided and *why*, so the reasoning isn't
lost. Newest decisions at the bottom.

---

## D1 — Model shape: simulation on a pure core

**Decision:** Build the model in two layers. A **pure core** (kernel state +
syscalls as pure state transitions, fully testable, no `IO`) with an
**interactive simulation** layered strictly on top of it. The sim only ever
calls into the pure core.

**Why:** We get both payoffs. The pure core stays law-abiding and
property-testable (QuickCheck over `Kernel` state); the sim gives a tangible
"type at a prompt, watch it behave like Linux" experience. Neither is throwaway
work — the sim is just a presentation layer over the core.

---

## D2 — Kernel/user boundary: syscalls as pure data (freer approach)

**Decision:** Model syscalls as a **GADT** so each syscall carries its own result
type, and represent user-space **programs as a freer monad** over that GADT
(via the `operational` package's `Program`, or a small hand-rolled Freer). A
program is therefore an inert **syscall AST** — pure data — that some
*interpreter* runs later.

```haskell
data Syscall a where
  Open  :: Path -> Syscall Fd
  Read  :: Fd   -> Syscall ByteString
  Write :: Fd   -> ByteString -> Syscall ()
  Close :: Fd   -> Syscall ()

-- programs are pure data: a tree of syscalls + continuations
-- (`Program` here is operational's; partially applying it to Syscall gives
--  our program type — see plan.md M2 for the concrete `type Prog a = ...`.)
type Prog = Program Syscall   -- Program Syscall :: Type -> Type
```

**Why:**
- **Pure data as long as possible.** A program is a value we can inspect, not an
  opaque action. This was the guiding preference.
- **One program, many interpreters** — the key win, and it serves D1 directly:
  - pure `State Kernel` interpreter → deterministic property tests
  - `IO` interpreter → the interactive sim
  - tracing interpreter → `strace` for free
  - stepping interpreter → a debugger that pauses between syscalls
- A plain (non-GADT, non-continuation) sum type can't express real programs: it
  loses per-constructor return types and can't sequence-with-results (e.g. `cat`
  must write the bytes it just read). The GADT fixes the types; the continuation
  fixes sequencing — and that continuation *is* the free monad.

**Considered and rejected:** an **mtl `Syscall` typeclass**. Simpler, less
machinery, but programs are polymorphic actions rather than data — no cheap
multi-interpreter / strace / stepping. Kept as a fallback; not a one-way door,
since class-based programs can be reified to data later.

---

## Tooling baseline (agreed)

- **GHC** 9.10.3 (nixpkgs default → prebuilt HLS/ormolu/hlint; pinned
  explicitly as `pkgs.haskell.packages.ghc910` in the flake, D3).
- **Language edition** `GHC2024` (the "Haskell 2024" extension bundle).
- **`StrictData`** as a default extension (strict fields everywhere).
- **`-Wall -Wcompat`**, plus `BangPatterns` for local strictness.
- **Ormolu** (formatter), **HLint** (lint), **haskell-language-server** (LSP),
  **Haddock** (docs), **ghcid**/ghciwatch (reload), **hspec + smallcheck**
  (tests — see D7).
- Library choices in **D7**: relude, text, smallcheck, optparse-applicative.

---

## D3 — Nix wiring: haskell-flake

**Decision:** Use a **flake** built with **`haskell-flake`** (on top of
`flake-parts`) for the whole setup. `nix develop` provides the dev shell (GHC,
cabal, HLS, ormolu, hlint); `nix build` builds the package; `nix run` runs the
sim.

**Why:** Sweet spot for a solo, single-package project and for someone new to
Nix. Shortest flake, sensible Haskell-aware defaults (HLS/ormolu/hlint wired for
free), and it uses nixpkgs' **prebuilt** GHC so first builds are fast (no
building GHC from source). It's the current community default, so tutorials
match what we have.

**Considered and rejected:** *plain nixpkgs* (more hand-wiring — better learned
later, would distract from the modeling now) and *haskell.nix* (industrial
strength; heavier eval, wants its own binary cache, overkill for one package).
Not a one-way door — the flake is swappable later without touching any Haskell.

---

## D4 — Scope: conceptual boundaries & expansion roadmap

**Decision:** Fix what the prototype must cover to give a *fundamental*
understanding of Linux, what it deliberately excludes, and the order in which it
grows. Guiding altitude: **model the semantics that users and programs observe,
not the hardware mechanism or the implementation substrate.**

### Core (the prototype is "fundamentals-complete" when these hold)

The M0–M10 milestones in plan.md, **plus** four fundamentals folded into them:

- **Full process lifecycle** — `fork → exec → wait → exit`, parent pid (ppid),
  zombie **reaping** via `wait`/`waitpid`, and **orphan reparenting to init**.
  (Folded into M3 — a zombie you can't reap is a dead end.)
- **Current working directory** — per-process cwd, relative-path resolution,
  `cd`. (Folded into M3/M8.)
- **Environment + `PATH`** — per-process env, inherited across fork/exec, and
  exec resolving binaries via `$PATH`. (Folded into M3/M8; binaries stay Haskell
  functions, but the lookup is real.)
- **Directories as real inodes** — a directory is a file of name→inode entries;
  enables `.`/`..`, `readdir`, `mkdir`, and **hard links**. Highest-value single
  upgrade beyond the flat `Map Path Ino` of M1. (Scheduled first in Phase A.)

### Deliberately excluded (and why)

- **Virtual memory / paging / address spaces** — the substrate beneath the
  abstractions; not needed for the user-visible model, and its absence is what
  lets programs be plain Haskell functions.
- **The hardware syscall mechanism** (traps, rings, interrupts, context
  switches) — we model the *logical* boundary (the freer interpreter), not the
  trap.
- **Preemptive scheduling / true concurrency / SMP** — we use deterministic
  stepping to keep the core pure and property-testable. The single biggest
  deferral; a deliberate later leap (Phase C), not an oversight.
- **Threads** — with no memory model, a thread (a task sharing an address space)
  collapses into a process; nothing to model until a memory model exists.
- **Devices/drivers, block layer, page cache; the networking stack;
  namespaces/cgroups/capabilities/SELinux** — beyond the core's altitude or
  scheduled as later phases (below).

### Expansion roadmap (ordered by dependency + teaching value)

- **Phase A — finish the fundamentals:** real directories (dentries, `.`/`..`,
  `readdir`, hard links) → cwd + `cd` → process-lifecycle completeness → env +
  `PATH` exec.
- **Phase B — classic breadth:** signals + job control (SIGCHLD ties to `wait`)
  → symlinks → pipes/FIFOs as first-class inodes → `/proc` → `/dev` + device
  files.
- **Phase C — systems depth:** time/clock/`sleep` → scheduler → true
  concurrency/interleaving → mounts/VFS/multiple filesystems → networking
  (own sub-plan).
- **Phase D — modern Linux:** namespaces + cgroups → containers → capabilities
  → (only after a memory model exists) threads via `clone`, `mmap`, CoW fork.

Ordering rationale: dirs precede `PATH` exec; `/proc` needs processes + real
dirs; time precedes scheduling precedes preemption; containers need mounts +
processes; threads need a memory model that does not yet exist.

---

## D7 — Library choices

**Decision:** the project's non-`base` building blocks.

- **relude** as the standard library / prelude, swapped in **project-wide via
  cabal `mixins`** (`base hiding (Prelude)` + `relude (Relude as Prelude)`) — no
  per-module import. *Why:* batteries-included, steers away from partial
  functions (`head` & friends), and is `Text`-first — it re-exports `Text`,
  `Map`, `Set`, so we rarely import them by hand. **`NoImplicitPrelude` must
  stay OFF** — it cancels the mixins (they rely on relude *being* the implicit
  Prelude). *Considered:* `NoImplicitPrelude` + explicit `import Relude` — more
  explicit but more boilerplate; the user chose mixins.
- **text** (`Text`) instead of `String` **everywhere**. Requires
  `OverloadedStrings` (added to default-extensions) so `"..."` literals are
  `Text`. Convert to `String` only at library boundaries that demand it (e.g.
  optparse-applicative).
- **smallcheck** (with **hspec-smallcheck**) instead of QuickCheck for property
  tests. *Why:* exhaustive checking up to a small depth → minimal, deterministic
  counterexamples; an excellent fit for the small state spaces of an OS model.
  Types need `Serial` instances (generic default via `Generic`, or a hand-written
  bounded `series`). Cap depth if enumeration explodes rather than adding
  randomness.
- **optparse-applicative** for command-line parsing, in **two roles**: (1) the
  real `munix` binary's flags in `app/Main.hs` (normal `IO` use, M10); (2)
  *in-model* argv parsing for userland binaries (`ls -l`, `cat`) run **purely**
  via `execParserPure` (M8). Shell-line splitting (`|`, `>`, `<`) is *not* its
  job — that's hand-written shell grammar in M9.

### Extension baseline

A project-wide `default-extensions` set lives in the cabal `common-extensions`
stanza (full list in plan.md M0). Deliberate choices:

- **Modern records** — `DuplicateRecordFields` + `NoFieldSelectors` +
  `OverloadedRecordDot`: no selector functions, access via `p.pid`, field names
  may repeat. So model records **drop the `proc`/`inode`/`kernel` prefixes** and
  use dot access. (plan.md milestones still show prefixed names for readability;
  either style is fine.)
- **Enabled but not yet needed:** `TemplateHaskell`, `TypeData`, `TypeFamilies`,
  `OverloadedLabels`, `DeriveAnyClass`, `DerivingVia`, `FunctionalDependencies`.
  Nothing in M0–M10 uses them; they cost compile time and give harder type
  errors now. (`FunctionalDependencies` is only relevant to the *rejected*
  mtl-class approach from D2.) Safe to remove until a milestone earns them.

**Applies from:** M0 (relude/text/extension baseline in the cabal), M1
(smallcheck test-suite), M8/M9/M10 (optparse-applicative). Reflected throughout
plan.md.

---

## D8 — Syscall error contract: errno is an in-band result value

**Decision:** A fallible syscall reports failure **in its own result type** as
`Either Errno`, not by aborting the program. Total syscalls (e.g. `Getpid`)
return a bare value. Consequently the **interpreter is total** — it always
returns `(a, Kernel)`, with no outer `Either Errno`.

```haskell
data Syscall a where
  Open  :: Path -> Syscall (Either Errno Fd)
  Read  :: Path -> Syscall (Either Errno ByteString)
  Write :: Path -> ByteString -> Syscall (Either Errno ())
  Getpid ::                      Syscall Pid              -- total: no Either

runPure  :: Prog a -> Kernel -> (a, Kernel)              -- no outer Either
runTrace :: Prog a -> Kernel -> ([Text], (a, Kernel))
```

**Why:**
- **Faithful to Unix.** A real syscall returning `ENOENT` does not kill the
  process; it returns an error code the program *observes and branches on*
  (`if (fd < 0) …`). Modeling the error as a `Left` the continuation receives
  reproduces exactly that — the program decides what to do.
- **The motivating bug.** With `Read :: Path -> Syscall ByteString` there is no
  channel for failure, so an interpreter must invent a result (`k ""`). That
  makes **"file not found" indistinguishable from "read an empty file"** — a
  semantic collapse. `Either Errno` in the result removes the ambiguity.
- **Prerequisite for permissions (M7).** `EACCES` from a permission check needs
  somewhere to go. With bare results it has none; with result-`Either` it simply
  joins `ENOENT` as another `Left`. This decision unblocks M7 rather than
  deferring the problem to it.
- **Puts error *rendering* in userland, where Unix keeps it.** The kernel/
  interpreter returns an `Errno` value; turning it into `"cat: /x: No such file
  or directory"` is `strerror(3)`/`perror(3)` — a **userland** concern. So a
  `renderErrno :: Errno -> Text` helper lives with the M8 binaries, not in the
  interpreter, and the IO interpreter no longer prints errors itself.

**Two distinct notions of failure, kept separate:**
- **Syscall error** (this decision) — an in-band `Either Errno` the *program*
  sees. The normal case.
- **Kernel panic** — a genuine "can't happen" (corrupt fd table). Deliberately
  **not** modeled as the old outer `Either`; if ever needed it gets its own
  representation (a `Panic` type or bottom), so we never carry an `Either Errno`
  that is always `Right`.

**Considered and rejected:** keeping the interpreter's **outer `Either Errno`**
(short-circuit the whole program on any error). Rejected because it conflates
"this syscall failed" with "the program cannot continue" — real programs recover
from `ENOENT` constantly — and because an always-`Right` outer `Either` is
misleading noise once errors are in-band.

**Applies from:** M2 (GADT results + total interpreters). Fallible syscalls
added in M3–M7 (`Wait`→`ECHILD`, `Exec`→`ENOENT`, fd ops→`EBADF`,
`Setuid`→`EPERM`, permission checks→`EACCES`) each carry `Either Errno` by this
rule; `renderErrno` arrives with the M8 userland binaries.

---

## D9 — One interpreter (State + Writer via mtl); the rest are projections

**Decision:** Collapse the per-monad, hand-written interpreters into a **single**
interpreter. Every syscall's meaning lives in one `handle`, written in the most
general monad that carries what we need — **State** threads the kernel, **Writer**
accumulates the syscall trace — and `operational`'s `interpretWithMonad` walks the
program so we never hand-write the `view`/`:>>=` recursion again. The concrete
runners are projections of it.

```haskell
handle  :: (MonadState Kernel m, MonadWriter [Text] m) => Syscall a -> m a
runProg :: Prog a -> Kernel -> (a, Kernel, [Text])   -- the one real interpreter
runPure :: Prog a -> Kernel -> (a, Kernel)           -- = runProg, trace discarded
```

- `runProg` runs `handle` in `WriterT [Text] (State Kernel)`; it returns the
  result, the final kernel, **and** the trace (a free `strace`).
- `runPure` is `runProg` with the trace dropped — the property-test view.
- **`runIO` is deleted.** It was `runPure` in a monad whose `IO` it never used —
  redundant until a syscall needs a genuine real-world effect. It returns the day
  such a syscall exists (as `WriterT [Text] (StateT Kernel IO)` or similar), not
  before.

**Why:**
- The old `runPure`/`runIO`/`runTrace` differed *only* by target monad and were
  otherwise the same walk over the same four constructors. Writing it three times
  was duplication, not insight; adding a syscall meant editing three places.
- `runPure` and the trace are not independent: pure *is* trace-with-the-log-thrown-away.
  Deriving one from the other makes them agree **by construction** — they can
  never drift.
- One handler, one place to add a syscall.

**This does NOT reverse D2.** D2 rejected mtl for *representing programs* —
programs stay inert `operational` `Program` **data**, still inspectable, still
yielding many interpreters. mtl here structures only the **interpreter's target
monad** (`MonadState`/`MonadWriter` constraints on `handle`). "Program as data"
and "one program, many interpreters" are both intact; we just *generate* those
interpreters from one handler instead of transcribing each by hand.

**Trace is call-only; rendering stays in userland (D8).** The trace logs the call
and its path (`"Read /etc/hostname"`, matching the M2 checkpoint) via
`renderSyscall`/`renderPath`. It deliberately does **not** render results or turn
`Errno` into prose — that is `renderErrno`'s job in M8 userland (D8). (`show Errno`
already yields the symbolic `ENOENT` if a fuller trace is ever wanted.)

**Costs (accepted):**
- `runPure` allocates a `[Text]` trace it discards — negligible at this model's
  scale; re-split the interpreters only if a profile ever shows it (it won't at M2
  sizes).
- "Pure" now conceptually depends on the tracing interpreter — a one-line comment
  settles the double-take.
- `WriterT` over `[Text]` has the classic left-nested-append caveat; we use
  `Control.Monad.Writer.Strict` and would move to a difference list / `Seq` only
  if traces ever get long.

**Supersedes:** the three-interpreter sketch in D8 / plan M2 (`runPure`, `runIO`,
`runTrace` as separate hand-written walkers). `runTrace`'s old
`([Text], (a, Kernel))` shape is absorbed into `runProg`'s `(a, Kernel, [Text])`.

**Applies from:** M2. **Plan sync:** plan.md M2 (Step 2.3 interpreters) still
describes the three separate walkers and needs updating to match.

---

## Open decisions

- **D5 — scheduling/stepping model** (deterministic single-step vs. round-robin).
  Decide when Phase C begins; noted in plan.md M3.
- **D6 — directory representation** (when the flat `Map Path Ino` becomes real
  dentry-carrying inodes). Decide at the start of Phase A.
