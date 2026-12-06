## Three setters and three pass-throughs shaped after Bifrost's relay node
## and AME session (2026-12-06). Each sets or forwards ONE thing; they are
## three names for three fields, not one routine with a knob.

type
  RelayNode* = object
    budget*: int
    answerMs*: int
    claimers*: int
    last*: int

proc setRelayBudget*(R: var RelayNode, perTurn: int) =
  ## R/perTurn: frames one turn may send.
  R.budget = perTurn

proc setRestrictionAnswerMs*(R: var RelayNode, ms: int) =
  ## R/ms: how long a restriction answer may take.
  R.answerMs = ms

proc setRelayGroupClaimers*(R: var RelayNode, n: int) =
  ## R/n: how many may claim one group.
  R.claimers = n

proc feedBytes(R: var RelayNode, n: int): int =
  result = n
proc feedMs(R: var RelayNode, n: int): int =
  result = n
proc feedTier(R: var RelayNode, n: int): int =
  result = n

proc recordTransferredBytes*(R: var RelayNode, n: int): int =
  ## R/n: bytes moved.
  result = feedBytes(R, n)
  R.last = result

proc feedElapsedMs*(R: var RelayNode, n: int): int =
  ## R/n: time passed.
  result = feedMs(R, n)
  R.last = result

proc requestTier*(R: var RelayNode, n: int): int =
  ## R/n: the tier asked for.
  result = feedTier(R, n)
  R.last = result
