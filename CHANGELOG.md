# Changelog

## 0.5.0-beta3 (2027-01-02)

- Fix: two people who were both on characters outside a scene could not find
  each other, since each was writing to a name that was offline. Persona now
  recognises someone who is online in another scene as the player of a
  missing member, tries the other characters it has seen someone use, and a
  third member who is online with both tells each where the other is.
  Also released as 0.4.2.

## 0.5.0-beta2 (2026-12-29)

- Fix: a character made after your other characters last spoke to someone
  could not take their place in a scene. It saw everyone as offline and its
  posts did not arrive. Characters are now recognised by a secret kept with
  your account's saved data, not only by a list of names sent in advance.
  Each member character, or one already writing for it, has to be online with
  the other person once on this version before it takes effect for them.
  Also released as 0.4.1.

## 0.5.0-beta1 (2026-12-28)

- **Events.** Set a date for a circle or a scene: a name, a time, a place and a
  description. Open them from the Events button under the scene list, or with
  `/persona events`. Everyone sees the time in their own time zone.
- **Signups.** Answer Going, Maybe or Can't make it; everyone in the circle or
  scene sees who is coming. People who were offline catch up when they are
  next online with someone who has the event.
- **Reminders.** A pop-up and a chat line when an event is added, when one you
  signed up for moves or is cancelled, fifteen minutes before it starts, and
  when it starts.
- **Who can set dates.** In a circle, its organizers. In a scene, any member;
  the event's maker and the scene's owner can change or cancel it. A guild
  circle's events reach guildmates over the guild channel.
- **Calendar.** "Calendar" puts an event in the game's own calendar for your
  character.
- **Group invites.** "Invite to group" invites everyone who signed up as going
  to your party or raid.

## 0.4.0 (2026-12-25)

- **Circles.** A circle is a named group that outlasts a scene: the people you
  write with, a community, or a guild. Open them from the Circles button under
  the scene list, or with `/persona circles`.
- **Invite-only circles.** Create one, invite people by name, from the
  right-click menu on a player, or from Persona's member lists and character
  cards, and choose which members are organizers.
  Organizers invite and remove members and edit the circle's details.
- **Guild circles.** A guild master, or the rank below, can set one up for the
  guild. Its members are the guild roster, its organizers are the ranks the guild
  master chooses, and guildmates online with Persona get it straight away.
- **Scenes for a circle.** "New scene" in a circle starts a scene and invites its
  members together. For a guild, that is the members online with Persona.
- People in one of your circles count as known when invitations are limited to
  people you know.
- **Your scenes on all your characters.** Scenes are now kept once for the
  account instead of once per character. Log into any character and every
  scene your characters are in is there, with its full history.
- **Write from any character.** On a character that is not in a scene, you
  read and write as your character who is. The other members see that member
  character; the name of the character you are really on is not shown to
  them. If several of your characters are in the scene, the scene menu lets
  you choose which one to write as. An option turns this off, leaving such
  scenes readable only.
- **No invitations between your own characters.** Inviting one of your own
  characters, by name or from "Add one of my characters" in the scene menu,
  puts them straight in. A character sitting in can also join under its own
  name from the scene menu.
- History saved by earlier versions moves over the first time each character
  logs in. Where two characters hold copies of the same scene, the copies are
  merged: every post either had is kept, and the newer version of each post
  and of each member's status wins.
- Writing from a non-member character needs the other members to be on this
  version, and each of your characters has to have logged in once since
  updating. Until then, posts written that way wait and are delivered the
  next time the member character itself is online.
- `/persona net` prints what Persona has sent and received since login, for
  tracking down connection trouble.
- Fixed: someone removed from a scene while offline was never told, and kept
  seeing themselves as a member.

## 0.3.1 (2026-12-24)

- Fixed: a character returning to a scene could stay cut off from it. If
  people had joined while that character was away, and they were the only
  members online, it never learned of them: it saw nobody online, received
  no posts, and they did not see it. It now catches up from them, within a
  few minutes of logging in. Only the returning character needs the update.

## 0.3.0 (2026-12-24)

- **Invite from right-click menus.** Right-click a player, a name in chat, or a
  group, friend or guild member and choose Persona > Invite to scene. Pick one
  of your scenes or start a new one with them. An option turns this off.
- **Invite from inside Persona.** The member list and character cards can
  invite someone to another of your scenes, or to a new one.
- **A link for people without the addon.** When someone online doesn't answer an
  invitation, Persona offers to whisper them where to get it. Nothing is sent
  unless you click.
- **Spinoff scenes.** "Spin off a new scene" starts a scene that continues the
  current one and invites the same members. Each scene links to the other.
- **Sync progress.** The member list shows when someone's copy of the story is
  behind yours or ahead of it, and how far sending or receiving has got. Hover
  for details.
- Scene owners can cancel a pending invitation from the member list.
- Fixed a scene that never sent its story to a new member. If their game clock
  ran a few seconds behind yours and they accepted quickly, your copy kept them
  as "invited" for good. Scenes already stuck this way repair themselves.
- Posts and membership changes now keep their order when two players' clocks
  disagree.

## 0.2.0 (2026-12-23)

- **Retail.** The same addon now loads on the Retail client as well as Forever.
- **MyRolePlay and XRP.** Your name, colour, icon and character card are read
  from any addon that publishes a profile in the shared roleplay-profile format,
  not only Total RP 3.
- **A simple profile of its own.** With no profile addon, you can set your name,
  colour, portrait, title, race, class, age, "currently" and an About text in
  the Characters window. Extra characters and NPCs get the same fields.
- **Safer invitations.** Invitations from players on your ignore list are never
  shown. A new option shows invitations only from friends, Battle.net friends,
  guild members, people in your group, and people you already write with.
- **Versions work together.** Copies of Persona now tell each other which
  version they speak, keep anything a newer version adds to a message or scene,
  and say so plainly when two versions cannot share scenes.
- **Update notice.** You are told once per session when someone you write with
  has a newer release.
- **Scrollbar.** The story and out-of-character lists have a draggable scrollbar
  with jump-to-start and jump-to-end buttons.
- Fixed the writing box disappearing when the window was dragged very narrow.

## 0.1.0 (2026-12-20)

First public release, for the Forever client.

- Invite-only scenes synced between members anywhere in the world.
- Separate in-character and out-of-character streams.
- Narration set apart from dialogue in italics; scene breaks; text formatting.
- Post as your Total RP 3 profiles or as your own extra characters and NPCs.
- Portraits from icons or game art, and character cards showing the author's
  Total RP 3 summary.
- Themes matching the game's frames and popular UI packs; font choices.
- Minified strip, pop-up notifications, and an optional tooltip badge.
- Export a scene as plain text or HTML.
