# Persona

**Write long-form roleplay together, from anywhere in the world.**

Persona gives your roleplay a room of its own: private, invite-only scenes where
everyone writes into one shared story. Nothing is posted to `/say` or `/emote`, so
there is no range limit, no chat noise, and no splitting a paragraph into five
messages.

**For World of Warcraft: Forever (1.60.1) and Retail · Early release, in active testing**

## Why Persona?

- **Distance doesn't matter.** Scene members can be in different zones or on
  different continents. No party, raid or guild is needed.
- **The story is kept.** Every member holds the full record. If you were offline,
  you catch up from whoever is online when you return.
- **Room to write.** Posts can be up to 6,000 characters, with narration set apart
  from dialogue.
- **In character stays in character.** Out-of-character chat has its own panel
  beside the story, not in the middle of it.

## Getting started

1. Type `/persona` to open the window.
2. Create a scene and give it a title.
3. Invite your writing partners by character name. They need Persona too.
4. Choose who you are writing as, and post.

## Features

**Scenes**
- Invite-only rooms that sync between members wherever they are.
- Invite by name, from your target, or from the right-click menu on a player
  or a name in chat. If they don't have Persona, one click whispers them where to
  get it.
- Spin off a new scene that continues the current one with the same members.
- Your scenes follow you across your characters: read and write from any of
  them, as the character who is a member. Your own characters join without an
  invitation.
- Rename, describe, archive or leave a scene; remove members.
- An advisory turn order, typing indicators and delivery ticks.

**Circles**
- A circle is a group that outlasts a scene: the people you write with, a
  community, or a guild. Start a scene for a circle and its members are invited
  together.
- Invite-only circles with organizers who invite, remove and edit.
- A guild circle follows the guild roster, with the guild's upper ranks as
  organizers, and reaches guildmates the moment they are online.

**Writing**
- Two streams per scene: the in-character story and an out-of-character side
  panel, each with its own draft and unread marker.
- `*Narration*` appears in italics on its own lines, apart from dialogue. A post of
  `***` becomes a scene break.
- Bold, italic, strikethrough and code formatting from a toolbar.
- Edit or delete your own posts, or change which character a post belongs to.
- Export the story as plain text or HTML.

**Characters**
- Your identity follows your roleplay profile if you have one: Total RP 3,
  MyRolePlay, XRP or any addon that shares profiles the same way.
- No profile addon? Persona has a simple profile of its own: name, colour,
  portrait, title, race, class, age, "currently" and an About text.
- Post as your other Total RP 3 profiles, or create extra characters and NPCs
  shared across your account.
- Portraits from an icon, a piece of game art, a live face render for people in
  your group, or the stock race portrait.
- Character cards show the author's profile summary: title, race, age,
  "currently", about text and more.

**Interface**
- A resizable window with collapsible scene and member lists, down to a narrow
  column that sits at the edge of your screen.
- A minified strip and pop-up notifications, both movable in Edit Mode.
- Themes that match the game's own frames and popular UI packs.
- Your choice of fonts for the story, narration and interface.

## Commands

| Command | What it does |
|---|---|
| `/persona` or `/prp` | Open or close the window |
| `/persona circles` | Open your circles |
| `/persona events` | Open the events you can go to |
| `/persona options` | Themes, fonts, opacity, tooltip badge |
| `/persona mini` | Switch to the minified strip |
| `/persona edit` | Move the strip and pop-up in Edit Mode |
| `/persona font <10-22>` | Story text size |
| `/persona sound` | Turn the notification sound on or off |
| `/persona toast` | Turn pop-up notifications on or off |
| `/persona debug` | Print layout details for a bug report |
| `/persona sync` | Print how the open scene's history is syncing, for a bug report |
| `/persona net` | Print what has been sent and received since login, for a bug report |

## Works with

- **Total RP 3, MyRolePlay, XRP.** Persona reads your profile for your name,
  colour, icon and character card. It does not replace your profile addon, and
  your writing partners do not need one to see your card.
- **ElvUI, EllesmereUI, GW2 UI.** Matching themes; the ElvUI theme follows your
  ElvUI colours.
- **LibSharedMedia.** Any fonts it provides are offered in the font pickers.

**Events**
- Set a date for a circle or a scene, with a place and a description. Times are
  shown in each person's own time zone.
- Sign up as going, maybe or not; see who is coming.
- Reminders before it starts, an entry in the game's calendar, and one click to
  invite everyone who signed up to your group.

## Good to know

- **Everyone in a scene needs Persona.** People without it see nothing.
- **There is no server.** Posts travel directly between members. A post written
  while nobody else is online is delivered the next time you are online together.
- **Who can invite you.** Players on your ignore list never can. An option limits
  invitations to friends, guild members, your group and people you already write
  with.
- **Writing from another character.** When you write in a scene from a character
  that is not a member, the others are shown your member character, not the one
  you are on. That name is hidden by Persona's display only: the game still
  delivers the hidden messages from the character you are logged into.
- **What is sent, and to whom.** Scene content goes only to that scene's members.
  A circle's member list goes only to its members. In a guild, Persona tells
  guildmates' copies of the addon that you use it.
  With the tooltip badge on, Persona also quietly asks players you mouse over
  whether they use it; turn the badge off in the options to stop that.
- **No image uploads.** Addons cannot transfer files, so portraits are chosen from
  art already in the game.
- **Cross-faction scenes** work between Battle.net friends. Between players of
  opposite factions who are not friends, they have not been tested and the game
  may not allow it.

## Roadmap

- **Next:** polishing the organizer tools.

The full plan is in [ROADMAP.md](ROADMAP.md); what has shipped is in
[CHANGELOG.md](CHANGELOG.md). How copies of Persona talk to each other, and what
they store, is described in [PROTOCOL.md](PROTOCOL.md).

## Installing by hand

Most people should install through an addon manager. To install from a download,
put the folder in `World of Warcraft/_forever_/Interface/AddOns/` (or `_retail_`) and make sure it
is named `Persona`, then restart the game. A full restart is needed the first time
so the bundled italic font is picked up.

## Feedback

Bug reports and ideas are welcome on the
[issue tracker](https://github.com/Gadwicke/PersonaWoW/issues). When reporting a
layout problem, include the output of `/persona debug`.

Made by Gadriella Eisenhart on Forever NA-RP. Say hi in-game and let me know what you think!

## Credits and licences

Persona is released under the MIT licence (see `LICENSE`).

Bundled third-party code and assets keep their own licences:

- [LibStub](https://www.wowace.com/projects/libstub) and
  [ChatThrottleLib](https://www.wowace.com/projects/chatthrottlelib)
- [LibDeflate](https://github.com/SafeteeWoW/LibDeflate) (`Libs/LibDeflate/LICENSE.txt`)
- [LibEditMode](https://github.com/p3lim-wow/LibEditMode) (`Libs/LibEditMode/LICENSE.txt`)
- Liberation Sans Italic, SIL Open Font License (`Fonts/LiberationSans-LICENSE.txt`)

World of Warcraft is a trademark of Blizzard Entertainment. This addon is not
affiliated with or endorsed by Blizzard.
