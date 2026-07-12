module Munix.Syscall where

import Control.Monad.Operational (Program, singleton)
import Data.Text qualified as Text
import Munix.Base

-- the kernel/userspace contract
-- Function call across a protection boundary
type Syscall :: Type -> Type
data Syscall a where
  Open :: Path -> Syscall (Either Errno Fd)
  Read :: Path -> Syscall (Either Errno ByteString)
  Write :: Path -> ByteString -> Syscall (Either Errno ())
  Create :: Path -> ByteString -> Syscall (Either Errno ())

type Prog :: Type -> Type
type Prog a = Program Syscall a

sys :: Syscall a -> Prog a
sys = singleton

renderSyscall :: Syscall a -> Text
renderSyscall = \case
  Open path -> "Open " <> renderPath path
  Read path -> "Read " <> renderPath path
  Write path _ -> "Write " <> renderPath path
  Create path _ -> "Create " <> renderPath path

renderPath :: Path -> Text
renderPath (Path components) = "/" <> Text.intercalate "/" components
