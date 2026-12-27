## ==============================================================
## | secret_words.nim  <-  is this text made of words, or noise?  |
## |------------------------------------------------------------|
## | `secrets.nim` adds up hints that a value is a key. Most of   |
## | what it found was not: a file's name, the name of a setting, |
## | a label, an error sentence. Those have one thing in common:  |
## | a person can read them aloud. A key cannot be read aloud.    |
## |                                                             |
## |   identityPasswordFile      identity Password File   words  |
## |   ARCHIVE-WRAP-KEY-v1       ARCHIVE WRAP KEY v1      words  |
## |   /run/secrets/relay-id     run secrets relay id     words  |
## |   kJ8x2Qm9Zp4Lw7Nv          k J8x2 Qm9 Zp4 Lw7 Nv    noise  |
## |                                                             |
## | One exception is kept on purpose: a value called `password`  |
## | or `passphrase`. A password may well BE made of words.       |
## ==============================================================

import std/strutils

import runePragmas

const
  wordLenMin = 3
    ## the parts of a name are this long on average, or longer
  wordLenMax = 16
    ## no word of a name is longer
  consonantRun = 6
    ## this many consonants in a row and nobody can say it ("passphrase" has five)
  digitRunMax = 4
    ## "v1", "chain2", "2026" are names; a longer number is not
  digitMixMax = 2
    ## digits inside one part: "argon2id" yes, "b1e08ac7" no
  ownPasswordEnds: array[6, string] = ["password", "passwd", "passphrase",
    "pwd", "pin", "pass"]
  sampleFolders: array[5, string] = ["evaluation/", "tests/", "examples/",
    "test/", "example/"]

proc wordsOf(s: string): seq[string] {.role: parser, tag: "stats".} =
  ## s <- a value, cut where a name is cut: at marks, and where a small letter
  ## is followed by a capital.
  var
    word: string = ""
    i: int = 0
  while i < s.len:
    if not s[i].isAlphaNumeric() or
        (i > 0 and s[i].isUpperAscii() and s[i - 1].isLowerAscii()):
      if word.len > 0:
        result.add(word)
      word = ""
    if s[i].isAlphaNumeric():
      word.add(s[i])
    i = i + 1
  if word.len > 0:
    result.add(word)

proc sayable(word: string): bool {.role: parser, tag: "stats".} =
  ## word <- one part of a name. Whether a person could say it.
  var
    digits: int = 0
    run: int = 0
  if word.len > wordLenMax:
    return false
  for ch in word:
    if ch.isDigit():
      digits = digits + 1
      continue
    run = if ch.toLowerAscii() in {'a', 'e', 'i', 'o', 'u', 'y'}: 0 else: run + 1
    if run >= consonantRun:
      return false
  result = digits <= (if digits == word.len: digitRunMax else: digitMixMax)

proc madeOfWords*(s: string): bool {.role: parser, tag: "stats".} =
  ## s <- a value. Whether it reads as a name, a path or a sentence.
  var
    words: seq[string] = wordsOf(s)
    letters: int = 0
    named: int = 0
  if words.len == 0:
    return false
  for w in words:
    if not sayable(w):
      return false
    if not w[0].isDigit():
      letters = letters + w.len
      named = named + 1
  result = named > 0 and letters >= named * wordLenMin

proc holdsPassword*(name: string): bool {.role: parser, tag: "stats".} =
  ## name <- what the value is called. Whether the value is the password itself, not
  ## the file it is in (`passwordFile`) or its form (`passwordScheme`).
  var
    low: string = name.toLowerAscii()
  for tail in ownPasswordEnds:
    if low.endsWith(tail):
      return true

proc variableName*(s: string): bool {.role: parser, tag: "stats".} =
  ## s <- a value. `NEBEL_PASSWORD` is the name of an environment variable.
  result = '_' in s and s.allCharsInSet({'A' .. 'Z', '0' .. '9', '_'})

proc sampleFile*(path: string): bool {.role: parser, tag: "stats".} =
  ## path <- from the repository's root. Tests and examples make up their passwords.
  for folder in sampleFolders:
    if path.startsWith(folder):
      return true

proc reservedMail*(mail: string): bool {.role: parser, tag: "stats".} =
  ## mail <- something with an @ in it. True when it is nobody's address: a domain
  ## set aside for examples (RFC 2606), or no domain at all (`webui@2.5.0`,
  ## `desk.pin@10.0.0.2`).
  var
    domain: string = mail[mail.rfind('@') + 1 .. ^1].toLowerAscii().strip(chars = {'.'})
    last: string = domain[domain.rfind('.') + 1 .. ^1]
  result = last in ["example", "test", "invalid", "localhost", "local"] or last.len < 2 or
    not last.allCharsInSet(Letters) or
    domain in ["example.com", "example.org", "example.net"] or
    domain.endsWith(".example.com") or domain.endsWith(".example.org")
