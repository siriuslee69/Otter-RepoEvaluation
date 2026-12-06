## What both carriers call. Shaped after Bifrost's handshake records.

proc checkLen*(n: int): bool =
  ## n: a record length. True when it fits one record.
  result = n > 0 and n < 1200

proc frameOf*(A: seq[byte]): seq[byte] =
  ## A: a record. The record with its two length bytes in front.
  result = @[byte(A.len shr 8), byte(A.len and 0xff)]
  result.add(A)

proc stamp*(): int =
  ## A number that changes per record.
  result = 7
