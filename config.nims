## Otter paths, shared pragmas/contracts, and build presets.
switch("path", thisDir() & "/src")
if dirExists("submodules/Fylgia-Utils/src"):
  switch("path", "submodules/Fylgia-Utils/src")
elif dirExists("../Fylgia-Utils/src"):
  switch("path", "../Fylgia-Utils/src")

# Fylgia is imported by a path relative to the importing file (see
# src/protocols/code_stats/shape.nim). This define only says which of
# the two places Fylgia is sitting in, and is set only when the pinned
# copy is actually there and carries the module that is wanted.
if fileExists(thisDir() & "/submodules/Fylgia-Utils/src/protocols/math/vector_space.nim") and
    fileExists(thisDir() & "/submodules/Fylgia-Utils/src/protocols/threads/auto_thread.nim"):
  switch("define", "otterFylgiaSubmodule")

## Shared pragma module: one file for the whole workspace, so there is no
## per-repository copy to drift or to collide on the Nim path.
if dirExists(thisDir() & "/../Rune-Pragmas/meta"):
  switch("path", thisDir() & "/../Rune-Pragmas/meta")
if dirExists(thisDir() & "/submodules/Rune-Pragmas/meta"):
  switch("path", thisDir() & "/submodules/Rune-Pragmas/meta")

## Contract pragmas: `needs`, `gives`, `keeps` and their `Run` tier. They
## used to live in this repository, under `src/protocols/invariants.nim`,
## and were re-exported from the umbrella module. They are a library
## rather than a measurement, so they moved out to Var-Invariants and are
## pinned back in here the same way Fylgia is.
##
## Order matters: Nim takes the LAST matching `--path` entry, so the
## pinned submodule wins and the sibling clone is the fallback.
if dirExists(thisDir() & "/../Var-Invariants/src"):
  switch("path", thisDir() & "/../Var-Invariants/src")
if dirExists(thisDir() & "/submodules/Var-Invariants/src"):
  switch("path", thisDir() & "/submodules/Var-Invariants/src")

## Walks through graphs (who reaches whom, how many steps away): Skuld.
if dirExists(thisDir() & "/../Skuld-GraphOrder/src"):
  switch("path", thisDir() & "/../Skuld-GraphOrder/src")
if dirExists(thisDir() & "/submodules/Skuld-GraphOrder/src"):
  switch("path", thisDir() & "/submodules/Skuld-GraphOrder/src")

## Build settings use the shared reader, as in Proto-RepoTemplate.
when fileExists(thisDir() & "/../Nimble-Tasks/src/preset.nims"):
  include "../Nimble-Tasks/src/preset.nims"
elif fileExists(thisDir() & "/submodules/Nimble-Tasks/src/preset.nims"):
  include "submodules/Nimble-Tasks/src/preset.nims"
else:
  {.error: "Nimble-Tasks/src/preset.nims not found: update the submodule".}
applyPreset()

## The WebUI app: webui runs every bound callback on its own C thread
## ("civetweb-wsock"). Nim's own allocator keeps its heap per Nim thread and
## crashes on a thread it did not start; the window then shows "connection
## with backend lost" as soon as a repo is loaded. malloc works on any thread.
## Only the WebUI entry gets it; the CLI keeps Nim's faster allocator.
if projectName() == "app" and projectDir().endsWith("clients/webui"):
  switch("define", "useMalloc")
