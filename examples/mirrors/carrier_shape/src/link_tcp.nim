## The Tcp carrier: four steps, the same as the other carrier's. MIRRORS
## must say: one walk over a link.

import ./wire

proc sendTcpRecord*(A: seq[byte]): seq[byte] =
  ## A: one record. The bytes put on the wire, empty when too long.
  var
    t: seq[byte] = @[]
  if not checkLen(A.len):
    return @[]
  t = frameOf(A)
  t.add(byte(stamp() and 0xff))
  result = t

proc awaitTcpRecord*(A: seq[byte]): seq[byte] =
  ## A: bytes from the wire. The record in them, empty when broken.
  var
    n: int = 0
  if A.len < 3:
    return @[]
  n = int(A[0]) shl 8 or int(A[1])
  if not checkLen(n) or A.len < n + 2:
    return @[]
  result = A[2 ..< n + 2]

proc openTcpWalk*(A: seq[byte]): seq[byte] =
  ## A: the hello. The answer to it, after one send and one wait.
  var
    t: seq[byte] = @[]
  t = sendTcpRecord(A)
  if t.len == 0:
    return @[]
  t = awaitTcpRecord(t)
  result = t

proc closeTcpWalk*(A: seq[byte]): seq[byte] =
  ## A: the last record. What is sent to end the walk.
  var
    t: seq[byte] = @[]
  t = sendTcpRecord(A)
  if t.len == 0:
    return @[]
  result = frameOf(t)
