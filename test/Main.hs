-- Orphan Serial instances live here on purpose: the library must not depend on
-- smallcheck (test machinery must not leak into Munix.Kernel), so we enumerate
-- its exported types from the test suite instead.
{-# OPTIONS_GHC -Wno-orphans #-}

module Main (main) where

import Data.ByteString.Char8 qualified as BS
import Data.Text qualified as T
import Munix.Kernel
import Munix.Types
import Test.Hspec (Spec, describe, hspec, it)
import Test.Hspec.SmallCheck (property)
import Test.SmallCheck (changeDepth)
import Test.SmallCheck.Series (Serial (..))

-- smallcheck ships Serial only for base types (lists, Char, Int, ...), not for
-- Text or ByteString, and relude adds neither. Bound both small so the
-- enumeration stays shallow and counterexamples stay minimal.
instance (Monad m) => Serial m Text where
  series = T.pack . take 3 <$> series

instance (Monad m) => Serial m ByteString where
  series = BS.pack . take 3 <$> series

-- A Path is just a list of small Texts; reuse the instances above.
instance (Monad m) => Serial m Path where
  series = Path <$> series

-- These properties are true for *all* values, so exhaustive smallcheck is
-- overkill: the interesting cases show up at tiny sizes, and the enumeration
-- explodes combinatorially (Path = [Text], each Text a [Char]) past a shallow
-- depth. `changeDepth (const 2)` caps each property at depth 2 — enough to
-- cover empty/one/two-element paths and contents in a fraction of a second.
main :: IO ()
main = hspec spec

spec :: Spec
spec = describe "Munix.Kernel filesystem syscalls" $ do
  describe "mxCreateFile / mxReadFile" $ do
    it "reads back exactly what was just created" $
      property $
        changeDepth (const 2) $ \p bs ->
          (mxCreateFile p bs emptyKernel >>= mxReadFile p) == Right (bs :: ByteString)

    it "reading a missing path fails with ENOENT" $
      property $
        changeDepth (const 2) $ \p ->
          mxReadFile p emptyKernel == Left ENOENT

    it "creating an already-existing path fails with EEXIST" $
      property $
        changeDepth (const 2) $ \p bs ->
          -- the second create's content is irrelevant to the outcome, so reuse
          -- bs rather than quantify over a third variable.
          (mxCreateFile p (bs :: ByteString) emptyKernel >>= mxCreateFile p bs) == Left EEXIST

  describe "mxWriteFile" $
    it "write-then-read returns the last written bytes" $
      property $
        changeDepth (const 2) $ \p w ->
          -- create with fixed content, then overwrite with w; reading yields w.
          (mxCreateFile p "" emptyKernel >>= mxWriteFile p w >>= mxReadFile p)
            == Right (w :: ByteString)
