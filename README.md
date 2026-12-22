# Persona

Private, invite-only roleplay scenes for World of Warcraft: Forever. Write long-form
roleplay together from anywhere in the world, post as any character, keep
in-character and out-of-character chat apart, and share one synced story record.

Persona does not post to `/say` or `/emote`. Everything is exchanged quietly between
members who have the addon, so a scene works whether you are standing together or on
opposite continents.

**Status:** early (0.1.0). It is in active testing and not every feature has been
exercised in the live client yet. Expect rough edges.

## Features

**Scenes**
- Invite-only rooms. Members can be anywhere; no party, raid or guild needed.
- Every member keeps the full record. Anyone who was offline catches up from
  whoever is online when they return.
- Rename, describe, archive, leave, or remove members.

**Writing**
- Two streams per scene: the in-character story, and an out-of-character side panel
  with its own draft, unread marker and typing indicator.
- `*Narration*` is set in italics on its own lines, apart from dialogue. A post of
  `***` becomes a scene break.
- Bold, italic, strikethrough and code formatting, with a toolbar.
- Posts up to 6,000 characters. Edit or delete your own posts; change which
  character a post belongs to.
- Advisory turn order, typing indicators, delivery ticks, word counts.
- Export the story as plain text or HTML.

**Characters**
- Your default identity follows your Total RP 3 profile (name, colour, icon), or
  your WoW character if you don't use Total RP 3.
- Post as your other Total RP 3 profiles, or create extra characters and NPCs that
  are shared across your account.
- Portraits: an icon, a piece of game art, a live face render for people in your
  group, or the stock race portrait.
- Character cards show the author's Total RP 3 summary (title, race, age, "currently",
  about text and so on), fetched from them when you open the card. The viewer does
  not need Total RP 3.

**Interface**
- Resizable window with collapsible scene and member lists, down to a narrow
  column that sits at the edge of the screen.
- A minified strip and pop-up notifications, both movable in Edit Mode.
- Themes that match the game's own frames (Forever, Classic, Modern) and popular
  UI packs (ElvUI, EllesmereUI, GW2 UI and others).
- Choose fonts for the story, narration and interface. LibSharedMedia fonts are
  offered when installed.
- An optional tooltip badge shows which players also use Persona.

## Installing

Copy this folder into `World of Warcraft/_forever_/Interface/AddOns/` and make sure
it is named `Persona` (not `PersonaWoW`), then restart the game. A full restart is
needed the first time so the bundled italic font is picked up.

Optional, detected automatically: Total RP 3, LibSharedMedia-3.0, ElvUI.

## Using

| Command | What it does |
|---|---|
| `/persona` or `/prp` | Open or close the window |
| `/persona options` | Themes, fonts, opacity, tooltip badge |
| `/persona mini` | Switch to the minified strip |
| `/persona edit` | Move the strip and pop-up in Edit Mode |
| `/persona font <10-22>` | Story text size |
| `/persona sound`, `/persona toast` | Toggle notification sound and pop-ups |
| `/persona debug` | Print layout details, for bug reports |

To start: open the window, create a scene, and invite someone by character name.
They need Persona installed to receive the invitation.

## Limits worth knowing

- **Everyone in a scene needs the addon.** People without it see nothing.
- **No server.** Posts travel directly between members, so a post you write while
  nobody else is online is delivered the next time you are online together.
- **No image uploads.** Addons cannot transfer files. Portraits are chosen from art
  that is already in the game.
- **Cross-faction scenes are untested.**

## What's next

See [ROADMAP.md](ROADMAP.md) for planned features and [CHANGELOG.md](CHANGELOG.md) for
what has shipped.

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
