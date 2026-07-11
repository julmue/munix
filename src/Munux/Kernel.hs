module Munux.Kernel where

import Data.Map qualified as Map
import Optics.Core
import Control.Monad (foldM)

-- e.g. Path ["etc", "hostname"]
type Path :: Type
newtype Path = Path [Text] deriving (Show, Ord, Eq)

-- Inode number
-- A file's real identity (ls -i)
-- The inumber is the key and not part of the file
type Ino :: Type
type Ino = Int

-- The file itself minus its name
-- _The_ central abstraction of Unix: A file and its name are seprate things
-- See inode properties: stat <filename>
-- Trivia: "I" stands for index and was a technical detail in early Unix implementations
data Inode = Inode
  { content :: ByteString
  }
  deriving (Generic, Show, Ord, Eq)

data Kernel = Kernel
  { inodes :: Map Ino Inode,
    tree :: Map Path Ino, -- name resolution: path -> inode
    nextIno :: Ino -- monotonic counter: never-before used number, real file systems must reuse
  }
  deriving (Generic, Show, Ord, Eq)

getNextIno :: Kernel -> Ino
getNextIno = view #nextIno

incrementNextIno :: Kernel -> Kernel
incrementNextIno = over #nextIno (+ 1)

addPathToTree :: Path -> Ino -> Kernel -> Kernel
addPathToTree path ino = over #tree (Map.insert path ino)

addInoToInodes :: Ino -> Inode -> Kernel -> Kernel
addInoToInodes ino inode = over #inodes (Map.insert ino inode)

-- Error Number
-- Kernel integer code identifying the specific error
-- The names "ENONET", ... are just defined constants in <errno.h>
type Errno :: Type
data Errno
  = ENOENT -- Error NO ENTry: "No such file or directory"
  | EEXIST -- Error, EXISTs: "File exists"
  | EISDIR -- Error, IS DIRectory: "Is a directory"
  deriving (Generic, Show, Ord, Eq)

mxFileExists :: Path -> Kernel -> Bool
mxFileExists path kernel = Map.member path (kernel ^. #tree)

mxCreateFile :: Path -> ByteString -> Kernel -> Either Errno Kernel
mxCreateFile path content kernel =
  if mxFileExists path kernel
    then Left EEXIST
    else Right kernel'
  where
    kernel' :: Kernel
    kernel' =
      let ino :: Ino
          ino = getNextIno kernel
       in kernel
            & incrementNextIno
            & addPathToTree path ino
            & addInoToInodes ino (Inode content)

mxReadFile :: Path -> Kernel -> Either Errno ByteString
mxReadFile path kernel =
  maybeToRight ENOENT $ do
    ino <- Map.lookup path (kernel ^. #tree)
    kernel ^? #inodes % ix ino % #content

mxWriteFile :: Path -> ByteString -> Kernel -> Either Errno Kernel
mxWriteFile path content kernel =
  case Map.lookup path (kernel ^. #tree) of
    Nothing -> Left ENOENT
    Just ino ->
      Right $
        kernel & set (#inodes % ix ino % #content) content

emptyKernel :: Kernel
emptyKernel =
  let startIno :: Ino
      startIno = 1 -- Real ext file systems don't use 0
   in Kernel {inodes = Map.empty, tree = Map.empty, nextIno = startIno}

createFiles :: Kernel -> [(Path, ByteString)] -> Either Errno Kernel
createFiles = foldM (\kernel (path, content) -> mxCreateFile path content kernel)

bootKernel :: Kernel
bootKernel = case createFiles emptyKernel initialFiles of
  Left _ -> error "panic"
  Right kernel -> kernel
  where
    initialFiles :: [(Path, ByteString)]
    initialFiles =
      [ (Path ["etc", "hostname"], "munux\n"),
        ( Path ["etc", "os-release"],
          "NAME=\"munux\"\n"
            <> "VERSION=\"0.1\"\n"
            <> "ID=munux\n"
            <> "PRETTY_NAME=\"munux 0.1\"\n"
            <> "HOME_URL=\"https://example.invalid/munux\"\n"
        ),
        ( Path ["etc", "hosts"],
          "127.0.0.1\tlocalhost\n"
            <> "127.0.1.1\tmunux\n"
            <> "::1\tlocalhost ip6-localhost ip6-loopback\n"
        ),
        ( Path ["etc", "passwd"],
          "root:x:0:0:root:/root:/bin/bash\n"
            <> "daemon:x:1:1:daemon:/usr/sbin:/usr/sbin/nologin\n"
            <> "nobody:x:65534:65534:nobody:/nonexistent:/usr/sbin/nologin\n"
            <> "munux:x:1000:1000:munux:/home/munux:/bin/bash\n"
        ),
        ( Path ["etc", "group"],
          "root:x:0:\n"
            <> "daemon:x:1:\n"
            <> "sudo:x:27:munux\n"
            <> "nogroup:x:65534:\n"
            <> "munux:x:1000:\n"
        ),
        ( Path ["etc", "shadow"],
          "root:!:19000:0:99999:7:::\n"
            <> "daemon:*:19000:0:99999:7:::\n"
            <> "nobody:*:19000:0:99999:7:::\n"
            <> "munux:!:19000:0:99999:7:::\n"
        ),
        ( Path ["etc", "fstab"],
          "# <file system> <mount point> <type> <options> <dump> <pass>\n"
            <> "/dev/sda1\t/\text4\tdefaults\t0\t1\n"
            <> "proc\t/proc\tproc\tdefaults\t0\t0\n"
        ),
        ( Path ["etc", "resolv.conf"],
          "nameserver 127.0.0.53\n"
            <> "options edns0\n"
        ),
        ( Path ["etc", "shells"],
          "/bin/sh\n"
            <> "/bin/bash\n"
        ),
        ( Path ["etc", "motd"],
          "Welcome to munux.\n"
        ),
        ( Path ["proc", "version"],
          "Munux version 0.1 (munux@localhost) (GHC 9.10.3) #1\n"
        )
      ]
