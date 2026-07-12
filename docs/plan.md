# munix — build plan

A guided, lego-style plan for building **munix**, a model of Linux in Haskell.
You implement every step yourself; this document tells you *what* to build,
*why*, and *how to check it works*. Design rationale lives in
[decisions.md](./decisions.md).

## How to use this plan

- Work **top to bottom**. Each milestone stands on the ones before it.
- Every milestone ends with a **Checkpoint** — a concrete way to prove it works
  (a build, a REPL session, or a passing property). Don't move on until the
  checkpoint is green.
- Code shown for **infrastructure** (flake, cabal) is meant to be typed in and
  understood line by line. Code shown for the **model** is mostly *type
  signatures and shapes* — the implementations are yours to write. That's the
  point.
- When a milestone says **Decision**, that's a fork worth recording in
  `decisions.md` before you continue.
- `[ ]` boxes are for you to tick as you go.

---

# Milestone 0 — Project setup

**Goal:** a reproducible dev environment and a "hello world" that builds, runs,
formats, and lints. No model yet — just proof the machine works.

**Concepts:** Nix flakes, `nix develop`, cabal project layout, the `GHC2024`
language edition, `StrictData`.

### Step 0.1 — Initialise the repo

```sh
cd ~/repos/munix
git init
```

- [ ] `git init` done. (You already have `docs/`.)

### Step 0.2 — Write `flake.nix`

A flake declares **inputs** (pinned dependencies) and **outputs** (a dev shell,
a build, a runnable app). We use `flake-parts` (a tidy framework for writing
flakes) plus `haskell-flake` (which knows how to turn a `.cabal` file into all
of the above with almost no boilerplate).

Create `flake.nix`:

```nix
{
  description = "munix — a model of Linux, built in Haskell";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
    haskell-flake.url = "github:srid/haskell-flake";
  };

  outputs =
    inputs@{ flake-parts, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ];
      imports = [ inputs.haskell-flake.flakeModule ];

      perSystem =
        { self', pkgs, ... }:
        {
          # haskell-flake auto-discovers ./munix.cabal and builds it.
          haskellProjects.default = {
            # GHC 9.10.3 = nixpkgs default, so HLS/ormolu/hlint are prebuilt
            # & cached. Supports the GHC2024 language edition.
            basePackages = pkgs.haskell.packages.ghc910;

            devShell = {
              # cabal-install + HLS are added automatically; add the rest.
              tools = _hp: { inherit (pkgs) ormolu hlint ghcid; };
              hlsCheck.enable = false;
            };
          };

          packages.default = self'.packages.munix;
        };
    };
}
```

**What each part does:**
- `inputs` pins nixpkgs and the two helper flakes. `nix flake update` refreshes
  the `flake.lock` that records exact versions.
- `flake-parts.lib.mkFlake` builds the flake; `systems` lists the platforms it
  works on; `imports` pulls in haskell-flake's machinery.
- `haskellProjects.default` is where haskell-flake looks. `basePackages` pins
  the compiler; `devShell.tools` adds extra binaries to `nix develop`.

- [ ] `flake.nix` written and understood.

### Step 0.3 — Write `munix.cabal`

cabal is Haskell's build/package description. haskell-flake discovers this file
automatically. This is where `GHC2024` and `StrictData` become project-wide.

```cabal
cabal-version: 3.4
name:          munix
version:       0.1.0.0
synopsis:      A model of Linux, built in Haskell
build-type:    Simple

-- Language + extensions shared by every stanza (see D7).
common common-extensions
  default-language:   GHC2024
  default-extensions:
    DeriveAnyClass
    DerivingVia
    DuplicateRecordFields
    FunctionalDependencies
    NoFieldSelectors
    OverloadedLabels
    OverloadedRecordDot
    OverloadedStrings
    PartialTypeSignatures
    StrictData
    TemplateHaskell
    TypeData
    TypeFamilies

-- Warnings + deps shared by every stanza. New deps get added here (or per
-- target) as later milestones need them.
common common-options
  ghc-options:   -Wall -Wcompat -Wredundant-constraints
  build-depends:
      base >=4.20 && <5
    , relude
    , text
  -- Make relude the *implicit* Prelude project-wide (D7): no per-module
  -- `import Relude`. (Do NOT also set NoImplicitPrelude — it defeats this.)
  mixins:
      base hiding (Prelude)
    , relude (Relude as Prelude)

library
  import:          common-extensions, common-options
  hs-source-dirs:  src
  exposed-modules: Munix

executable munix
  import:         common-extensions, common-options
  hs-source-dirs: app
  main-is:        Main.hs
  build-depends:  munix
```

**Why it's shaped this way:**
- `default-language: GHC2024` turns on the modern extension bundle (GADTs,
  `DerivingStrategies`, `LambdaCase`, … already on — no need to list them).
- The **`mixins`** lines make **relude** the *implicit* Prelude across the whole
  package (D7) — no per-module `import Relude`. relude re-exports `Text`, `Map`,
  `Set`, and steers you off partial functions. (Because of this, `NoImplicitPrelude`
  is deliberately **not** in the extension list — it would cancel the mixins.)
- **Modern records trio** — `DuplicateRecordFields` + `NoFieldSelectors` +
  `OverloadedRecordDot`: no auto-generated selector functions; access fields as
  `p.pid`, and field names may repeat across records. So you can **drop the
  `proc`/`inode`/`kernel` prefixes** the later milestones show (`procPid` →
  `pid`, read as `p.pid`).
- `OverloadedStrings` makes `"..."` literals `Text` (we use `Text`, not
  `String`, everywhere — D7). With Text-first code this is effectively required.
- `StrictData`: strict *fields*, not strict *evaluation*.
- `TemplateHaskell`, `TypeData`, `TypeFamilies`, `OverloadedLabels` are enabled
  up front but **nothing in M0–M10 needs them** — they cost compile time /
  harder errors now. Fine to delete from this list until a milestone reaches for
  them (see D7's note).
- `-Wall -Wcompat` keeps warnings loud; treat them as errors in your head. Note
  `PartialTypeSignatures` will warn on every `_` in a signature — expected.
- Two `common` stanzas keep the noise in one place; every target imports both.

- [ ] `munix.cabal` written.

### Step 0.4 — Write `cabal.project`

```
packages:
  .
```

Write it on two lines like this, **not** as `packages: .`. Both are valid
cabal, but haskell-flake parses `cabal.project` with its own limited parser to
auto-discover packages, and that parser requires `packages:` followed by a
newline and then indented entries (see haskell-flake #307). The one-line form
fails `nix flake check` with `expected string 'packages:\n'`.

- [ ] done.

### Step 0.5 — Write the placeholder modules

`src/Munix.hs`:

```haskell
module Munix (banner) where

-- relude is the implicit Prelude (via mixins), so `Text`/`putTextLn` are in
-- scope with no import; the literal is Text thanks to OverloadedStrings.
banner :: Text
banner = "munix: nothing modeled yet — see docs/plan.md"
```

`app/Main.hs`:

```haskell
module Main (main) where

import Munix (banner)

main :: IO ()
main = putTextLn banner   -- relude's Text-aware putStrLn (implicit Prelude)
```

- [ ] both written. (These get replaced in Milestone 1.)

### Step 0.6 — Write `.gitignore` and `.hlint.yaml`

`.gitignore`:

```
dist-newstyle/
result
result-*
.direnv/
```

`.hlint.yaml`:

```yaml
- arguments: [--color]
```

- [ ] both written.

### Step 0.7 — Verify the toolchain

```sh
nix develop          # first run downloads GHC 9.10.3 + tools; be patient
# now inside the dev shell:
cabal build          # compiles the library + executable
cabal run munix      # prints the banner
ormolu --mode check $(find src app -name '*.hs')   # formatting
hlint src app        # linting
```

Also confirm the whole thing builds through Nix (not just cabal):

```sh
nix run .            # should print the banner
```

- [ ] `nix develop` drops you into a shell with `ghc`, `cabal`, `haskell-language-server`, `ormolu`, `hlint`, `ghcid`.
- [ ] `cabal run munix` prints the banner.
- [ ] `nix run .` prints the banner.
- [ ] Open `src/Munix.hs` in your editor and confirm **LSP** works (hover, types).

> **Checkpoint 0:** `nix run .` prints the banner and your editor shows types on
> hover. The machine works. Commit it.

---

# Milestone 1 — The kernel state & a filesystem (pure core)

**Goal:** the first bricks of the pure core — a `Kernel` state holding a
filesystem, plus pure transition functions to create/read/write files. **No
processes, no fds, no freer machinery yet.** Just data and pure functions.

**Concepts:** kernel state as a record, the filesystem as a tree of inodes,
syscalls-as-pure-functions returning `Either Error`.

### Step 1.1 — Model the data

Create `src/Munix/Kernel.hs` (add `Munix.Kernel` to `exposed-modules`). Define,
roughly:

```haskell
newtype Path = Path [Text]          -- e.g. Path ["etc","hostname"]
type Ino  = Int                     -- inode number

data Inode = Inode
  { inodeContent :: ByteString      -- for now: a regular file's bytes
  }

data Kernel = Kernel
  { kernelInodes :: Map Ino Inode
  , kernelTree   :: Map Path Ino    -- name resolution: path -> inode
  , kernelNextIno :: Ino
  }
```

Hints:
- `Text`, `Map`, `Set` come from relude already. relude also re-exports the
  `ByteString` *type*, but still list `bytestring` in `build-depends` — you
  import its functions directly, so it must be a direct dependency.
  `containers`/`text` are pulled in transitively by relude, but list any package
  you import directly.
- Keep it deliberately naive: a flat `Map Path Ino` instead of a real directory
  tree. You'll upgrade it when directories earn their place (D6, Phase A).
- `emptyKernel :: Kernel` and maybe a `bootKernel :: Kernel` that seeds a couple
  of files (`/etc/hostname`) so there's something to read.

### Step 1.2 — The first "syscalls" as pure functions

Signatures to implement (names mirror Linux, types are pure):

```haskell
data Errno = ENOENT | EEXIST | EISDIR          -- grow as needed

createFile :: Path -> ByteString -> Kernel -> Either Errno Kernel
readFile'  :: Path -> Kernel -> Either Errno ByteString
writeFile' :: Path -> ByteString -> Kernel -> Either Errno Kernel
```

- These are the *seeds* of syscalls. In Milestone 2 you'll reify them as a
  `Syscall` GADT and run them through an interpreter; for now they're plain
  functions so you can nail the state modeling first.

### Step 1.3 — Property tests (smallcheck)

Set up an hspec + **smallcheck** test-suite (D7 — smallcheck checks *all* values
up to a small depth, so counterexamples are minimal and deterministic; a great
fit for small OS state spaces). Add to `munix.cabal`:

```cabal
test-suite munix-test
  import:         common-extensions, common-options
  type:           exitcode-stdio-1.0
  hs-source-dirs: test
  main-is:        Main.hs
  build-depends:  munix, hspec, hspec-smallcheck, smallcheck
```

To let smallcheck enumerate your types, give them `Serial` instances. Derive via
`Generic` where you can (smallcheck supports a generic default `series`), and
hand-write a small `series` for anything exotic (or `newtype`-wrap to bound the
space — e.g. small paths, short `ByteString`s):

```haskell
deriving stock instance Generic Path
instance Monad m => Serial m Path      -- generic default
```

> **Gotcha:** smallcheck only ships `Serial` instances for base types (lists,
> `Char`, `Int`, …) — **not** `Text` or `ByteString`, and relude doesn't add
> them. So the generic default above won't resolve until you hand-write those
> yourself, e.g. bound them small:
>
> ```haskell
> instance Monad m => Serial m Text where
>   series = T.pack . take 3 <$> series
> ```
>
> Do the same for `ByteString`. This is the first thing you'll hit at
> Checkpoint 1.

Write properties (in hspec, via `Test.Hspec.SmallCheck`'s `property`):
- `readFile' p (createFile p bs k)` yields `Right bs`.
- `readFile'` on a missing path yields `Left ENOENT`.
- `createFile` on an existing path yields `Left EEXIST`.
- write-then-read round-trips: reading after `writeFile' p bs` returns `bs`.

Run with `cabal test`. If the enumeration explodes, cap the depth
(`smallCheckDepth`) or shrink your `Serial` instances rather than reaching for
randomness.

> **Checkpoint 1:** `cabal test` is green, and in `ghci` (`cabal repl`) you can
> `readFile' (Path ["etc","hostname"]) bootKernel` and get `Right "munix\n"`.
> The pure core exists. Commit.

**Decision to record (D6):** how paths and directories are modeled. The flat
`Map Path Ino` is a deliberate stand-in. The **highest-value Phase-A upgrade** is
making a directory a real inode whose contents are name→inode entries — that's
what makes `.`/`..`, `readdir`, `mkdir`, and **hard links** (two names, one
inode) fall out naturally, and it's where a file-*type* tag (regular / directory
/ …) enters `Inode`. Don't over-engineer it now; just know this is the first
thing Phase A replaces. Record the switch as D6 in decisions.md.

---

# Milestone 2 — Syscalls as data + the freer program monad

**Goal:** make good on decision D2. Turn the pure functions from M1 into a
`Syscall` GADT, represent programs as a **freer monad** over it, and write
**multiple interpreters** for the same program (pure, IO, tracing).

**Concepts:** GADTs, the `operational` package's `Program`, interpreters.

### Step 2.1 — The syscall GADT

Add `operational` to `build-depends`. In `src/Munix/Syscall.hs`:

```haskell
data Syscall a where
  Open  :: Path -> Syscall (Either Errno Fd)   -- (Fd comes properly in M4; stub for now)
  Read  :: Path -> Syscall (Either Errno ByteString)
  Write :: Path -> ByteString -> Syscall (Either Errno ())
  Create:: Path -> ByteString -> Syscall (Either Errno ())
```

Each constructor declares its **own result type** — that's what a plain sum type
can't do, and why we need the GADT (see D2).

**Errors are in-band result values, not interpreter short-circuits (D8).** A
fallible syscall carries `Either Errno` in its *result*, so a `Left` is handed
back to the program (which branches on it, like `if (fd < 0) …` in C) rather
than aborting the whole program. This is why `Read`'s result is `Either Errno
ByteString` and not a bare `ByteString`: a bare result forces an interpreter to
invent bytes on failure (`k ""`), collapsing "file not found" into "empty file."
A total syscall (`Getpid`, M3) keeps a bare result — only fallible ones get the
`Either`.

### Step 2.2 — Programs as data

```haskell
import Control.Monad.Operational (Program, singleton, ...)

type Prog a = Program Syscall a

sys :: Syscall a -> Prog a
sys = singleton
```

Now a program is an inert value:

```haskell
catHostname :: Prog ByteString
catHostname = sys (Read (Path ["etc","hostname"]))
```

### Step 2.3 — Interpreters (the payoff)

Write at least two, ideally three. Same `Prog`, different meanings:

```haskell
-- Pure: run against Kernel state, for tests. No IO.
runPure  :: Prog a -> Kernel -> (a, Kernel)

-- IO: actually print/act, for the sim.
runIO    :: Prog a -> StateT Kernel IO a

-- Tracing: log every syscall as it runs (free `strace`).
runTrace :: Prog a -> Kernel -> ([Text], (a, Kernel))
```

Each interpreter walks the program with `viewT`/`view` from `operational`,
matching on the `Syscall` GADT and dispatching to the M1 transition functions.

**No outer `Either Errno` on the interpreters (D8).** Because errors now ride in
the *syscall results*, the interpreter never fails as a whole — it always
returns `(a, Kernel)`. The M1 functions' `Either Errno` flows straight into the
result the continuation receives (e.g. `gets (mxReadFile path)` *is* the `Read`
result), so there's nothing to invent and nothing to short-circuit. Rendering an
`Errno` into a human message is deliberately left to userland (M8), not done
here.

> **Checkpoint 2:** the *same* `catHostname :: Prog (Either Errno ByteString)`
> value, run through `runPure` gives `(Right "munix\n", _)` — the `Right` is
> *inside* the program's value now, not an interpreter verdict — and through
> `runTrace` also yields a log like `["Read /etc/hostname"]`. One program, many
> interpreters — commit.

---

# Milestone 3 — Processes

**Goal:** introduce PIDs and a process table; model `fork`/`exec`/`exit`/`wait`
as **state transitions on the process table**. Programs now run *as* a process.

**Concepts:** process table, PIDs, process state, the init process (pid 1),
orphan reparenting, cwd & relative paths.

## Where everything lives (read this first)

The M2→M3 refactor split the core into four modules with a **one-way** import
graph. M3 slots into it cleanly — *each new piece has exactly one home*:

```
Munix.Base ──────────▶ Munix.Syscall ─────┐
   (leaf types)                            │
        ▲                                  ▼
        └──── Munix.Kernel ◀── Munix.Process
                    ▲                      │
                    └── Munix.Interpreter ◀┘
```

| What you add | Module | Why there |
|---|---|---|
| `Pid` | `Munix.Base` | a leaf type, like `Ino`/`Fd`; depends on nothing |
| `ExitCode` | *(reuse relude's)* | `System.Exit.ExitCode` is re-exported by relude — don't redefine it |
| `ProcState`, `Process` | **`Munix.Process`** *(new module)* | `Process` holds a `Prog ()`, so it must import `Munix.Syscall`; that's exactly why it can't live in `Munix.Kernel` |
| `procs`/`nextPid`/`current` fields on `Kernel`; the `mx*` process transitions | `Munix.Kernel` | the process table *is* kernel state; transitions stay pure here, next to `mxCreateFile` |
| `Fork`/`Exec`/`Exit`/`Wait`/`Getpid`/`Chdir` constructors; their `renderSyscall` cases; the `sys` smart-constructors | `Munix.Syscall` | the syscall vocabulary and its renderer |
| dispatch of the new syscalls | `Munix.Interpreter` | the only module that sees *both* `Syscall` and `Kernel` |

**This milestone is where the refactor pays off.** `Munix.Kernel` now imports
`Munix.Process` (for the `procs` field), and that is only legal because
`Process → Syscall → Base` no longer loops back to `Kernel`. Record the split
itself as **D10** in `decisions.md` (the cycle-break is the rationale) before you
build on it.

### Step 3.1 — `Pid` (in `Munix.Base`)

```haskell
type Pid :: Type
type Pid = Int
```

For exit codes, **reuse the standard `ExitCode`** (`ExitSuccess | ExitFailure
Int`, which relude re-exports from `System.Exit`) rather than rolling your own —
userland binaries (M8) and `main` (M10) will want the standard type anyway.

### Step 3.2 — the `Process` type (new module `Munix.Process`)

Add `Munix.Process` to `exposed-modules`. It imports `Munix.Base` (for `Pid`,
`Path`) and `Munix.Syscall` (for `Prog`):

```haskell
data ProcState = Running | Zombie ExitCode
  deriving (Generic, Show, Eq)

data Process = Process
  { pid   :: Pid
  , ppid  :: Pid               -- parent (for reaping & reparenting)
  , prog  :: Prog ()           -- what it's executing
  , state :: ProcState
  , cwd   :: Path              -- current working directory (see 3.6)
  , env   :: Map Text Text     -- environment; inherited across fork/exec
  }
```

Field names are **unprefixed** to match the house style (`NoFieldSelectors` +
`OverloadedRecordDot`, M0): read them as `p.pid`, `p.cwd`. `DuplicateRecordFields`
lets `pid` coexist with any other record that later wants a `pid` field.

> **Gotcha — `Process` can't fully derive `Eq`/`Show`.** `Prog ()` is a
> program (a function-like value), so it has no `Eq`/`Show`. Either derive
> nothing on `Process`, or hand-write a `Show` that elides `prog`. This is the
> first core type you can't compare structurally — write your 3.7 tests to assert
> on the *observable* fields (`pid`, `ppid`, `state`, `cwd`, `env`), never the
> whole record.

### Step 3.3 — extend `Kernel` and add the transitions (`Munix.Kernel`)

Extend the record. `Munix.Kernel` now imports `Munix.Process` (for `Process`)
and `Munix.Syscall` (for `Prog`, named by `fork`/`exec`):

```haskell
data Kernel = Kernel
  { inodes  :: Map Ino Inode
  , tree    :: Map Path Ino
  , nextIno :: Ino
  , procs   :: Map Pid Process   -- NEW: the process table
  , nextPid :: Pid               -- NEW: monotonic pid counter
  , current :: Pid               -- NEW: who is running now (see 3.5 / D5)
  }
```

Seed **init as pid 1** in `bootKernel` (state `Running`, `ppid` 1, `cwd`
`Path []`) — it's the process every orphan reparents to, and `current`'s initial
value.

Write the process transitions as **pure functions** in the `mx*` style. They take
the **acting pid explicitly**, so the pure core stays independent of *how* a
process gets scheduled (that's D5):

```haskell
mxFork  :: Pid -> Kernel -> (Pid, Kernel)                        -- child copies cwd/env/prog; ppid = parent
mxExec  :: Pid -> Prog () -> Kernel -> Either Errno Kernel       -- replace the acting proc's `prog`
mxExit  :: Pid -> ExitCode -> Kernel -> Kernel                   -- mark Zombie; reparent its children to pid 1
mxWait  :: Pid -> Kernel -> Either Errno (Pid, ExitCode, Kernel) -- reap one Zombie child; ECHILD if none
mxChdir :: Pid -> Path -> Kernel -> Either Errno Kernel          -- set the acting proc's cwd
```

**The full lifecycle is the point.** Model the whole `fork → exec → wait → exit`
cycle, not just the pieces:
- **`wait`/reaping** — `mxWait` finds a child in state `Zombie`, returns its exit
  code, and *removes* it from `procs`. A zombie no one reaps must stay a zombie
  (that's the teaching point — don't auto-clean them).
- **Orphan reparenting** — `mxExit` on a process with live children must set each
  surviving child's `ppid` to `1` as it marks the exiter a `Zombie`, so init can
  reap them. This is why init is special.

> `mxExec`'s `ENOENT` branch is a placeholder in M3 — there's nothing to look up
> yet, so exec always succeeds. It becomes real in M8, when `exec` resolves a name
> via `$PATH`. Keep the `Either Errno` result *now* so the signature never changes
> (D8).

### Step 3.4 — the new syscalls (`Munix.Syscall`)

Add constructors to the GADT, following the **D8 rule** — fallible ones carry
`Either Errno`, total ones stay bare:

```haskell
Getpid ::             Syscall Pid                            -- total
Fork   ::             Syscall Pid                            -- total (never fails in our model)
Chdir  :: Path     -> Syscall (Either Errno ())             -- fallible: ENOENT
Wait   ::             Syscall (Either Errno (Pid, ExitCode)) -- fallible: ECHILD
Exec   :: Prog ()  -> Syscall (Either Errno ())             -- fallible: ENOENT (see 3.3)
Exit   :: ExitCode -> Syscall a                             -- never returns to caller
```

Two constructors return **abnormally**, and the interpreter (3.5) — not the
program's continuation — handles them:
- `Exit` never comes back at all; its result type `a` is a free variable
  precisely because no value is ever handed to the caller.
- `Exec` on **success** doesn't return either (the new image runs instead); only
  its **failure** (`Left ENOENT`) flows back. Model success as "install the new
  `prog`, discard the current continuation."

Because these constructors reach only `Pid` / `ExitCode` / `Prog` — all in
`Munix.Base`, relude, or `Munix.Syscall` itself — **`Munix.Syscall` still does not
import `Munix.Kernel`.** The layering from the refactor holds.

Extend `renderSyscall` with a case per new constructor; `-Wincomplete-patterns`
will *make* you, which is the safety you want from a total renderer. Add the
`sys` smart-constructors userland will call:

```haskell
getpid :: Prog Pid
fork   :: Prog Pid
exit   :: ExitCode -> Prog a
wait   :: Prog (Either Errno (Pid, ExitCode))
chdir  :: Path -> Prog (Either Errno ())
-- each is just `sys (Constructor …)`
```

### Step 3.5 — interpret them (`Munix.Interpreter`)

Extend `interpret` with a case per new syscall, dispatching to the 3.3
transitions (again `-Wincomplete-patterns` forces completeness).

**The crux: the interpreter must know the *acting* pid.** `Getpid`/`Fork`/`Exit`/
`Wait`/`Chdir` all act on "the calling process," but the M2 interpreter has no
such notion. Read it from `current` in the `Kernel` and thread it in:
`gets (.current) >>= \me -> ... mxFork me`, etc.

`Exit` and a successful `Exec` are the special cases — they must **not** run the
syscall's continuation. `interpretWithMonad` always threads the continuation for
you, so this is the point where you likely drop to `operational`'s `viewT`/`view`
to walk the program stepwise and *choose* whether to continue. **That inspection
seam is also where scheduling lives (D5):** advancing `current` to the next
runnable process and stepping its `prog` one syscall at a time.

### Step 3.6 — cwd & relative paths (`Munix.Kernel`)

`cwd` makes relative resolution real. Add a resolver and route every path-taking
syscall through it:

```haskell
resolve :: Pid -> Path -> Kernel -> Path   -- absolute Path passes through; relative is (proc's cwd) <> it
```

An absolute path (`/etc/hostname`) resolves from root; a relative one
(`etc/hostname`) resolves from the acting process's `cwd`. `Chdir` is what the
shell's `cd` calls in M9. (With the flat `Map Path Ino` from M1 this is
list-concatenation for now; it gets principled once real directories land in
Phase A / D6.)

### Step 3.7 — verify (tests import `Munix.Kernel` + `Munix.Process`)

Test the **pure transitions** directly — no interpreter needed. Assert on
observable fields (see 3.2's gotcha), not whole `Process` values:
- `mxFork`: child gets a fresh pid, `child.ppid == parent`, `procs` grows by one,
  and the child inherits the parent's `cwd` + `env`.
- `mxWait` on a `Zombie` child returns its exit code **and shrinks `procs` by
  one**; `mxWait` with no children is `Left ECHILD`.
- `mxExit` on a parent with live children reparents each survivor's `ppid` to `1`.
- `resolve`: `etc/x` under `cwd = /home` gives `/home/etc/x`; an absolute
  `/etc/x` is returned unchanged.

Plus a REPL demo: `bootKernel.procs` has init at pid 1; fork a child; show the
table.

> **Checkpoint 3:** in `cabal repl` you can `mxFork 1 bootKernel`, see a pid-2
> child with `ppid = 1`, `mxExit 2 ExitSuccess` it, then `mxWait 1` and get the
> exit code back with the child gone from `procs`. The lifecycle closes. Commit.

**Decision (D5):** scheduling/stepping model. Cooperative single-step vs.
round-robin? A `current :: Pid` field (3.5) plus a driver that picks the next
runnable process and steps its `prog` one syscall at a time is the minimal,
deterministic, testable choice — and it's the exact seam where true concurrency
(Phase C) later plugs in. Record which you pick and why.

---

# Milestone 4 — File descriptors

**Goal:** the indirection that makes "everything is a file" work. A process
holds a table of **fds**; each fd points into a kernel **open-file table**; each
open-file entry points at an inode with an offset.

**Concepts:** per-process fd table → open file description → inode; `open`
returns the lowest free fd; `close` frees it.

Shapes:

```haskell
type Fd = Int
data OpenFile = OpenFile { ofIno :: Ino, ofOffset :: Int, ofFlags :: ... }
-- process gains:  procFds :: Map Fd OfdId
-- kernel gains:   kernelOpenFiles :: Map OfdId OpenFile
```

Now `Open`/`Read`/`Write`/`Close` operate on **fds**, not paths — reimplement
the M2 syscalls accordingly. `Read` advances the offset.

**Verify:** "the fd returned by `open` is the lowest unused one"; "`close` then
`open` reuses the fd"; "two `open`s of the same file get independent offsets".

> **Checkpoint 4:** you can, in a program, `open` a file, `read` it in two
> chunks (offset advances), and `close` it — through the pure interpreter.

---

# Milestone 5 — Streams (stdin/stdout/stderr)

**Goal:** wire fds 0/1/2 to something. A process starts with three standard
streams; `write 1 bs` goes to stdout.

**Concepts:** standard streams as pre-opened fds; a "sink/source" that a stream
is attached to (a file, an in-memory buffer, or — in the IO interpreter — the
real terminal).

**Verify:** a program that `write`s to fd 1; the pure interpreter captures it
into a buffer you can assert on; the IO interpreter prints it.

---

# Milestone 6 — Users & groups

**Goal:** identity. Each process carries a uid/gid; the kernel knows about
users and groups.

**Concepts:** uid/gid, the current process credentials, a users/groups table,
root (uid 0).

Shapes: `data Creds = Creds { credUid :: Uid, credGid :: Gid }`, attached to
each `Process`; `kernelUsers :: Map Uid User`, etc. Syscalls: `Getuid`,
`Setuid` (root-only — foreshadows M7).

**Verify:** "non-root `setuid` fails"; "a forked child inherits its parent's
creds".

---

# Milestone 7 — Permissions

**Goal:** enforcement. Inodes get owner/group/mode bits; syscall handlers check
the acting process's creds against them **before** acting.

**Concepts:** mode bits (rwx for user/group/other), permission checks inside the
interpreter, root bypass.

Extend `Inode` with `inodeOwner :: Uid`, `inodeGroup :: Gid`, `inodeMode ::
Mode`. Add the check to `Read`/`Write`/`Open`. New errno: `EACCES`.

No new machinery is needed to *report* it: by D8 those syscalls already return
`Either Errno`, so a failed permission check just yields `Left EACCES` alongside
the existing `Left ENOENT`. (This is the payoff of making the error contract
in-band back in M2 — permissions slot in without reshaping any signatures.)

**Verify:** "a process without read permission gets `EACCES`"; "root bypasses
the check"; "chmod changes what's permitted".

> **Checkpoint 7:** the kernel now refuses operations by permission, and your
> properties prove the check is enforced consistently across syscalls.

---

# Milestone 8 — Programs (userland binaries)

**Goal:** write actual little programs — `echo`, `cat`, `ls`, `whoami` — each a
`Prog` written **against the syscall interface only** (they never touch `Kernel`
directly). A registry maps a name to a program.

**Concepts:** userland vs kernel (enforced by types — programs are just `Prog`s),
argv, **env**, exit codes, and how `exec` finds a binary via **`$PATH`**.

Shapes: `type Binary = [Text] -> Prog ExitCode`; a registry `Map Text Binary`.

**Binaries branch on syscall errors (D8), and error *rendering* lives here.**
Because a fallible syscall returns `Either Errno` (D8), a binary handles failure
itself: `cat` on a `Read` that returns `Left ENOENT` writes `cat: /x: No such
file or directory` to stderr (fd 2) and returns a non-zero `ExitCode`; on `Right
bs` it writes the bytes and exits 0. That is real `cat`. This is where a
`renderErrno :: Errno -> Text` helper belongs — it is `strerror(3)`/`perror(3)`,
a **userland** concern, *not* something the kernel or the interpreter does. (Do
not print errors inside the IO interpreter; hand the `Either` to the program and
let the program decide.)

**Parse argv with optparse-applicative (D7).** Even inside the model, each binary
should parse its `[Text]` argv with an `optparse-applicative` `Parser`, run
purely via `execParserPure` (no `IO`, no process exit — inspect the `ParserResult`
and map failure to an exit code). This gives `ls`/`cat` real flags (`ls -l`) for
free and keeps parsing out of the interpreter. Add `optparse-applicative` to
`build-depends`; convert `Text`↔`String` at the boundary (optparse works on
`String`).

**Make `PATH` real, not skipped.** The registry is fine for *what a binary does*,
but don't let it hide *how a binary is found*. Model an executable as a file on
the filesystem (e.g. `/bin/cat`) whose "contents" name a registry entry, and
have `exec` resolve a bare name (`cat`) by searching the directories in the
process's `PATH` env var — exactly what a real shell does. This keeps binaries as
Haskell functions while making lookup faithful. (Depends on real directories from
Phase A; until then, resolve against a flat `/bin`.)

**Verify:** `runPure (cat ["/etc/hostname"]) bootKernel` produces the file's
bytes on the stdout buffer and exit code 0; "`exec \"cat\"` with `/bin` on
`PATH` finds it; with an empty `PATH` it fails with `ENOENT`".

---

# Milestone 9 — Shell, CLI parsing & pipelines

**Goal:** a shell — itself just a userland program — that reads a command line,
parses it, forks/execs the named binary, and wires streams together for pipes
(`a | b`) and redirection (`>`, `<`).

**Concepts:** tokenizing a command line, `fork`+`exec`, connecting one process's
fd 1 to another's fd 0 (a pipe), redirection to files.

The shell splits a line into words + operators (`|`, `>`, `<`) itself — that's
shell grammar, not flag parsing, so hand-write it (or a tiny parser). The
per-binary flag parsing is optparse-applicative's job (M8); keep the two layers
separate.

**Verify:** `echo hi | cat` produces `hi`; `echo hi > /tmp/f` then `cat /tmp/f`
round-trips — all through the pure interpreter first.

---

# Milestone 10 — The interactive simulation

**Goal:** make good on D1. A `main`/REPL that boots a kernel, runs the shell
under the **IO interpreter**, and lets you type commands at a real prompt.

**Concepts:** the driver loop, the IO interpreter driving real terminal IO,
`nix run` launching a tiny OS you can talk to.

The real `munix` binary's own flags (e.g. `--boot-script FILE`, `--quiet`) are
parsed here with `optparse-applicative` in `app/Main.hs` — its normal, `IO`-side
use, distinct from the in-model argv parsing of M8.

**Verify:**

```
$ nix run .
munix> ls /
etc  tmp
munix> cat /etc/hostname
munix
munix> echo hi | cat
hi
```

> **Checkpoint 10:** you're typing at your own model of Linux, and every command
> is a pure `Prog` underneath — testable in isolation. That's the whole design
> paying off.

---

# Beyond — the phased roadmap

Once Milestone 10 plus the Phase-A fundamentals are done, the prototype is
"fundamentals-complete." Expansion is planned as ordered phases in
[decisions.md — D4](./decisions.md) (the single source of truth for scope and
ordering). In brief:

- **Phase A — finish the fundamentals:** real directories (dentries, `.`/`..`,
  `readdir`, hard links) → cwd + `cd` → process-lifecycle completeness → env +
  `PATH` exec. *(cwd, lifecycle and PATH are already seeded into M3/M8 above;
  real directories is D6.)*
- **Phase B — classic breadth:** signals + job control → symlinks →
  pipes/FIFOs as first-class inodes → `/proc` → `/dev` + device files.
- **Phase C — systems depth:** time/clock/`sleep` → scheduler → true
  concurrency/interleaving → mounts/VFS → networking (own sub-plan).
- **Phase D — modern Linux:** namespaces + cgroups → containers → capabilities
  → threads (`clone`, `mmap`, CoW fork) once a memory model exists.

Deliberately **out of scope** (and why): virtual memory, the hardware syscall
mechanism, preemptive scheduling, threads without a memory model — see D4.
Pick one item at a time and record each as its own decision.
