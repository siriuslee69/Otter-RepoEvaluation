## Types for the word-kin and byte-width rules of KINDS (2026-12-06). Each
## block is one finding Otter must report, or must NOT report.

import ./shapes

type
  # ---- NOT a group: two wire records, decoders alike, fields not -------
  TlsClientHello* = object
    random*: ByteSeq
    sessionId*: ByteSeq
    keyShare*: ByteSeq
    cipherSuites*: seq[uint16]
    extensions*: ByteSeq

  TlsServerHello* = object
    random*: ByteSeq
    sessionId*: ByteSeq
    keyShare*: ByteSeq
    cipherSuite*: uint16
    selectedGroup*: uint16

  # ---- same: the field names are kin (addr = address, msg = message) ---
  PeerNote* = object
    peerAddr*: string
    msgLen*: uint32
    sentAt*: int64

  PeerLetter* = object
    peerAddress*: string
    messageLength*: uint32
    sentAt*: int64

  # ---- retyped: the same fields, only the number type differs ----------
  PixelOffsets* = object
    dx*: int8
    dy*: int8
    dz*: int8
    rx*: int8
    ry*: int8
    rz*: int8

  PixelSteps* = object
    dx*: uint8
    dy*: uint8
    dz*: uint8
    rx*: uint8
    ry*: uint8
    rz*: uint8

  # ---- layout only (--layout): same widths, names unrelated -----------
  DiskCounters* = object
    reads*: uint32
    writes*: uint32
    errors*: uint32

  WindowBox* = object
    width*: int32
    height*: int32
    depth*: int32

proc encodeTlsClientHello*(h: TlsClientHello): ByteSeq =
  result = @[]
proc encodeTlsServerHello*(h: TlsServerHello): ByteSeq =
  result = @[]
proc decodeTlsClientHello*(A: ByteSeq): TlsClientHello =
  var
    at: int = 0
  result = TlsClientHello()
  result.random = A[at ..< at + 32]
  at = at + 32
  result.sessionId = A[at ..< at + 32]
  at = at + 32
  result.keyShare = A[at ..< A.len]
proc decodeTlsServerHello*(A: ByteSeq): TlsServerHello =
  var
    at: int = 0
  result = TlsServerHello()
  result.random = A[at ..< at + 32]
  at = at + 32
  result.sessionId = A[at ..< at + 32]
  at = at + 32
  result.keyShare = A[at ..< A.len]
