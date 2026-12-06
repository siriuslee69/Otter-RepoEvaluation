## ============================================================
## | Otter word kin tests                                     |
## | -> which name words mean the same thing                  |
## ============================================================

import std/unittest

import ../../src/protocols/code_stats/word_kin
import runePragmas

suite "word kin":
  # {.testKind: tkUnit, covers: "stemOf".}
  test "plurals are cut off, words that only end in s are not":
    check stemOf("Entries") == "entry"
    check stemOf("bytes") == "byte"
    check stemOf("status") == "status"
    check stemOf("address") == "address"
    check stemOf("ms") == "ms"

  # {.testKind: tkUnit, covers: "kin".}
  test "short forms are the same word, near words are close":
    check kin("addr", "address") == 1.0
    check kin("err", "error") == 1.0
    check kin("outcome", "res") > 0.8
    check kin("outcome", "res") < 0.82
    check kin("host", "address") == 0.7
    check kin("client", "server") == 0.0
    check kin("parity", "repair") == 0.0

  # {.testKind: tkUnit, covers: "areAlternatives".}
  test "two kinds of one thing are alternatives, not kin":
    check areAlternatives("Client", "server")
    check areAlternatives("tcp", "dac")
    check areAlternatives("encrypt", "decrypt")
    check not areAlternatives("client", "client")
    check not areAlternatives("parity", "repair")

  # {.testKind: tkUnit, covers: "canonName".}
  test "field names are read in canonical words":
    check canonName("peerAddr") == "peer address"
    check canonName("msgLen") == "message length"
    check canonName("max_frame") == "limit packet"
    check nameWords("AMEHello") == @["ame", "hello"]

  # {.testKind: tkUnit, covers: "nameKin".}
  test "a one-word swap of alternatives is strong, synonyms count":
    var
      k: NameKin = nameKin(@["chunk", "encrypt", "task"], @["chunk", "decrypt", "task"])
    check k.swap
    check k.swapped == "encrypt|decrypt"
    check k.share >= 0.9
    k = nameKin(@["acme", "reply"], @["client", "response"])
    check not k.swap
    check k.share > 0.5
    k = nameKin(@["parity", "shard"], @["window", "title"])
    check k.share == 0.0
