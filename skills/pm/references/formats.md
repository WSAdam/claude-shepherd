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
8. **Risks and mitigations**: numbered, the worst first.
9. **Decisions to confirm**: each open `[DECIDE — D-<slug>]` with its options and the default
   already written into the body.
10. **Settled**: decisions made, with the date. Scope changes from `/pm add` are recorded here.
11. **Later**: asks that were parked.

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

## Admin

- US-005: As an **owner**, I want to see today's paid bookings, so that I can prepare.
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

With those three files, `~/.claude/cc-pm.sh status` reads: US-001 Shipped before plan, US-002
To verify, US-003 In progress, US-004 Planned, US-005 Scoped, F-01 To verify (needs live run),
F-02 Scoped, and one open item with no story.
