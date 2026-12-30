---
layout: post
title: "Watching an Agent Track Down a Type-Safety Hole and Write Type Tests"
date: 2026-12-30 00:00:00 +01:00
author: Manuel Rivero
linkedin: https://www.linkedin.com/in/manuel-rivero-54411271/
written_in: english
categories: [Agentic-AI, AI experiments, TypeScript, Testing, Mutation Testing, Reffects, Comprehension Debt]
---

The text below is an English translation of the messages I wrote in Spanish in Codesai's Slack on September 30th to tell my colleagues about this session as it was happening, and how amazed I was by the way the coding agent worked.

Because these are live messages from that evening, they include my initial reactions, a first guess that turned out to be wrong once the agent dug deeper, and the original version of the type tests (coupled to `AppState`) before we later refactored them while writing [On Questioning the Types Instead of Killing the Mutants, and the Payoffs of Reducing Comprehension Debt]({% post_url 2026-12-30-surviving-mutants-exposed-a-type-safety-hole %}).

## The Slack thread

It realizes that two of the tests it wrote are ossifying unnecessary defensive code and asks me to delete them, and it also brings up a concern about something I thought couldn't happen, yet it says it does. I'll have to analyze it carefully.

<figure>
  <a href="/assets/labs/watching-agent-type-safety-hole/opencode-rectifies.png" target="_blank" rel="noopener noreferrer">
    <img src="/assets/labs/watching-agent-type-safety-hole/opencode-rectifies.png" alt="OpenCode mutant report table classifying eight surviving mutants in events.ts and self-auditing two recently added tests." loading="lazy" />
  </a>
  <figcaption><strong><a href="/assets/labs/watching-agent-type-safety-hole/opencode-rectifies.png" target="_blank" rel="noopener noreferrer">Click the image to view it full size.</a></strong></figcaption>
</figure>

<span style="color: #616061; font-size: 0.8em; margin-right: 0.45rem;">8:30 PM</span> We've discovered a gap in the typing of the `get` coeffect wrapper!

The `set` effect is protected against paths that aren't in the app state, but `get` has a type bug: when you call it passing a data structure created by a function instead of object literals, it lets paths that aren't in the app state slip through instead of failing to compile, and at runtime it returns `undefined`!!

<span style="color: #616061; font-size: 0.8em; margin-right: 0.45rem;">8:35 PM</span> This was the prompt I sent it after the mutants it reported and the integration tests it proposed to kill them, which led it to investigate and confirm my suspicion:

> I thought typedState.get protected against wrong paths, maybe it's because of the way itś being called. ?? I have to think about it

<figure>
  <a href="/assets/labs/watching-agent-type-safety-hole/finding-a-type-gap.png" target="_blank" rel="noopener noreferrer">
    <img src="/assets/labs/watching-agent-type-safety-hole/finding-a-type-gap.png" alt="OpenCode investigation showing that reffects-store.d.ts left typedState.get accepting arbitrary strings instead of Paths<TState>." loading="lazy" />
  </a>
  <figcaption><strong><a href="/assets/labs/watching-agent-type-safety-hole/finding-a-type-gap.png" target="_blank" rel="noopener noreferrer">Click the image to view it full size.</a></strong></figcaption>
</figure>

<span style="color: #616061; font-size: 0.8em; margin-right: 0.45rem;">8:59 PM</span> The agent fixed it, it was super tricky...

<figure>
  <video controls preload="metadata"
         width="960" height="540"
         style="max-width: 100%; height: auto;">
    <source src="/assets/compiler-gets-wrong-app-state-paths.mp4" type="video/mp4">
    <a href="/assets/compiler-gets-wrong-app-state-paths.mp4">Download the video</a>.
  </video>
  <figcaption>The compiler and IDE detecting invalid app-state paths again.</figcaption>
</figure>

<span style="color: #616061; font-size: 0.8em; margin-right: 0.45rem;">9:00 PM</span> Now the compiler detects paths that don't exist in the app state again.

<span style="color: #616061; font-size: 0.8em; margin-right: 0.45rem;">9:00 PM</span> It was because of a relative import...

<span style="color: #616061; font-size: 0.8em; margin-right: 0.45rem;">9:02 PM</span> And the mutants that used to survive and led us to investigate this are now compilation errors!!!

<figure>
  <a href="/assets/labs/watching-agent-type-safety-hole/mutants-that-were-surviving-before-are-now-compilation-errors.png" target="_blank" rel="noopener noreferrer">
    <img src="/assets/labs/watching-agent-type-safety-hole/mutants-that-were-surviving-before-are-now-compilation-errors.png" alt="OpenCode report after moving StateBatteries into a regular module, reducing surviving mutants from 8 to 2 and noting set is now path-checked for the first time." loading="lazy" />
  </a>
  <figcaption><strong><a href="/assets/labs/watching-agent-type-safety-hole/mutants-that-were-surviving-before-are-now-compilation-errors.png" target="_blank" rel="noopener noreferrer">Click the image to view it full size.</a></strong></figcaption>
</figure>

<span style="color: #616061; font-size: 0.8em; margin-right: 0.45rem;">9:45 PM</span> Well, once that was fixed, what I wanted was a way to prevent this kind of regression in the generic types. I've never tested this kind of thing before.

Looking at what it did to debug it, I suggested two ways to do it:

1. A test using mutation testing to check that mutants on the path produce compilation errors. That test would be very fragile because it depends on Stryker's report format, so I told it better not.
2. A script that reproduces the probes it used while debugging the bug: creating temporary shims and running the compiler against them, expecting an error. That one is valid, but you'd need a separate script to test it and I'd have to hook it into the `agent-validate` script with another `&&`.

Turns out there's a way to test types in Vitest, using a trick first because the code we want to test is code that doesn't compile: *"The trick: assert on a derived boolean type, not on code that fails"*.

Once you set up those derived boolean types, you can use a Vitest function: `expectTypeOf`.

The assertions look more or less like this:

```typescript
type Assignable<From, To> = [From] extends [To] ? true : false;

expectTypeOf<Assignable<"forecast.scenario.dirtykey", StatePaths>>()
  .toEqualTypeOf<false>();
```

<img src="/assets/labs/watching-agent-type-safety-hole/amaze.gif" alt="amazed emoji" width="28" height="28" style="display: inline; width: 28px; height: 28px; padding: 0; margin: 0; vertical-align: middle;" />

<span style="color: #616061; font-size: 0.8em; margin-right: 0.45rem;">9:47 PM</span> That means that path `"forecast.scenario.dirtykey"` can't be assigned to the valid paths inside the app state, which is what the `StatePaths` type represents, a type defined recursively from `AppState`.

<span style="color: #616061; font-size: 0.8em; margin-right: 0.45rem;">9:48 PM</span> This is so cool, and I'll have to study quite a bit before it stops feeling like magic 🪄

<span style="color: #616061; font-size: 0.8em; margin-right: 0.45rem;">9:49 PM</span> These are the type tests for the Reffects wrappers:

```typescript
import { describe, expectTypeOf, it } from "vitest";
import { typedState } from "../../src/app/typed-state.ts";
import { typedStore } from "../../src/app/typed-store.ts";

type Assignable<From, To> = [From] extends [To] ? true : false;

type StatePaths = Parameters<typeof typedState.get>[0]["cells"];
type StateSetMutations = Parameters<typeof typedState.set>[0];
type StateSetKeys = keyof StateSetMutations;
type StorePaths = Parameters<typeof typedStore.getState>[0];
type StoreMutations = Parameters<typeof typedStore.setState>[0];

describe("state path type protection", () => {
  it("should reject paths that are not state paths", () => {
    expectTypeOf<
      Assignable<"forecast.scenario.dirtykey", StatePaths>
    >().toEqualTypeOf<false>();

    expectTypeOf<
      Assignable<"forecast.page.standards.concat", StatePaths>
    >().toEqualTypeOf<false>();

    expectTypeOf<
      Assignable<"forecast.calculations.base.rolesByDepartment.get", StatePaths>
    >().toEqualTypeOf<false>();
  });

  it("should accept real state paths", () => {
    expectTypeOf<
      Assignable<"forecast.scenario.dirtyKeys", StatePaths>
    >().toEqualTypeOf<true>();

    expectTypeOf<
      Assignable<"forecast.page.standards", StatePaths>
    >().toEqualTypeOf<true>();

    expectTypeOf<
      Assignable<"forecast.scenario.cells.rooms", StatePaths>
    >().toEqualTypeOf<true>();
  });

  it("should reject unknown paths on typedState.set", () => {
    expectTypeOf<
      Assignable<"forecast.scenario.dirtykey", StateSetKeys>
    >().toEqualTypeOf<false>();

    expectTypeOf<
      Assignable<"forecast.page.standards.slice", StateSetKeys>
    >().toEqualTypeOf<false>();
  });

  it("should accept real paths on typedState.set", () => {
    expectTypeOf<
      Assignable<"forecast.calculations.revision", StateSetKeys>
    >().toEqualTypeOf<true>();
  });

  it("should reject unknown paths on typedStore.getState", () => {
    expectTypeOf<
      Assignable<"forecast.page.standards.concat", StorePaths>
    >().toEqualTypeOf<false>();

    expectTypeOf<
      Assignable<"forecast.calculations.revisionn", StorePaths>
    >().toEqualTypeOf<false>();
  });

  it("should accept real paths on typedStore.getState", () => {
    expectTypeOf<
      Assignable<"forecast.calculations.revision", StorePaths>
    >().toEqualTypeOf<true>();
  });

  it("should reject unknown paths on typedStore.setState", () => {
    expectTypeOf<
      Assignable<
        { path: "forecast.page.standards.map"; newValue: 1 },
        StoreMutations
      >
    >().toEqualTypeOf<false>();
  });

  it("should accept real mutations on typedStore.setState", () => {
    expectTypeOf<
      Assignable<
        { path: "forecast.calculations.revision"; newValue: 3 },
        StoreMutations
      >
    >().toEqualTypeOf<true>();
  });
});
```

<img src="/assets/labs/watching-agent-type-safety-hole/amaze.gif" alt="amazed emoji" width="28" height="28" style="display: inline; width: 28px; height: 28px; padding: 0; margin: 0; vertical-align: middle;" />
