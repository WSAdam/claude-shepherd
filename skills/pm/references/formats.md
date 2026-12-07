# The plan's file formats

Four files, all in the project's repo. Shepherd and `cc-pm.sh` parse three of them by line, so
the shapes below are exact where they say so. The examples are one small project; together they
parse cleanly (`tests/skill-pm.test.sh` runs them through `cc-pm.sh`).

## spec/product/spec.md

Prose, for people. Nothing parses it, so scale it to the project. A full one runs in this order;
drop sections a small project doesn't need, never the first four.

1. **Title and thesis**: the project in one paragraph.
2. **Status**: "scoping draft", "reverse-engineered from the shipped app", or "current as of
   <date>".
3. **Goals / Non-goals (v1)**: two short lists. Non-goals are what scope control checks an ask
   against, so make them concrete ("no multi-currency", not "keep it simple").
4. **Roles**: who uses it, one line each.
5. **The heart**: the one mechanism the design rests on.
6. **How it works**: components, the main flows, the data it keeps. Tables over paragraphs.
7. **Milestones**: a table, `M0` first, each a demoable capability and the stories it delivers.
   This table is parsed (for `/pm close`), so its shape is exact; see below.
8. **Risks and mitigations**: numbered, the worst first.
9. **Decisions to confirm**: each open `[DECIDE — D-<slug>]` with its options and the default
   already written into the body.
10. **Settled**: decisions made, with the date. Scope changes from `/pm add` are recorded here.
11. **Later**: asks that were parked.

The milestone table is the one part that is parsed:

- A table row whose **first cell is the milestone's id**, `M0`, `M1` … (bold is fine, and text
  after the id in that cell is ignored), is that milestone. Its title is the **second cell**.
- Its stories are **every id in the cells after the first**, in order. A journey id (`F-01`)
  counts too. List each id; a range like `US-001..US-009` is read as its two ends only.
- A row inside a code fence, and a second row with the same milestone id, are skipped.

```md spec.md
## Milestones

| Milestone | Delivers | Stories |
|---|---|---|
| **M0** | A guest can book and pay | US-001, US-002, US-003 |
| M1 | Declines and refunds | US-004, US-006, F-02 |
```

## spec/product/user-stories.md

Parsed by line. The rules:

- The intro and the role list are **prose**. Any `- ` or `* ` bullet is read as a story, so a
  bulleted role list becomes phantom stories with no area.
- A `## ` heading starts a capability area. Only `##` (not `#` or `###`).
- A story is one bullet that **leads with its id and a colon**: `- US-012: As a …`. Keep it on
  one line. The form is "As a `<role>`, I want `<capability>`, so that `<benefit>`"; the
  *so that* is mandatory.
- An id is capitals and digits, a hyphen, a number: `US-012`, `REQ-152`. `US-012` and `US-12`
  are the same id. Ids are never reused or renumbered.
- An edge or persistence state goes in a trailing italic note: `_(declined card)_`.
- Three notes of that shape are **states**, read exactly as written here (a note that merely
  starts with the word, like `_(dropped connection)_` or `_(after midnight)_`, is an edge note):
  - `_(after US-012, US-014)_`: the story **waits** on those stories (or journeys) until each one
    is Verified or shipped before the plan. Its stage is still derived from its checks; it also
    reads "waiting on US-012", and `/pm next` skips it. An id no story or journey declares is
    reported, and the story waits on it until that is fixed.
  - `_(dropped 2026-12-07: why)_`: the story is **dropped**. It leaves every count and the card
    chip, and its checks no longer count. The date and the reason are optional but worth writing.
    Keep the line, id and all: ids are never reused.
  - `_(parked: when <condition>)_`: the story is **parked** until the condition holds. It stays
    out of `/pm next` and the counts; `/pm status` and `/pm next` list it with its condition. A
    date after the word is optional (`_(parked 2026-12-01: when …)_`). To bring it back, delete
    the note.

  A note that drops a story beats one that parks it, and both beat `after`.
- Stories that shipped before the plan was adopted are named once, in a comment anywhere in the
  file: `<!-- plan-baseline: US-001..US-140, US-150 -->`. A range stays inside one prefix. A
  baseline story with no checks reads "Shipped before plan"; once it gets checks it is staged
  like any other.

```md user-stories.md
# Booking — User Stories

User stories derived from [spec.md](./spec.md). Two roles recur: the **guest**, who books and
pays, and the **owner**, who runs the shop.

<!-- plan-baseline: US-001 -->

## Booking

- US-001: As a **guest**, I want to pick a date and time, so that I get a slot that suits me.
- US-002: As a **guest**, I want to see only free slots, so that I never book a taken one. _(fully booked day)_

## Checkout

- US-003: As a **guest**, I want to pay by card, so that my booking is confirmed.
- US-004: As a **guest**, I want a declined card to keep my form filled, so that I can retry quickly. _(declined card)_
- US-008: As a **guest**, I want to pay by bank transfer, so that I avoid card fees. _(dropped 2026-12-07: the provider charges more than cards do)_

## Admin

- US-005: As an **owner**, I want to see today's paid bookings, so that I can prepare.
- US-006: As an **owner**, I want to refund a booking, so that a mistake is cheap to fix. _(after US-003)_
- US-007: As an **owner**, I want a monthly export, so that I can do my books. _(parked: when the accountant asks for one)_
```

## spec/product/flows.md

A journey is an end-to-end path a user takes across several stories. It is what you walk to
prove the stories work *together*. Parsed by line:

- A journey is a `## ` heading that **starts with its id**: `## F-01 Guest books and pays`.
  A `##` heading without an id ends the journey above it.
- A `Stories:` line under it lists the story ids it crosses, in order.
- Everything else (the steps, the `Expect:` line) is for people and for `/pm verify`.

```md flows.md
# Flows — Booking

End-to-end journeys. Each names the stories it crosses, in order.

## F-01 Guest books and pays

Stories: US-001, US-002, US-003

1. Guest opens the booking page and picks a date.
2. Picks a free slot.
3. Pays by card.

Expect: the booking shows as paid on the owner's list within a few seconds.

## F-02 Guest retries a declined card

Stories: US-003, US-004

1. Guest pays with a card that is declined.
2. The form stays filled, with the reason shown.
3. Guest pays with a second card.

Expect: one booking, paid once.
```

## TODO.md

The project's work list, which Shepherd imports into My List. A story's or journey's
**acceptance checks are the lines that lead with its id**. Parsed by line:

- `- [ ] text` open, `- [x] text` the work is in and its test is green, `- [~] text` the work
  is in and only a live run can prove it.
- The line **leads** with the id and a colon: `- [ ] US-003: …`. Two stories:
  `- [ ] US-003, US-004: …`. An id named later in the line is not a link.
- One physical line per item. Name the behaviour and, in parentheses at the end, the place.
- A check only a running app can prove carries `(needs live run)` from the moment it is written.
- Append only. Never reword, reorder or delete a line; only its checkbox token ever changes.
- Bugs and chores carry no id. That is fine: they show as unlinked work, not as an error.

```md TODO.md
# TODO

- [x] US-002: A slot someone has booked is not offered again (slots)
- [x] US-002: A fully booked day shows "no slots left" instead of an empty list (slots)
- [x] US-003: A test card payment marks the booking paid (checkout)
- [ ] US-003: The amount charged is the slot's price, to the cent (checkout)
- [ ] US-004: A declined card shows the decline reason (checkout)
- [ ] US-004: A declined card keeps every field filled (checkout)
- [ ] US-003, US-004: A declined card followed by a good one charges once (checkout)
- [~] F-01: Walk "Guest books and pays" end to end on staging (needs live run)
- [ ] Fix the flaky timezone test (tests)
```

With those files, `~/.claude/cc-pm.sh status` reads: US-001 Shipped before plan, US-002
To verify, US-003 In progress, US-004 Planned, US-005 Scoped, US-006 Scoped, waiting on US-003,
US-007 Parked, US-008 Dropped, F-01 To verify (needs live run), F-02 Scoped, and one open item
with no story. It counts six stories: the parked and the dropped one are listed apart. Milestone
M0 is short of US-002 and US-003 (neither is Verified yet), so `/pm close M0` could not accept it.

## spec/product/close-outs.md

Written by `/pm close`, newest last; nothing parses it, but the next close-out reads the last
section's action items, so keep each one word for word the same as its `TODO.md` line.

```md
## M0 close-out: 2026-12-20

Verdict: accepted with open items (the user accepted it with US-003 short of Verified)

| Story | Stage |
|---|---|
| US-001 | Shipped before plan |
| US-002 | Verified |
| US-003 | To verify |

Open items: US-003 waits on the user's click for one check.

Last close-out's action items: none (this is the first).

Action items:
- Add a test for the timezone edge in slot listing (tests; M0 close-out)
```

Each action item is also appended to `TODO.md` as an open line with **no story id** (an id would
make it one of that story's checks and move its stage), ending with the milestone's close-out in
the parentheses.
