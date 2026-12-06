## The upper repository: the same reader and the same address, written
## again under other names.

type
  PeerAddr* = object
    host*: string
    port*: uint16
    family*: uint8

proc takeU32LE*(A: seq[byte], at: int): uint32 =
  ## A/at: bytes and where to start. Four bytes, least significant first.
  var
    i: int = 0
  result = 0
  while i < 4:
    result = result or (uint32(A[at + i]) shl (8 * i))
    i = i + 1
