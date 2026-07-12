module Munix.Syscall where

import Control.Monad.Operational (Program, interpretWithMonad, singleton)
import Control.Monad.Writer.Strict (MonadWriter, runWriterT, tell)
import Data.Text qualified as Text
import Munix.Kernel

-- File Descriptor
type Fd :: Type
type Fd = Int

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

interpret ::
  (MonadState Kernel m, MonadWriter [Text] m) =>
  Syscall a ->
  m a
interpret syscall = do
  tell [renderSyscall syscall]
  case syscall of
    Open _ -> pure (Right 42) -- fd table arrives in M4; stub a descriptor for now
    Read path -> gets (mxReadFile path)
    Write path content -> commit (mxWriteFile path content)
    Create path content -> commit (mxCreateFile path content)

commit ::
  (MonadState Kernel m) =>
  (Kernel -> Either Errno Kernel) ->
  m (Either Errno ())
commit step = do
  kernel <- get
  case step kernel of
    Left err -> pure (Left err)
    Right kernel' -> put kernel' $> Right ()

runProg :: Prog a -> Kernel -> (a, Kernel, [Text])
runProg prog kernel =
  let ((a, trace), kernel') =
        runState (runWriterT (interpretWithMonad interpret prog)) kernel
   in (a, kernel', trace)

runPure :: Prog a -> Kernel -> (a, Kernel)
runPure prog kernel =
  let (a, kernel', _) = runProg prog kernel in (a, kernel')

renderSyscall :: Syscall a -> Text
renderSyscall = \case
  Open path -> "Open " <> renderPath path
  Read path -> "Read " <> renderPath path
  Write path _ -> "Write " <> renderPath path
  Create path _ -> "Create " <> renderPath path

renderPath :: Path -> Text
renderPath (Path components) = "/" <> Text.intercalate "/" components
