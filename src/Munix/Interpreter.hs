-- | Interpreters for 'Prog' — the one place that marries syscall *vocabulary*
-- ('Munix.Syscall') to kernel *state* ('Munix.Kernel'), so it sits at the top
-- of the module DAG and imports both. Keeping it separate is what lets
-- 'Munix.Syscall' depend only on 'Munix.Types'.
module Munix.Interpreter
  ( runProg,
    runPure,
  )
where

import Control.Monad.Operational (interpretWithMonad)
import Control.Monad.Writer.Strict (MonadWriter, runWriterT, tell)
import Munix.Base
import Munix.Kernel
import Munix.Syscall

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
