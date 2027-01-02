# Protocol and saved data

How copies of Persona talk to each other, what they store, and the rules that
keep different versions working together. This is a reference for contributors
and for anyone writing a tool that reads Persona's data.

Current protocol version: **4**. Oldest version still accepted: **1**.
Version 3 added circles; a copy on version 1 or 2 ignores everything about them.
Version 4 added sitting in (see Identities); older copies ignore packets sent
that way. Version 5 added events; they are only sent to copies on version 5 or
later.

## Compatibility rules

These are promises later versions must keep.

1. **Unknown packet kinds are ignored.** A new kind of packet can be added at any
   time; older copies drop it silently.
2. **Unknown fields in a known packet are ignored.** New optional fields can be
   added to existing packets.
3. **Extra fields are carried, not dropped.** A message and a scene's details may
   each hold a table `z` of fields the receiving version does not understand. It
   is stored, and passed on unchanged whenever that message or scene is sent to
   someone else. A newer version puts anything it adds to a message or scene in
   `z`, so an older member relaying history does not strip it. (Version 1 did not
   do this; that is the difference between versions 1 and 2.)
4. **A change to a message raises its revision.** Copies compare messages by id
   and revision only, so anything that alters a message, including its `z`, must
   raise `r`. A change to a scene's details must raise its stamp `mt`.
5. **Each side states what it speaks.** `hi`, `inv`, `who` and `iam` carry `v`
   (the sender's protocol version) and `mv` (the oldest version it accepts). If
   either side's version is below the other's minimum, nothing from that player
   is applied, both players are told once, and no scenes are shared until the
   older copy updates.
6. **Breaking changes raise the minimum.** A change that cannot follow rules 1
   to 4 raises both `v` and `mv`. This should be rare.

`z` limits: at most 24 keys; keys are short strings of letters, digits and `_`,
or small whole numbers; values are strings (up to 512 bytes), numbers, booleans,
or one nested table of the same; about 2 KB in total. Anything else is refused.

Extra fields in use:

| Where | Field | Meaning |
|---|---|---|
| Scene details | `sf` | Id of the scene this one continues (a spinoff) |
| Scene details | `sn` | That scene's title when the spinoff was made |
| Scene details | `ci` | Id of the circle the scene was started for |
| Scene details | `cn` | That circle's name when the scene was made |

## Transport

- Hidden addon whispers (`C_ChatInfo.SendAddonMessage`, type `WHISPER`) under the
  prefix `PersonaRP`, queued through ChatThrottleLib.
- A packet is a table, serialised by `Codec.lua` (strings, numbers, booleans and
  nested tables; nothing is ever evaluated). Packets over about 160 bytes are
  compressed with LibDeflate when that makes them smaller.
- A packet is split into parts of up to 252 bytes. Each part starts with a
  control byte (first, middle or last) and a two-character stream id.
- Every packet has a kind, `k`.
- Guild circles also use the guild's hidden addon channel (type `GUILD`), with the
  same prefix and the same splitting. Only `ghi` and `gc` are accepted from it.

## Identities

A player is identified by character name: `Name-Realm` on most clients, or
`Given Family` on clients with regional unique names (Forever). Scenes, messages
and characters each have their own random id and never depend on a player's name
for identity, only for authorship and membership.

Stamps are milliseconds on the server clock.

### Sitting in

A player's characters share one copy of each scene. A character that is not a
member of a scene may act there for one of the player's characters who is (the
*seat*). Nothing in the scene's record changes: posts are authored by the seat
and the member list is untouched.

- Every packet sent on a seat's behalf carries `as` (the seat's name). A packet
  about a scene gets it automatically; a `hi` sent for a seat lists only the
  scenes used through that seat and carries no invitations or circles.
- A receiver accepts `as` only if the seat named the sender beforehand. Each
  `hi` a character sends under its own name carries `sb`: for every other
  character of the player, two 32-bit hashes of the pair of names, printed as
  one decimal string. The names themselves are not sent. A `hi` from an accepted
  stand-in may carry `sb` for its seat too. A sender also passes if it was named
  by another member who named the seat and was named by the seat in return.
- A character made later cannot have been named, so there is a second way in.
  The account keeps a random secret (`key`). A `hi` sent as a seat, by the seat
  or by a stand-in, carries `sk`: the first 32 hex digits of
  SHA-256("persona-check" 0x01 proof), where proof is the first 32 hex digits of
  SHA-256(key 0x01 seat 0x01 receiver), names in lower case. The receiver keeps
  `sk` per seat and per own character. A stand-in's `hi` also carries `pf`, the
  proof itself. A `hi` from a sender not yet named is accepted if `pf` matches
  the stored `sk`, and the sender counts as named from then on. A proof shown
  to one person is useless with any other.
  Anything else with `as` is dropped.
- Two stand-ins cannot reach each other by the seats' names, which are both
  offline. Each client therefore keeps the last four characters it accepted
  for a seat (`standIns`) and, when greeting a member not known to be online,
  sends the same `hi` to those as well, with `to` set to the seat. It does
  the same with anyone online under their own name whom the member named in
  `sb`. A `hi` with `to` naming a character the receiver is not sitting in
  for is ignored. For
  characters never seen, a member who has a route to two seats that share a
  scene sends each `rt` `{ m = the other seat, via = its stand-in }`. The
  receiver takes it only as a hint from a fellow member of a scene with `m`:
  it greets `via` with `to = m`, and the usual checks decide the rest.
- Once accepted, the receiver treats the packet as coming from the seat and
  sends what is meant for the seat to the stand-in instead, adding `to` (the
  seat's name) so the stand-in knows which of its player's characters is meant.
  That lasts until the seat goes offline or sends something itself.

## Packets

| Kind | Purpose | Main fields |
|---|---|---|
| `hi` | Presence and a summary of shared scenes and circles | `v`, `mv`, `av` (addon version), `q` (reply wanted), `sc` (scene id to `{ h, m, n, c }`: message hash, details hash, message count, current character), `pi` (pending invitation ids), `ci` (circle id to `{ h, t }`: fingerprint, stamp of the latest change held), `pc` (pending circle invitation ids) |
| `bye` | Going offline | |
| `inv` | Invitation to a scene | `s` (scene details), `v`, `mv` |
| `dec` | Invitation declined | `s` (scene id) |
| `meta` | Scene details and membership | `s` (scene details) |
| `msg` | A message, new or revised | `s` (scene id), `m` (message), `b` (sent as part of catching up) |
| `ack` | A message arrived | `s`, `i` (message id), `r` (revision) |
| `dig` | Per-day hashes, to find where two copies differ | `s`, `b` (day to hash) |
| `ivl` | What one side holds for a day | `s`, `d` (day), `i` (message id to revision) |
| `want` | Request for specific messages | `s`, `i` (list of ids) |
| `typ` | Typing notice | `s`, `m` (`ic` or `ooc`) |
| `pres` | Which character a member is writing as | `s`, `c` (character or `false`) |
| `pq` | Request for a character's profile | `s`, `n` (character name) |
| `pf` | A character's profile | `s`, `n`, `p` (profile or `false`) |
| `who` | "Do you use Persona?" (tooltip badge) | `v`, `mv` |
| `iam` | Answer to `who` | `v`, `mv` |
| `cinv` | Invitation to a circle | `c` (the whole circle record), `v`, `mv` |
| `cdec` | Circle invitation declined | `c` (circle id) |
| `cmeta` | A circle record, or the part of it that changed | `c` (circle record) |
| `ghi` | Guild channel: "I use Persona" | `v`, `mv`, `av`, `g` (guild circle id), `mt` (stamp of the settings held), `q` (reply wanted) |
| `gc` | Guild channel: the guild circle's settings | `c` (guild circle settings) |
| `gh` | Whispered answer to a `ghi` that wanted a reply | `v`, `mv`, `g`, `mt` |

Packets about a scene are only acted on when both players are current members of
it, apart from invitations.

### Events

An event belongs to a scene (`o` = `s`) or a circle (`o` = `c`) and is held by
every member of it. Its details carry one stamp (`mt`) and each person's answer
carries its own; the later stamp wins. A cancelled event keeps its record with
`x` set, so the cancellation spreads. Events more than 30 days past are dropped
and no longer exchanged.

- `evs` carries whole events: `o`, `oi` (the owner's id), `s` (the scene id, for
  a scene's events) and `e`, a list of events. It is whispered to the members
  online, or sent on the guild channel for a guild's circle, whenever an event
  or an answer changes.
- `hi` carries `ev`: for each scene and invite-only circle the two share,
  `s:<id>` or `c:<id>` to `{ h, t }`, a fingerprint of its events and the stamp
  of the latest change held. Whoever holds the later stamp sends the events
  changed since the other's; with equal stamps and different fingerprints both
  send everything.
- `ghi` and `gh` carry `eh` and `et`, the same two values for the guild
  circle's events. A guildmate holding newer ones announces them on the guild
  channel after a random wait, unless someone else does first.

An event on the wire: `id`, `o`, `oi`, `ti` (name), `de` (description), `wh`
(place), `at` (start, a stamp), `du` (length in minutes), `by` (who made it),
`cr`, `mt`, `x` (cancelled) and `rs` (name to `{ s, t }`, where `s` is `y`, `m`,
`n` or absent for an answer taken back). An event is accepted from any current
member of its scene or circle; who may change one is enforced by the sender's
copy, as with scene details.

## Records

**Scene details** (`s` in `inv` and `meta`)

| Field | Meaning |
|---|---|
| `id` | Scene id |
| `ti`, `de` | Title and description |
| `ow` | Owner |
| `cr`, `mt` | Created stamp; stamp of the last change to the details |
| `ar` | Archived |
| `mb` | Members: name to `{ s, t, j }` (state `in`, `inv` or `out`; stamp of that state; stamp of joining) |
| `z` | Extra fields (rule 3) |

For the details as a whole, and for each member entry, the later stamp wins.

**Circle record** (`c` in `cinv` and `cmeta`)

| Field | Meaning |
|---|---|
| `id` | Circle id |
| `mb` | Members: name to `{ s, t, j, r }` (state, stamp and joining stamp as for scenes; `r` is `org` for an organizer) |
| `ti`, `de` | Name and description |
| `cr`, `mt` | Created stamp; stamp of the last change to the name or description |
| `z` | Extra fields (rule 3) |

A `cmeta` may carry only some members, and may leave out `ti`, `de`, `cr`, `mt`
and `z` together when the name and description did not change. For each member
entry, and for the name and description as a whole, the later stamp wins.

When two members greet each other and their fingerprints of a circle differ, the
one holding the later change sends the entries newer than the other's latest
stamp; if the stamps are equal both send the whole record. Someone who has left
answers a record that still lists them with their own `out` entry.

**Guild circle settings** (`c` in `gc`)

| Field | Meaning |
|---|---|
| `id` | Circle id, derived from the guild's name so every member computes the same one |
| `de` | Description |
| `o` | Organizer rank: members of this guild rank index or above (0 is the guild master) are organizers |
| `on` | Whether the circle has been set up |
| `mt`, `by` | Stamp of the change and who made it |

The later stamp wins, provided the roster says `by` may make the change: an
organizer for the description, the guild master for `o` and for turning the
circle off, and the guild master or the next rank for setting it up. A guild
circle's members are the guild roster and are not stored or sent.

**Message** (`m` in `msg`)

| Field | Meaning |
|---|---|
| `id` | Message id, chosen once by the author |
| `m` | Stream: `ic` or `ooc` |
| `a` | Author |
| `t` | Created stamp |
| `r`, `e` | Revision (0 when new); stamp of the last edit |
| `x` | Text |
| `d` | Deleted (the text is dropped and the record kept so the deletion spreads) |
| `cn`, `cc`, `ci` | Character name, colour (six hex digits) and portrait, as they were when written |
| `cr`, `cs`, `cu` | Author's race and sex, and whether the character is the author's own WoW character (for drawing a portrait) |
| `z` | Extra fields (rule 3) |

The higher revision wins; only the author creates revisions. Id, stream, author
and created stamp never change.

A portrait is an icon file id, a texture path, or a path followed by `#WxH`
giving the image's size so a square can be cut from it.

**Character** (`c` in `hi` and `pres`): `n` name, `c` colour, `i` portrait,
`b` short about text.

**Profile** (`p` in `pf`): `t` title, `f` list of `{ label, value }` pairs,
`cu` currently, `co` out-of-character note, `a` about text. All plain text.

## Saved data

Two saved variables, both plain tables of text, numbers and booleans.

**`PersonaDB`** (shared by the account)

| Key | Contents |
|---|---|
| `chars` | Extra characters and NPCs: id to `{ id, name, color, icon, bio, npc, profile }` |
| `selves` | Persona's own profile for each WoW character: `char:<name>` to `{ name, color, bio, profile }` |
| `portraits` | Portraits chosen for identities owned by a profile addon |
| `settings` | Options |
| `scenes` | Scene id to the scene: the details above under longer names (`title`, `desc`, `owner`, `created`, `metaTs`, `archived`, `members`, `extra`) and `msgs` (message id to message, as above) |
| `sceneState` | Per character, then per scene: `read` (what has been read in each stream) and `myChar` (who they write as) |
| `events` | Event id to the event, under longer names (`title`, `desc`, `where`, `at`, `dur`, `by`, `created`, `metaTs`, `x`, `rsvp`) with `o` and `oi` as on the wire |
| `mine` | The player's characters that have logged in with Persona: name to `{ class, at }` |
| `key` | The account's secret for proving that two characters share a player. Never sent |
| `seatChecks` | The `sk` each member gave: member name to own character (lower case) to value |
| `standIns` | Characters accepted in a member's place: member name to character name to when last seen |
| `siblings` | What each known member has said about their player's other characters: member name to a set of `sb` strings |

`profile` is `{ title, race, class, age, currently }`.

**`PersonaCharDB`** (per WoW character)

| Key | Contents |
|---|---|
| `scenes` | Only in data from before scenes were shared by the account; moved to `PersonaDB.scenes` at login and merged with any copy already there |
| `eventNotes` | Which reminders have been shown |
| `calendared` | Events put in the game's calendar, and the time they had then |
| `seats` | Scene id to the member character chosen to write as there, when several of the player's are in it |
| `invites` | Pending invitations |
| `declined` | Invitations turned down |
| `drafts` | Unsent text per scene and stream |
| `linked` | Players offered or sent the "where to get Persona" whisper, and when |
| `circles` | Circle id to the circle. An invite-based one holds `kind` (`free`), `name`, `desc`, `created`, `metaTs`, `members` and `extra`; a guild's holds `kind` (`guild`), `name`, `desc`, `orank`, `on`, `metaTs` and `by` |
| `circleInvites` | Pending invitations to circles |
| `circleDeclined` | Circles turned down or left, and when |
| `ui` | Window position and layout |
| `identity` | The name these records were saved under |

Delivery flags on a message (`ok`, `fail`) are local and never sent.
