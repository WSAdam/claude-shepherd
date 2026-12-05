# The init interview

The goal of `init` is a plan the user has **seen and signed off on**: what the project is, who it
is for, what is in and out, the stories, the journeys, and what gets built first. The interview
is how you find out what the repo can't tell you. It is not a questionnaire.

## Three rules

1. **Propose, don't interrogate.** For every unknown, work out the most likely answer and offer
   it as the default. "I'd treat multi-currency as out of scope for v1; correct me" gets a
   better answer, faster, than "do you need multi-currency?".
2. **Never block the document on an open question.** Write the default into the spec and mark it
   `[DECIDE — D-<slug>]`. The user can overturn it later; work can start now.
3. **Few rounds, batched.** At most **three** AskUserQuestion rounds, each with up to four
   related questions, the recommended option first. With Shepherd running these appear as
   buttons on the session's card, so keep each option to a few words and put the reasoning in
   its description. Everything that isn't a real either/or goes into the draft for the user to
   redline, not into a question.

Before round one, **read everything you can**: the README, package manifests, the routes or
entry points, the test names, `TODO.md`, any docs, any existing `spec/`. What the user typed
after `/pm init` is the brief. Do not ask anything the repo already answers.

## What to establish

These map one to one onto the sections of `spec.md` (see `formats.md`), so the interview is the
outline. Scale it to the project: a small tool needs a page, not twelve sections.

| Topic | What you need | Why it matters |
|---|---|---|
| **Thesis** | The project in one sentence, and the insight behind it. | If you can't say it in a sentence, you don't understand it yet. |
| **Roles** | Who uses it. Each becomes the "As a …" of the stories. | Stories without a real role are feature lists. |
| **Core job and main flow** | The one thing a user comes to do, start to finish. | This is the first journey and the first milestone. |
| **Non-goals** | What v1 deliberately does not do. | The highest-value answer in the interview. A plan with no non-goals has no scope to control. |
| **The heart** | The one mechanism or model everything else rests on. | It decides what must be proven first. |
| **Constraints** | Stack, hosting, budget, deadline, team, compliance. | They rule options out before you propose them. |
| **Hard forks** | The real either/or decisions. | Each becomes a `[DECIDE]` with a recommended default. |
| **Done** | What "finished" means here: tests, a live check, a deploy, a sign-off from someone. | It shapes every acceptance check you write. |
| **Milestones** | A ladder, `M0` first. | `M0` is the thinnest end-to-end thread that proves the riskiest assumption. |
| **Risks** | What could sink it, each with a mitigation. | The top risk should be attacked by an early milestone. |

## The three paths

### Greenfield

Open by reflecting back a first-cut thesis and three or four proposed non-goals from the brief.
Then:

- **Round 1**: roles, the core job, the non-goals (confirm or correct your proposals).
- **Round 2**: the hard forks you found, each with your recommendation, and what "done" means.
- **Round 3** (only if needed): the milestone order and anything round 2 opened up.

Write the files, then the sign-off.

### Existing code, no spec

The code is the truth about what exists; the user is the truth about what it is *for* and what
is missing. Reverse-engineer first:

- Derive roles, areas and stories from what the app actually does. One story per capability a
  user can see, in the canonical form. Leave out anything not shipped.
- Mark the spec's status line "reverse-engineered from the shipped app".
- Add the baseline comment (see `formats.md`) naming the stories that already shipped.

Then ask only what the code can't say:

- **Round 1**: who it is for and the thesis (confirm your reading); the non-goals.
- **Round 2**: what is unfinished or broken right now; which journeys matter most; what "done"
  means here; what is next.

New stories for unfinished and next work go in *without* the baseline, so they read Scoped.

### Spec already there

Someone already wrote `spec.md` and `user-stories.md` (often `rune:scope`). Keep their words.

- Give every story an id, in file order, by prefixing the line. Change nothing else on it.
- If the intro lists roles as bullets, rewrite that list as a prose sentence: a bullet above
  the first `##` heading is read as a story with no area.
- If the project already tags `TODO.md` lines with ids of its own (`REQ-152: …`), adopt that
  prefix for the stories those lines belong to instead of inventing a second scheme.
- Work out which stories already shipped (the code, the tests, `TODO.md`, the git log) and put
  them in the baseline.
- Ask only the gaps: usually the journeys, any missing non-goals, and what is next.

## Sign-off

The terminal gate. The user must have **seen** the non-goals, every decision you defaulted, and
the first milestone's stories, and said yes. Present those three things in a short message, then
ask with AskUserQuestion: **Sign off** / **Change something**. On a change, apply it, show what
changed, and ask again. Do not hand off on silence.

After sign-off: write the first milestone's acceptance checks (`plan` mode's rules), run
`~/.claude/cc-pm.sh status` to prove the files parse cleanly, commit the plan files, and tell
the user where to look: the project's **Plan** tab in Shepherd for stages, **My List** for the
checks they will click off.
