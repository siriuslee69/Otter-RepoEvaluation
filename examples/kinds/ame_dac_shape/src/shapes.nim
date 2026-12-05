## Types shaped after AME and DAC (Bifrost, 2026-12-05). Each block is one
## finding Otter's KINDS check must report, or must NOT report.

type
  ByteSeq* = seq[uint8]
  RepairSource* = enum
    rsCache, rsPeer
  KemAlgorithm* = enum
    kaMlKem, kaX25519
  CipherAlgorithm* = enum
    caChaCha, caAes
  MacAlgorithm* = enum
    maBlake3, maPoly
  Mode* = enum
    mPsk, mCert

  # ---- kind: a shared core, each adds one field -----------------------
  DacPackageChunk* = object
    packageId*: uint64
    groupId*: uint32
    chunkId*: uint16
    offset*: uint32
    payload*: ByteSeq

  DacRepairChunk* = object
    packageId*: uint64
    groupId*: uint32
    chunkId*: uint16
    source*: RepairSource
    payload*: ByteSeq

  # ---- generic: {ok, X, err} -------------------------------------------
  DacFrameResult* = object
    ok*: bool
    payload*: ByteSeq
    err*: string

  AmeOpenResult* = object
    ok*: bool
    packet*: DacPackageChunk
    err*: string

  AmeTrustResult* = object
    ok*: bool
    peer*: AmePinnedPeer
    err*: string

  # ---- generic lists, and masks named after their kinds (array) --------
  AmeKemAlgorithms* = object
    length*: uint8
    algorithms*: array[4, KemAlgorithm]

  AmeCipherAlgorithms* = object
    length*: uint8
    algorithms*: array[4, CipherAlgorithm]

  AmeMacAlgorithms* = object
    length*: uint8
    algorithms*: array[4, MacAlgorithm]

  AmeTierMasks* = object
    kem*: uint8
    cipher*: uint8
    mac*: uint8

  # ---- view: one is the other minus its secrets ------------------------
  AmeIdentityKey* = object
    subject*: string
    signingKeys*: seq[ByteSeq]
    secretKeys*: seq[ByteSeq]

  AmePinnedPeer* = object
    subject*: string
    signingKeys*: seq[ByteSeq]

  # ---- NOT a group: two roles, taken side by side by one routine ---------
  AmeAuthorityKey* = object
    name*: string
    signingKeys*: seq[ByteSeq]
    secretKeys*: seq[ByteSeq]

  # ---- NOT a group: two wire records with their own byte layout --------
  AmeClientHello* = object
    sessionId*: uint64
    mode*: Mode
    nonce*: ByteSeq
    cookie*: ByteSeq
    offer*: ByteSeq

  AmeServerHello* = object
    nonce*: ByteSeq
    mode*: Mode
    reply*: ByteSeq
    authTag*: ByteSeq
    sealed*: ByteSeq

  # ---- kept on purpose ---------------------------------------------------
  # otter: kind keep the two halves of a route are sent apart on purpose
  RouteAsk* = object
    id*: uint64
    name*: string

  # otter: kind keep see RouteAsk
  RouteAnswer* = object
    id*: uint64
    name*: string

proc encodeDacPackageChunk*(c: DacPackageChunk): ByteSeq =
  result = @[]
proc decodeDacPackageChunk*(A: ByteSeq): DacPackageChunk =
  result = DacPackageChunk()
proc encodeDacRepairChunk*(c: DacRepairChunk): ByteSeq =
  result = @[]
proc decodeDacRepairChunk*(A: ByteSeq): DacRepairChunk =
  result = DacRepairChunk()
proc issueCertificate*(a: AmeAuthorityKey, i: AmeIdentityKey): ByteSeq =
  result = @[]
