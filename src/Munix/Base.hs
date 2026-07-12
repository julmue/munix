-- | Leaf types shared across the pure core.
--
-- These have no dependencies on other @Munix@ modules, which is the whole
-- point: both 'Munix.Syscall' and 'Munix.Kernel' import them, so neither has
-- to import the other. Keeping the vocabulary here is what lets the process
-- table (which puts a @Prog@ inside the @Kernel@) exist without an import cycle.
module Munix.Base
  ( Path (..),
    renderPath,
    Ino,
    Fd,
    Errno (..),
  )
where

import Data.Text qualified as Text

-- e.g. Path ["etc", "hostname"]
type Path :: Type
newtype Path = Path [Text] deriving (Show, Ord, Eq)

renderPath :: Path -> Text
renderPath (Path components) = "/" <> Text.intercalate "/" components

-- Inode number
-- A file's real identity (ls -i)
-- The inumber is the key and not part of the file
type Ino :: Type
type Ino = Int

-- File Descriptor
type Fd :: Type
type Fd = Int

-- Error Number
-- Kernel integer code identifying the specific error
-- The names "ENONET", ... are just defined constants in <errno.h>
type Errno :: Type
data Errno
  = ENOENT -- Error NO ENTry: "No such file or directory"
  | EEXIST -- Error, EXISTs: "File exists"
  | EISDIR -- Error, IS DIRectory: "Is a directory"
  deriving (Generic, Show, Ord, Eq)
