---
description: Kick off a new Wake feature through the Superpowers brainstorm → plan → execute loop
argument-hint: "<feature name>"
disable-model-invocation: true
---

Start the Superpowers workflow for the feature: **$ARGUMENTS**

1. Invoke the `superpowers:brainstorming` skill to explore intent and write a design spec
   to `docs/superpowers/specs/<date>-$ARGUMENTS-design.md`. Do not write code until the
   spec is approved.
2. After approval, invoke `superpowers:writing-plans` to produce
   `docs/superpowers/plans/<date>-$ARGUMENTS.md`, copying `build-spec.md` §6 reliability
   non-negotiables and the design voice rules into the plan's Global Constraints.
3. Execute via `superpowers:subagent-driven-development`, dispatching each task to the
   right specialist (android-reliability / implementor / ui-ux), reviewing with
   `reviewer`, verifying with `tester`. Conventional-commit per task; never bulk-commit.
