## ==============================================================
## | word_kin.nim  <-  which name words mean the same thing        |
## |------------------------------------------------------------|
## | Two programmers call one thing by two words:                |
## |                                                             |
## |   addr / address     msg / message     cfg / settings        |
## |   result / outcome   len / size        err / failure         |
## |                                                             |
## | and give two kinds of one thing two words that look nothing |
## | alike:                                                      |
## |                                                             |
## |   Client / Server    Tcp / Dac         Encrypt / Decrypt     |
## |                                                             |
## | KINDS and MIRRORS compare names. Without this file every    |
## | pair above counts as "no shared word".                      |
## ==============================================================
##
## Def. 1 (closeness). How near a word is to the head of its group,
## from 0 to 1:
##
##   1.0   the same meaning, a short form, or a plural     err = error
##   0.9   used for the same thing nearly always          outcome ~ result
##   0.8   used for the same thing often                  count ~ length
##   0.7   related; the same thing in some code bases     host ~ address
##   0.6   loosely related                                 policy ~ config
##
## Def. 2 (kin of two words). Equal words (after the plural is cut off)
## are 1. Two words of one group are the PRODUCT of their closeness:
##
##   kin(outcome, res) = 0.9 * 0.9 = 0.81      both stand for "result"
##   kin(address, host) = 1.0 * 0.7 = 0.7
##
## A word may sit in several groups; the best group wins.
##
## Def. 3 (alternatives). Words that name two KINDS of one thing:
## Client/Server, Send/Receive, Tcp/Udp/Dac. They are not kin (a client
## is not a server), but two names that differ in exactly one such word
## are strong evidence of "one type with a kind":
##
##   ChunkEncryptTask / ChunkDecryptTask   ->  ChunkTask {kind: Encrypt|Decrypt}
##
## Where the table comes from: every name in 217 repositories of the
## workspace (type names, field names, routine names; 161 602 names,
## 9 400 different words), split at capital letters. The groups hold the
## words used most often that mean the same thing; `otter-repo-graph
## words <repo>...` prints those counts again, and `--unknown` the
## frequent words that are in no group yet (README, "Word kin").

import std/[strutils, tables]

import runePragmas

type
  KinEntry* {.role: preparedData, tag: "stats".} = object
    ## One word of one group. group: the group's number. closeness: Def. 1.
    group*: int
    closeness*: float

  KinIndex* {.role: memory, tag: "stats".} = object
    ## The table, read once at compile time.
    ## heads: each group's head word, by group number.
    ## words: word (plural cut off) -> the groups it sits in.
    ## alternatives: word -> the numbers of the alternative sets it is in.
    heads*: seq[string]
    words*: Table[string, seq[KinEntry]]
    alternatives*: Table[string, seq[int]]

  NameKin* {.role: preparedData, tag: "stats".} = object
    ## share: 0..1, how alike two names are by their words.
    ## swap: the names differ in exactly one word, and those two words
    ## are alternatives (Def. 3). swapped: that pair, as "client|server".
    share*: float
    swap*: bool
    swapped*: string

const
  kinText*: string = """
answer      result 1, res .9, outcome .9, ret .7, reply .6
reply       response 1, resp 1, ack .7, answer .6
error       err 1, failure .8, fault .8, problem .7, reason .6, why .6
config      cfg 1, conf 1, configuration 1, settings .9, setting .9, options .8, opts .8, prefs .8, preferences .8, setup .7, policy .6
argument    arg 1, args 1, argv .9, param .9, parameter .9
context     ctx 1, env .7, environment .7, scope .6
message     msg 1, mail .7, letter .7, notice .6, note .6
packet      pkt 1, frame .9, datagram .9, segment .8, fragment .8, record .7, chunk .7, piece .7, shard .7, block .6, part .6
address     addr 1, endpoint .9, url .7, uri .7, host .7, target .7, location .6, peer .6, destination .6
source      src 1, origin .9, from .7, sender .7
destination dest 1, dst 1, target .9, recipient .8, receiver .7, to .7
connection  conn 1, link .9, channel .8, session .7, socket .7, sock .7, pipe .7, tunnel .6, stream .6, transport .6
socket      sock 1, fd .8, handle .6
index       idx 1, pos .9, position .9, offset .8, cursor .8, at .7, slot .6
length      len 1, size .9, count .8, cnt .8, num .8, amount .8, number .7, total .7
identifier  id 1, ident 1, uid .9, uuid .9, serial .7, name .6, key .6, handle .6
data        buf .9, buffer .9, bytes .9, byte .9, payload .9, blob .9, body .8, content .8, raw .7, bin .6
request     req 1, query .8, ask .8, question .7
create      make 1, new .9, init .9, initialize .9, construct .9, build .8, spawn .7, generate .7, gen .7, setup .6
remove      delete 1, del 1, rm 1, drop .9, erase .9, purge .9, discard .8, evict .8, wipe .8, clear .7, unset .7
read        fetch .9, load .9, retrieve .9, get .8, pull .8, lookup .8, take .7, find .7, recv .7, receive .7, query .6
write       store .9, save .9, persist .9, put .9, set .8, push .7, dump .7, commit .6, send .6, flush .6
add         append 1, insert .9, push .8, enqueue .8, include .7, attach .7, put .6, register .6
check       verify 1, validate 1, ensure .9, require .9, assert .9, confirm .8, test .7, guard .7, sanitize .6
parse       decode .9, deserialize .9, unpack .9, unmarshal .9, read .6, scan .6
encode      serialize .9, pack .9, marshal .9, dump .7, format .6, write .6, emit .6
start       begin 1, launch .9, boot .8, run .7, open .6, enter .6, init .6, spawn .6
stop        halt 1, end .9, finish .9, shutdown .9, quit .9, exit .9, terminate .9, close .8, kill .8, abort .8, cancel .8, done .7, leave .6
show        display 1, render .9, draw .9, paint .9, reveal .8, print .7, present .7, view .7
item        entry 1, element 1, elem 1, row .8, record .8, node .7, member .7, unit .6, cell .6
list        seq .9, array .9, collection .9, vector .8, vec .8, table .6, map .6
directory   dir 1, folder 1, path .6
file        document .6, doc .6, path .6
time        ts 1, timestamp 1, stamp .9, when .8, moment .8, at .7, date .7, clock .7, now .7
duration    ms 1, millis 1, milliseconds 1, sec 1, secs 1, seconds 1, timeout .8, delay .8, interval .8, period .8, ttl .8, wait .7
state       status .9, phase .8, stage .8, mode .7, condition .7, step .6
kind        type .9, variant .9, category .8, class .8, flavor .8, sort .7, family .6, form .6, mode .6
handler     callback 1, cb 1, hook .9, listener .9, observer .9, watcher .9, fn .8, sink .7, proc .7, func .7, function .7, routine .7, method .7
user        person .9, account .9, principal .8, profile .8, member .7, owner .7, who .7, identity .6
password    pw 1, pwd 1, passphrase 1, pass .9, pin .6, secret .6
secret      seckey 1, private .9, priv .9, sk .9, psk .7, key .6
public      pub 1, pubkey 1, pk .9
info        meta .9, metadata .9, details .9, detail .9, description .8, desc .8, summary .7, about .7, stats .6
flag        switch .8, option .7, bit .6, mask .6
limit       max .9, cap .9, quota .9, ceiling .9, bound .8, budget .8, threshold .7, most .7
min         floor .9, least .8, lower .7
previous    prev 1, prior 1, old .8, before .8, last .7
next        following .9, after .7, new .6
current     cur 1, now .8, active .7, live .7, present .7
temporary   tmp 1, temp 1, scratch .9, transient .8
image       img 1, picture 1, pic 1, bitmap .9, pixbuf .9, texture .7, sprite .7, icon .7, glyph .6
button      btn 1, control .6
window      win 1, pane .7, panel .7, dialog .7, surface .7, view .6
value       val 1, amount .6, number .6, data .6
text        str .9, string .9, caption .7, label .6
character   char 1, ch 1, letter .6
execute     exec 1, run .9, invoke .9, call .9, perform .9, dispatch .8, apply .7, trigger .7, fire .7, do .7
send        transmit .9, emit .9, tx .9, post .8, publish .8, push .8, deliver .8, broadcast .7, forward .7
receive     recv 1, rx .9, pull .7, accept .7, listen .7, collect .7, arrive .7, get .6
notify      notification 1, alert .9, notice .8, signal .8, warn .7, event .6
cancel      abort 1, revoke .8, undo .6
update      modify .9, refresh .9, reload .9, mutate .8, renew .8, sync .8, patch .7, edit .7, change .7, touch .6
convert     transform 1, conv 1, translate .8, cast .7, map .7, to .6
auth        authentication 1, authn 1, login .8, signin .8, credential .8, cred .8
permission  perm 1, right .9, privilege .9, access .8, grant .8, allow .7
refuse      reject 1, deny 1, decline .9, forbid .9, ban .8, block .7
ok          success 1, succeeded 1, passed .8, good .7, valid .6, done .6
header      hdr 1, head .8, preamble .8, prefix .6
version     ver 1, rev .9, revision .9, release .6, generation .6
reference   ref 1, ptr .9, pointer .9, handle .8
spec        specification 1, descriptor .8, definition .8, def .8, schema .8, blueprint .8, layout .6, template .6
repository  repo 1, project .7, workspace .6
command     cmd 1, instruction .9, action .8, op .8, operation .8, verb .7, order .6, task .6, job .6
job         task 1, work .8, chore .8
event       evt 1, signal .7
object      obj 1, instance .8, entity .8, thing .7
attribute   attr 1, property 1, prop 1, field .9, member .6
option      opt 1, setting .9, choice .8, switch .8, flag .7
signature   sig 1, mac .6
certificate cert 1, credential .6
group       cluster .8, batch .8, bundle .8, collection .7, pool .6
cache       memo .9
log         journal .9, trace .8, history .7, record .6
peer        neighbour .8, neighbor .8, partner .8, node .7, remote .7, contact .7, friend .6
server      daemon .8, service .8, host .7, backend .7, responder .7
client      initiator .8, caller .7, frontend .6
search      find .9, lookup .8, query .8, seek .8, grep .8, scan .6, match .6
filter      sieve .8, select .7, where .6
copy        clone 1, duplicate .9, dup .9, replicate .8, mirror .7
move        mv 1, relocate .9, shift .7, rename .6
lock        mutex .9, latch .8, guard .6
queue       fifo .9, backlog .8, inbox .7, pending .6
color       colour 1, tint .8, hue .7, shade .7
hash        digest 1, checksum .9, crc .8, fingerprint .8, sum .6
token       ticket .8, voucher .8, cookie .7
path        route .7, url .6, uri .6, location .6
"""
    ## One group per line: the head, then `word closeness` pairs.

  alternativesText*: string = """
client server
initiator responder
request response reply
ask answer
send receive recv
read write
reader writer
encode decode
encrypt decrypt
seal open
sign verify
serialize deserialize
pack unpack
marshal unmarshal
compress decompress
wrap unwrap
input output
in out
inbound outbound
incoming outgoing
ingress egress
rx tx
upload download
push pull
import export
load save
get set
source destination src dst
sender receiver recipient
producer consumer
publisher subscriber
publish subscribe
local remote
public private secret
open close
start stop
begin end
enter leave exit
first last
head tail
min max
low high
lower upper
left right
top bottom
prev next
previous next
before after
old new
parent child
leader follower
primary secondary
enable disable
enabled disabled
show hide
add remove
insert delete
lock unlock
connect disconnect
accept reject
allow deny
grant revoke
on off
true false
yes no
success failure
ok err
inc dec
grow shrink
expand collapse
attach detach
mount unmount
subscribe unsubscribe
need offer
tcp udp dac tls quic http https ws
ipv4 ipv6
width height
row column col
key value
up down
forward backward
horizontal vertical
light dark
major minor
sync async
text binary
json toml yaml xml
kem mac cipher hash kdf xof signature
"""
    ## One set per line: words that name kinds of one thing (Def. 3).

proc stemOf*(w: string): string {.role: sanitizer, tag: "stats".} =
  ## w: one word. Lower case, plural cut off:
  ##   Entries -> entry   bytes -> byte   status -> status   ms -> ms
  result = w.toLowerAscii()
  if result.len <= 3:
    return
  if result.endsWith("ies") and result.len > 4:
    return result[0 ..< result.len - 3] & "y"
  if result.endsWith("sses") or result.endsWith("ches") or
      result.endsWith("shes") or result.endsWith("xes"):
    return result[0 ..< result.len - 2]
  if result.endsWith("s") and not (result.endsWith("ss") or
      result.endsWith("us") or result.endsWith("is")):
    return result[0 ..< result.len - 1]

proc addKinLine(K: var KinIndex, line: string) {.role: truthBuilder,
    tag: "stats".} =
  ## K: the index. line: one group line of `kinText`.
  var
    t: string = line.strip()
    head: string = ""
    rest: string = ""
    w: seq[string] = @[]
    g: int = K.heads.len
  if t.len == 0 or t.startsWith("#"):
    return
  head = stemOf(t.split(' ')[0])
  rest = t[t.find(' ') + 1 .. ^1]
  K.heads.add(head)
  K.words.mgetOrPut(head, @[]).add(KinEntry(group: g, closeness: 1.0))
  for part in rest.split(','):
    w = part.strip().splitWhitespace()
    if w.len == 2:
      K.words.mgetOrPut(stemOf(w[0]), @[]).add(KinEntry(group: g,
        closeness: parseFloat(w[1])))

proc buildKinIndex*(kin, alternatives: string): KinIndex {.role: truthBuilder,
    tag: "stats".} =
  ## kin/alternatives: the two tables as text. The index they make.
  var
    n: int = 0
  result = KinIndex(heads: @[], words: initTable[string, seq[KinEntry]](),
    alternatives: initTable[string, seq[int]]())
  for line in kin.splitLines():
    addKinLine(result, line)
  for line in alternatives.splitLines():
    if line.strip().len == 0:
      continue
    for w in line.splitWhitespace():
      result.alternatives.mgetOrPut(stemOf(w), @[]).add(n)
    n = n + 1

const
  kinIndex*: KinIndex = buildKinIndex(kinText, alternativesText)
    ## Built while compiling: reading it is free and safe on any thread.

proc kin*(a, b: string): float {.role: math, tag: "stats".} =
  ## a, b: two words. Def. 2: 1 when equal, the best product of
  ## closeness when they share a group, 0 otherwise.
  var
    sa: string = stemOf(a)
    sb: string = stemOf(b)
    A: seq[KinEntry] = @[]
    B: seq[KinEntry] = @[]
  result = 0.0
  if sa == sb:
    return 1.0
  A = kinIndex.words.getOrDefault(sa)
  B = kinIndex.words.getOrDefault(sb)
  for x in A:
    for y in B:
      if x.group == y.group:
        result = max(result, x.closeness * y.closeness)

proc areAlternatives*(a, b: string): bool {.role: parser, tag: "stats".} =
  ## a, b: two words. True when they are two kinds of one thing (Def. 3).
  var
    sa: string = stemOf(a)
    sb: string = stemOf(b)
  result = false
  if sa == sb:
    return
  for x in kinIndex.alternatives.getOrDefault(sa):
    if x in kinIndex.alternatives.getOrDefault(sb):
      return true

proc canonWord*(w: string): string {.role: parser, tag: "stats".} =
  ## w: one word. The head of its closest group when that is 0.9 or
  ## nearer, else the word itself (plural cut off):
  ##   addr -> address   size -> length   count -> count
  var
    best: float = 0.0
    s: string = stemOf(w)
  result = s
  for e in kinIndex.words.getOrDefault(s):
    if e.closeness >= 0.9 and e.closeness > best:
      best = e.closeness
      result = kinIndex.heads[e.group]

proc nameWords*(s: string): seq[string] {.role: parser, tag: "stats".} =
  ## s: a name, camelCase or snake_case. Its words, lower case:
  ##   DacParityShard -> dac, parity, shard   max_frame -> max, frame
  ##   AMEHello -> ame, hello
  var
    w: string = ""
    i: int = 0
  result = @[]
  while i < s.len:
    if not s[i].isAlphaNumeric():
      if w.len > 0:
        result.add(w.toLowerAscii())
      w = ""
      i = i + 1
      continue
    if s[i].isUpperAscii() and w.len > 0 and (not w[^1].isUpperAscii() or
        (i + 1 < s.len and s[i + 1].isLowerAscii())):
      result.add(w.toLowerAscii())
      w = ""
    w.add(s[i])
    i = i + 1
  if w.len > 0:
    result.add(w.toLowerAscii())

proc canonName*(s: string): string {.role: parser, tag: "stats".} =
  ## s: a field name. Its words made canonical and joined:
  ##   msgLen -> message length   addr -> address   peerAddr -> peer address
  var
    W: seq[string] = @[]
  for w in nameWords(s):
    W.add(canonWord(w))
  result = W.join(" ")

proc bestKin(w: string, B: seq[string]): float {.role: math, inline,
    tag: "stats".} =
  ## w: one word. B: the other name's words. Its best kin among them.
  result = 0.0
  for x in B:
    result = max(result, kin(w, x))

proc swapOf(A, B: seq[string]): string {.role: parser, tag: "stats".} =
  ## A, B: two names' words. "a|b" when they differ in exactly one place
  ## and those two words are alternatives; "" otherwise.
  var
    i: int = 0
    at: int = -1
  result = ""
  if A.len != B.len or A.len == 0:
    return
  while i < A.len:
    if stemOf(A[i]) != stemOf(B[i]):
      if at >= 0:
        return
      at = i
    i = i + 1
  if at >= 0 and areAlternatives(A[at], B[at]):
    result = A[at] & "|" & B[at]

proc nameKin*(A, B: seq[string]): NameKin {.role: math, tag: "stats".} =
  ## A, B: two names' words, repo prefix already left out.
  ## share: each word scores its best kin in the other name, over all
  ## words of both; a kin last word (Shard, Result) lifts it halfway to 1.
  ## A one-word swap of alternatives (Def. 3) is at least 0.9.
  var
    sum: float = 0.0
  result = NameKin(share: 0.0, swap: false, swapped: "")
  if A.len == 0 or B.len == 0:
    return
  for w in A:
    sum = sum + bestKin(w, B)
  for w in B:
    sum = sum + bestKin(w, A)
  result.share = sum / float(A.len + B.len)
  if kin(A[^1], B[^1]) >= 0.8:
    result.share = (result.share + 1.0) / 2.0
  result.swapped = swapOf(A, B)
  if result.swapped.len > 0:
    result.swap = true
    result.share = max(result.share, 0.9)
