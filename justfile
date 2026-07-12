default:
  @just --list

build:
  cabal build

run:
  cabal run munix

test:
  cabal test

fmt:
  ormolu --mode inplace $(find src app test -name '*.hs')

lint:
  hlint src app

# ghcid: recompile + rerun on save
watch:
  ghcid

check: fmt lint test
