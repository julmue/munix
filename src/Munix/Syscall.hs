module Munix.Syscall where

import Control.Monad.Operational
import Munix.Kernel

-- File Descriptor
type Fd :: Type
type Fd = Int

-- the kernel/userspace contract
-- Function call across a protection boundary
type Syscall :: Type -> Type
data Syscall a where
  Open :: Path -> Syscall Fd
  Read :: Path -> Syscall ByteString
  Write :: Path -> ByteString -> Syscall ()
  Create :: Path -> ByteString -> Syscall ()

type Prog :: Type -> Type
type Prog a = Program Syscall a

sys :: Syscall a -> Prog a
sys = singleton

runPure :: Prog a -> Kernel -> Either Errno (a, Kernel)
runPure prog kernel = case view prog of
  Return a -> return (a, kernel)
  (Open path) :>>= k -> runPure (k 42) kernel -- stub for now
  (Read path) :>>= k -> do
    content <- mxReadFile path kernel
    runPure (k content) kernel
  (Write path content) :>>= k -> do
    kernel' <- mxWriteFile path content kernel
    runPure (k ()) kernel'
  (Create path content) :>>= k -> do
    kernel' <- mxCreateFile path content kernel
    runPure (k ()) kernel'
  

runIO :: Prog a -> StateT Kernel IO a
runIO = undefined

runTrace :: Prog a -> Kernel -> ([Text], Either Errno (a, Kernel))
runTrace = undefined

-- example programs
catHostname :: Prog ByteString
catHostname = sys (Read (Path ["etc", "hostname"]))
    
