module Munix.Syscall
  ( Syscall (..),
    renderSyscall,
    Prog,
    sys,
  )
where

import Control.Monad.Operational (Program, singleton)
import Munix.Base

-- the kernel/userspace contract
-- Function call across a protection boundary
type Syscall :: Type -> Type
data Syscall a where
  Open :: Path -> Syscall (Either Errno Fd)
  Read :: Path -> Syscall (Either Errno ByteString)
  Write :: Path -> ByteString -> Syscall (Either Errno ())
  Create :: Path -> ByteString -> Syscall (Either Errno ())

renderSyscall :: Syscall a -> Text
renderSyscall = \case
  Open path -> "Open " <> renderPath path
  Read path -> "Read " <> renderPath path
  Write path _ -> "Write " <> renderPath path
  Create path _ -> "Create " <> renderPath path

type Prog :: Type -> Type
type Prog a = Program Syscall a

sys :: Syscall a -> Prog a
sys = singleton
