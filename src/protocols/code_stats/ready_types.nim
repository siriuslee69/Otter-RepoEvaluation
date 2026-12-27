## ==============================================================
## | ready_types.nim  <-  what the readiness checks hand about  |
## |------------------------------------------------------------|
## |   ReadyKind   which rule was broken (one heading each)      |
## |   ReadyFind   one place, and what is wrong with it          |
## |   WordsFind   one place that seems to hold the user's words |
## ==============================================================

import runePragmas

type
  ReadyKind* {.role: other, tag: "ready".} = enum
    ## One heading of the report each. The rules and the way to clear them
    ## stand in ready.nim (`rules`).
    rdUserWords, rdPersonal, rdPrivateFile, rdLicence, rdThirdParty,
    rdBuildFile, rdDependency, rdCommand, rdLink, rdDocs, rdVersion, rdDebug

  ReadyFind* {.role: preparedData, tag: "ready".} = object
    ## path: from the repository's root, "" when the whole repo is meant.
    ## line: 0 when the whole file is meant. detail: in words.
    kind*: ReadyKind
    path*: string
    line*: int
    detail*: string

  WordsFind* {.role: preparedData, tag: "ready".} = object
    ## One piece of text that seems to be the user's, word for word.
    ##
    ##   text     all of it, however many lines it runs over
    ##   heading  the heading it stands under: what the work was about
    ##   reasons  every sign that was seen, so the number can be argued with
    ##   kept     somebody wrote `otter: prompt keep <reason>` beside it
    path*: string
    line*: int
    text*: string
    heading*: string
    reasons*: seq[string]
    score*: int
    kept*: bool
