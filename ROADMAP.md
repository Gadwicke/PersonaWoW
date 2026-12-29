# Roadmap

Where Persona is headed. Versions are in order, without dates; anything here may
move as testing and feedback come in.

## 0.2: Foundations

Released (0.2.0).

- **Compatibility between versions.** Settle what an older copy of the addon does
  when it meets a newer one, before any new kinds of messages are added. The
  rules are written down in [PROTOCOL.md](PROTOCOL.md).
- **Retail build.** Forever runs a modified retail client, so the same addon should
  serve both.
- **Other profile addons.** Read your identity and character card from MyRolePlay
  and XRP as well as Total RP 3. They share a common profile format, so one reader
  should cover them and any other addon that uses it.
- **A simple profile of its own.** For people who use no profile addon: an
  editable name, colour, portrait and About text for your main identity, plus a
  few basic fields (title, race, class, age, "currently") on every Persona
  character and NPC. A profile addon's details take precedence when you have one.
  These profiles show on Persona's character cards only.
- **Invite safety.** Respect the game's ignore list, and add an option to accept
  invitations only from friends and guild members.
- **In-game verification.** Work through everything that has so far only been
  checked outside the game: the Classic and Modern themes, cross-faction scenes,
  the tooltip badge on Total RP 3's tooltip, portraits and character cards.

## 0.3: Invites

Released (0.3.1).

- **Invite from menus.** Invite someone to a scene from Persona's own lists and
  cards, and from the game's right-click player menu.
- **A link for people without the addon.** When you invite someone who doesn't have
  Persona, offer a one-click whisper telling them where to get it.
- **Spinoff scenes.** Start a new scene from an existing one, inviting the same
  members and linking back to where it came from.

## 0.4: Circles

Released (0.4.0).

Organizer tools need a notion of a group that outlasts a single scene.

- **Circles.** A named group with members and organizers, kept in sync the same
  way scenes are.
- **Guild circles.** Created from your guild; membership follows the roster and
  news reaches everyone online at once.
- **Free circles.** Invite-based, for communities and groups that span guilds.
- **Your scenes on all your characters.** Scenes are kept once for the account;
  a character that is not a member writes as one of your characters who is.
- **In-game communities** are not used directly: addons can read a community's
  member list, but no hidden channel to a community is documented. A community is
  mirrored as a free circle. Filling a circle from a community's member list is a possible later
  addition.

## 0.5: Organizer tools

In progress.

- **Events.** A time, a description, signups and reminders, owned by a circle or a
  scene.
- **Calendar.** A matching entry in the in-game calendar.
- **Group invites.** Invite everyone who signed up to a party or raid.

## Later, unscheduled

- Search within a scene, scene notes, reactions.
- Fill a circle from an in-game community's member list.
- A Wago listing and translations.
- Compacting archived scenes so saved data stays small.
- Moving stories between Persona and other tools. Nothing is planned yet, but it
  shapes the principle below.

## Principle: keep data portable

Whatever is added should be easy to carry elsewhere later.

- **Stable IDs.** Every scene, post, character, circle and event keeps a permanent
  ID that does not depend on a WoW character name.
- **Plain data.** Stored records hold text, numbers and timestamps; nothing that
  only means something inside the game client.
- **A documented format.** The saved-data layout is written down alongside the
  compatibility rules, in [PROTOCOL.md](PROTOCOL.md).
