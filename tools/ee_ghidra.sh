#!/bin/zsh
# ee_ghidra.sh - reproduce the Ghidra project of the A10 EE image and run helper scripts (macOS/Homebrew paths; adjust GHIDRA/JAVA_HOME).
# usage:
#   tools/ee_ghidra.sh import <sc3game_dec.bin> <workdir>        # import + auto-analysis (~2 min), writes <workdir>/out/functions.csv
#   SC3_SETUP_ARGS='38c460 4e4a80 77310 4ec8f0 100000,100250,3228e8' tools/ee_ghidra.sh import <b03_ram.bin> <workdir>   # build B03 (default = A10)
#   tools/ee_ghidra.sh apply <workdir> <symbols.csv> <col>        # write names (SC3Symbols.java) into the project; col 0 = A10 address, 1 = B03 address (docs/data/ee_symbols_b03.csv)
#   tools/ee_ghidra.sh addfn <workdir> <addr>...                  # add missed function entry points, re-export <workdir>/out/functions.csv
#   tools/ee_ghidra.sh run <workdir> <Script.java> [args...]      # run a script read-only, no analysis
# Scripts (tools/ghidra/*.java): SC3Setup (blocks, gp=0x4ecef0, entry points), SC3Export (function list), SC3Symbols (apply names from a CSV), SC3Xrefs (string xrefs + call graph),
#   SC3AllRefs (all code/data references), SC3CallArgs (constant arguments of call sites to given functions), Decomp (decompile addresses/ranges), SC3JumpDecomp (functions with a switch Ghidra lost, their jump tables given), Disasm (instruction listing of the functions containing given addresses, or of a start-end range).
GHIDRA=${GHIDRA:-/opt/homebrew/opt/ghidra/libexec}
export JAVA_HOME=${JAVA_HOME:-/opt/homebrew/opt/openjdk/libexec/openjdk.jdk/Contents/Home}
HERE=${0:A:h}/ghidra
case "$1" in
  import)
    mkdir -p "$3/gproj" "$3/out"
    "$GHIDRA/support/analyzeHeadless" "$3/gproj" sc3 -import "$2" -loader BinaryLoader -loader-baseAddr 0x100000 \
      -processor "r5900:LE:32:default" -scriptPath "$HERE" -preScript SC3Setup.java ${=SC3_SETUP_ARGS} -postScript SC3Export.java "$3/out" ;;
  run)
    W=$2; S=$3; shift 3
    "$GHIDRA/support/analyzeHeadless" "$W/gproj" sc3 -process "$(basename $(ls $W/*.bin | head -1))" -noanalysis -readOnly \
      -scriptPath "$HERE" -postScript "$S" "$@" ;;
  apply)
    W=$2; C=$3; COL=$4
    "$GHIDRA/support/analyzeHeadless" "$W/gproj" sc3 -process "$(basename $(ls $W/*.bin | head -1))" -noanalysis \
      -scriptPath "$HERE" -postScript SC3Symbols.java "$C" "$COL" ;;
  addfn)
    W=$2; shift 2
    "$GHIDRA/support/analyzeHeadless" "$W/gproj" sc3 -process "$(basename $(ls $W/*.bin | head -1))" -noanalysis \
      -scriptPath "$HERE" -postScript SC3AddFunctions.java "$@" -postScript SC3Export.java "$W/out" ;;
  *) sed -n 2,9p "$0" ;;
esac
