---
layout: post
title: "On Questioning the Types Instead of Killing the Mutants, and the Payoffs of Reducing Comprehension Debt"
date: 2026-12-30 00:00:00 +01:00
type: post
published: true
author: Manuel Rivero
linkedin: https://www.linkedin.com/in/manuel-rivero-54411271/
written_in: english
categories: [Agentic-AI, AI experiments, TypeScript, Testing, Mutation Testing, Reffects, Comprehension Debt]
small_image: small-types-test.jpg
---

## Introduction

This post shows something that we learned while we were still iterating the adapters to type paths to both read and write values from the app state that we described in [our previous post]({% post_url 2026-12-16-typed-reffects-application-adapters %}).

While applying our [test coverage improvement skill]({% post_url 2026-11-09-a-test-coverage-improvement-skill %}), the agent identified a superfluous surviving mutant that shouldn't be killed by writing tests, suggesting we kill it by simplifying the code instead, and flagged two tests it had just written that might be ossifying unnecessary defensive behavior<a href="#nota1"><sup>[1]</sup></a>.
  
However, its report also showed something we thought couldn't happen, and that we needed to examine carefully.

Let's see an excerpt of the agent's output:

<!-- ==================== AGENT TRANSCRIPT: Mutant report ==================== -->

{% capture mutant_report %}{% raw %}## Mutant report — 8 survivors in events.ts{% endraw %}{% endcapture %}
{% capture mutant_table %}{% raw %}
| Mutant | Bucket | Why | Kill by |
| --- | --- | --- | --- |
| `events.ts:11 "forecast/cellChanged" → ""` | **Not a test signal** | Value is unobservable; dispatch and registration share the constant. The 2024 post declined a structurally identical mutant (exception message) to avoid coupling. | ignore |
| `events.ts:64 typedState.get({…}) → {}` | **Relevant** (*contestable*) | Load-bearing, and its failure mode is silent: `get()` returns `undefined` without throwing. | judgment call |
| `events.ts:65-70`, 5 path strings (`cells`, `dirtyKeys`, `columns`, `editable`, `revision`) | **Relevant** | Same. Also genuinely necessary wiring, so not "superfluous." | judgment call |
| `events.ts:67 params` path | **Superfluous** | Never read by `changedHandler`; absent from `InputState`. Reachable and executed, but mutating it changes no behavior. | **refactor, not tests** |
{% endraw %}{% endcapture %}
{% capture mutant_report_followup %}{% raw %}The contestable row is the one I'd most want your ruling on. `aCoeffects().withState({…})` is a deliberate seam, and by the article's category 3 ("code only used by code in legacy seams") those 6 are *intentionally* unexercised — which would put them in the ignore bucket. I put them in "relevant" because the article's stated criterion for ignoring is that such mutants "don't provide any hints on how to improve the test suite or the production code," and these do: they point at an untested wiring bug whose consequence is losing pre-existing unsaved changes. That reasoning is mine, not the article's, so treat it as a claim to check rather than a finding.

## Self-audit: two tests I added are probably in the same category as params

This is the part I should have caught before handing you a report.

1. **The undefined row in the rounding/on-point test.** Unreachable in production, per the call site above. It almost certainly killed nothing the `null` row didn't already kill, so it's pure ossification. Same failure mode as the 2024 post's M5.

2. **The events test I wrote and you committed as `b003b0e` — *"starts from empty cells, dirty keys, and revision when state omits them."*** This is worse. It characterizes `|| {}`, `|| []`, and `|| 0` in `changedHandler`, but `forecast.scenario.cells`, `forecast.scenario.dirtyKeys`, and `forecast.calculations.revision` are all required in `AppState`, so through the registered coeffect those three fallbacks always take the left branch. Their mutants were all statically rejected by the TypeScript checker — they weren't even survivors. So the test pins defensive code whose mutation changes nothing, and it's a plausible candidate for the same treatment as `params`.

The distinction I drew earlier — "the handler is exported and `InputState` types them optional, so it's a reachable public contract" — is the argument *for* keeping them, and I'd put it to you rather than settle it.

## Net

Of the 8 survivors, 1 should be ignored, 1 killed by deletion, 6 are your ruling. Separately, 2 tests I wrote are candidates for deletion on your assessment. I've made no changes and am not proposing any — `params`, the 6 wiring mutants, and the two tests above are all yours to rule on.{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" render_markdown="true" content=mutant_report table=mutant_table table_label="Classification of the eight surviving mutants" after_table=mutant_report_followup %}

<!-- ===================== POST CONTENT ===================== -->

Part of the agent's report made complete sense. Following the ideas from [Relevant Mutants]({% post_url 2024-07-22-relevant-mutants %}), several findings pointed to superfluous or unreachable code and noise rather than missing tests:
  
- The `params` path extraction (*Superfluous*): `changedHandler` never read `params`, so extracting it changed no behavior. The right fix was removing unused code, not writing a test.
- The event ID replaced with `""` (*Not a test signal*): event IDs are plain strings, and dispatch and registration shared the same constant, so the mutation didn't affect the tested behavior.
- The two tests flagged by the agent in its self-audit: the agent realized both fell into the same category as `params`, because they seemed to ossify (in its words) unreachable or unnecessary defensive behavior, so we should probably remove them.
  
Another surviving mutant pointed to a different issue, a real coverage gap in the wiring:
  
- Replacing the extraction map with an empty object (`typedState.get({})`): this removed all the extracted values, showing that the extraction wiring wasn't covered by the tests. Even with strict path types, an empty object still satisfies the expected map type, so tightening the path types wouldn't catch it.             
  
What caught our attention, though, were the mutants that shouldn't have been there at all: the five path-string mutants for `cells`, `dirtyKeys`, `columns`, `editable`, and `revision`, and the `params` path-string mutant too<a href="#nota2"><sup>[2]</sup></a>.
  
In all six cases, mutation testing replaced valid application state paths with invalid ones (such as `""`), yet the code still compiled.

The `typedState` adapter should have made the compiler reject those invalid paths before the tests even ran, and yet there they were, sitting in the survivor table.
  
That went against our mental model of the system and led us to investigate further, until we finally realized, to our chagrin, that the types for `get` had stopped working without us noticing because an agent had taken the shortcut of changing them while working on something else.

## Investigating the coeffect wrapper's types

`typedState.get` was letting invalid paths through, returning `undefined` at runtime instead of failing to compile. 

My first guess was that the problem had to do with how it was being called. So, after the agent reported those mutants and proposed integration tests to kill them, I sent the following prompt, which led it to investigate and locate the real gap in the types:

<!-- ==================== AGENT TRANSCRIPT: Investigating types ==================== -->

{% capture typing_question %}{% raw %}> I thought typedState.get protected against wrong paths, maybe it's because of the way itś being called. ?? I have to think about it{% endraw %}{% endcapture %}
{% include agent-message.html role="user" content=typing_question %}

{% capture typing_investigation %}{% raw %}Your instinct was right, but the hole is one level up from the call site. Here's what's actually there.

## get is unprotected; set is protected

`typedState` really is typed — `src/app/typed-state.ts:5` declares it `StateBatteries<AppState>`. But look at that interface, `src/types/reffects-store.d.ts`:

```typescript
get(                                        // line 24
  extractions: Record<string, (string | number)[] | string>,   // ← any key, any string
): CoeffectDescription;
set(mutations: Partial<Record<Paths<TState>, unknown>>): ...   // line 27 ← path-checked
```

`Paths<T>` is imported at line 4 of that same file, from `src/app/path-types.ts:2`, and it's applied to `set` only. `get` accepts `Record<string, string>` — so `"forecast.scenario.dirtykey"` type-checks as happily as the correct spelling. The helper that would prevent the bug is already in the file, wired to the wrong method.

And there's no runtime backstop either. `node_modules/reffects-store/src/batteries/getState.js` reduces `Object.entries(extractions)` straight into `store.getState(path)` with no validation, and `getIn` returns `undefined` for a missing segment rather than throwing — so `|| {}`, `|| []`, `|| 0` in the handler absorb it without a sound.

That's why the mutation report splits the way it did: the 6 `get` path strings survived, and the `set` path strings in the same handler couldn't survive at all — a typo there is a compile error.

## What this invalidates in my report

My "5 relevant path mutants → write an integration test" recommendation was reasoning at the wrong level. I was treating a *type-safety hole in a shared declaration* as six individual missing test cases. Adding a test that pins the current correct strings would also have frozen the extraction map, making the eventual shim fix harder — you'd be asserting the very thing that's declared unchecked.

## Two corrections

**Tightening get would not catch params.** I'd speculated it might. It wouldn't: `forecast.page.params` is a legitimate path — `ForecastPageState.params` exists at `src/app/pages/forecast/forecast-state.ts:99`. A valid-but-unread path is invisible to any path type. That one remains purely a deletion decision on its own merits, unaffected by the typing question.

**The fix also wouldn't catch the ObjectLiteral mutant.** `typedState.get({})` type-checks under any `Record<string, Paths<T>>` — an empty object satisfies it. So of the 6, tightening the shim converts the 5 string mutants to compile errors and leaves the `get({…}) → {}` one still needing a test. That's the one I'd rank highest to guard, since it silently disables the entire extraction, and it's the one the type system structurally cannot help with.

## The option, unsized by me

Fixing line 25 to `extractions: Record<string, Paths<TState>>` would kill the class of bug across the codebase. Blast radius: **17 get calls in 13 files**, against the 67 `set` call sites that are already protected. Those 17 are currently unchecked, so tightening the type is likely to surface real typos in files nobody has mutation-tested.

I've changed nothing. This is a shared type declaration, it touches 13 files, and it's a design decision — squarely yours. No test was written and `params` is untouched; both decisions still stand where I left them.{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" render_markdown="true" content=typing_investigation %}

<!-- ===================== POST CONTENT ===================== -->

The agent confirmed that the hole wasn't at the call site, but one level up in `src/types/reffects-store.d.ts`: `Paths<TState>` was only used in the declaration of `set`, while `get` accepted arbitrary strings (`Record<string, (string | number)[] | string>`). Because `reffects-store` performs no runtime path validation and returns `undefined` for missing segments, a typo in a `get` path would compile cleanly and be silently absorbed by the handler's fallbacks (`|| {}`, `|| []`, `|| 0`).
  
Once we saw this, the agent withdrew its earlier suggestion to kill the path-string mutants with integration tests, since the real problem was a shared type-safety hole rather than six missing test cases.

Instead, it proposed tightening `get` to `Record<string, Paths<TState>>`. That would protect all 17 `get` call sites across 13 files and turn the path-string mutants into compilation errors. However, as the agent noted, tightening the type still wouldn't catch the valid-but-unused `params` extraction or an empty `typedState.get({})` call.

## A relative import was hiding the problem

We told the agent to fix it. It was a really tricky one…, but, after a lot of trial and error, it did it<a href="#nota3"><sup>[3]</sup></a>.

<!-- ==================== AGENT TRANSCRIPT: Fix report ==================== -->

{% capture fix_report %}{% raw %}Option A is in, verified, and the mutants did become compile errors. **Stopping here for your commit.**

## What changed (3 files)

- `src/types/state-batteries.ts` (new) — the strict `StateBatteries<TState>`, in a real module where `import type { Paths } from "../app/path-types.ts"` is legal. No default generic, so it can't silently degrade to a loose state type again.
- `src/app/typed-state.ts` — imports the type from there; `typedState = state as StateBatteries<AppState>`.
- `src/types/reffects-store.d.ts` — dropped the illegal `Paths` import and the duplicate `StateBatteries`; `state` is now declared `unknown`, since the library genuinely ships no types. That makes the untyped-dependency boundary explicit and puts the single cast at our own wrapper instead of hiding looseness in a shim.

## Mutation result: 8 survivors → 2{% endraw %}{% endcapture %}
{% capture mutation_results %}{% raw %}
| | before | after |
| --- | --- | --- |
| killed | 14 | 14 |
| **survived** | **8** | **2** |
| **errors** | **12** | **18** |
{% endraw %}{% endcapture %}
{% capture fix_report_followup %}{% raw %}Errors went up by exactly 6 and survivors down by exactly 6 — the six `get` path strings are now CompileErrors, killed by the compiler with no test and no ongoing maintenance.

The 2 that remain are precisely the two I said the type system structurally cannot catch:

- `events.ts:11:12` — event ID → `""` (the one you'd already decided to leave alone)
- `events.ts:64:20` — `typedState.get({})` — an empty object still satisfies `Record<string, Paths<T>>`

## Side effect worth knowing about

`set` is now path-checked **for the first time in the project's history** — it wasn't before, for the same TS2439 reason. That's 67 call sites that have been silently unchecked until now. All 67 were already correct (zero errors), so it cost nothing, and a future typo in any of them is now a build failure rather than a silent `undefined`.

## One precision point

The `params` path-string mutant is now a CompileError — but that is *not* the type system detecting that `params` is superfluous. `"forecast.page.params"` is a perfectly valid path (`ForecastPageState.params`, `forecast-state.ts:99`); only mutating it to `""` fails. The superfluity — a valid path the handler never reads, costing a store traversal per keystroke — is still completely undetected, and still yours to rule on.

## Verification

- `tsc -b` clean, and clean again with `--skipLibCheck false` — the shim no longer hides anything.
- Positive controls, each reverted: a `get` typo rejected with `Did you mean '"forecast.scenario.dirtyKeys"'?`; a `set` typo rejected with TS2353.
- `npm run agent-validate` green — lint, typecheck:test, 107 files / 712 tests, production build.
- Prettier clean on all three files. I checked `format:changed` excludes `.md` so your `visible-ui-complexity-coverage-ranking.md` edit was untouched.

`git status` shows only my three files plus that docs file of yours. (A `LoginView/events.ts` entry appeared mid-run and then cleared itself — I never touched it; you may have committed it while I worked.){% endraw %}{% endcapture %}
{% include agent-message.html role="agent" render_markdown="true" content=fix_report table=mutation_results table_label="Mutation results before and after the type fix" after_table=fix_report_followup %}

<!-- ===================== POST CONTENT ===================== -->

Fixed! Now the compiler could once again detect paths that didn't exist in the application state, and all six path-string mutants that had survived were now compilation errors.
  
The root cause was subtle. TypeScript doesn't allow relative imports inside an ambient module declaration in a `.d.ts` file (error `TS2439`). Because `skipLibCheck` was enabled, the compiler silently hid that error in `reffects-store.d.ts`, so `Paths<TState>` wasn't actually checking anything there. Moving `StateBatteries<TState>` into a regular TypeScript module (`src/types/state-batteries.ts`) made importing `Paths` legal, and declaring `state` as `unknown` in `reffects-store.d.ts` made it clear that the library itself has no types.

While fixing `get`, the agent also found out that `set` had been broken too, for the exact same `TS2439` reason.

Even though its declaration looked reassuring, none of our 67 `set` call sites had actually been path-checked. Fortunately, all 67 paths were already right, and from that point on, typos in either `get` or `set` would fail compilation instead of failing silently at runtime.

Path checking on `get` had worked when we first implemented it, but an agent had weakened it without us noticing, and that could happen again.

## Protecting the generic types against regressions

Once the gap in the types was fixed, we wanted a way to protect those generic types against regressions.

The problem was that I had never tested anything like this before.

Based on how the agent had debugged the problem, I suggested two approaches:

1. A test using mutation testing to check that mutants affecting the paths produced compilation errors. This would be very fragile because it would depend on Stryker's report format, and I wasn't even sure it would work.

2. A script that reproduced the probes the agent had used during its trial and error to fix the gap: create temporary shims and run the compiler against them, expecting an error. This was a valid option, but it would need a separate script and another `&&` in `agent-validate` to run it.

Neither approach turned out to be necessary. There was a way to test types in Vitest, with a trick to get around the fact that the invalid calls we wanted to test wouldn't compile. As the agent put it:

> The trick: assert on a derived boolean type, not on code that fails

With that derived boolean type in place, we could use [Vitest's `expectTypeOf` function](https://vitest.dev/guide/testing-types.html).

The assertions look roughly like this:

```typescript
type Assignable<From, To> = [From] extends [To] ? true : false;

expectTypeOf<Assignable<"forecast.scenario.dirtykey", StatePaths>>()
  .toEqualTypeOf<false>();
```

That means the path `"forecast.scenario.dirtykey"` cannot be assigned to the valid paths within the application state. Those are represented by `StatePaths`, a type derived recursively from `AppState`.

That was so cool. I'd have to study it quite a bit before it stopped feeling like magic.

These are the tests we ended up with for the typed paths in the Reffects wrappers, after refactoring an earlier version while writing this post<a href="#nota4"><sup>[4]</sup></a>:

```typescript
import { describe, expectTypeOf, it } from "vitest";
import type { AppState } from "../../src/app/app-state.ts";
import type { Paths } from "../../src/app/path-types.ts";
import { typedState } from "../../src/app/reffects-adapters/typed-state.ts";
import { typedStore } from "../../src/app/reffects-adapters/typed-store.ts";
import type { StateBatteries } from "../../src/types/state-batteries.ts";

type Assignable<From, To> = [From] extends [To] ? true : false;

type FakeState = {
  section: {
    flag: boolean;
    count: number;
    items: string[];
    byKey: Map<string, number>;
    createdAt: Date;
  };
};

type FakePaths = Paths<FakeState>;
type FakeBatteries = StateBatteries<FakeState>;
type FakeStateGetPaths = Parameters<FakeBatteries["get"]>[0][string];
type FakeStateSetKeys = keyof Parameters<FakeBatteries["set"]>[0];

type AppPaths = Paths<AppState>;
type StateGetPaths = Parameters<typeof typedState.get>[0][string];
type StateSetKeys = keyof Parameters<typeof typedState.set>[0];
type StoreGetPaths = Parameters<typeof typedStore.getState>[0];
type StoreSetMutations = Parameters<typeof typedStore.setState>[0];
type StoreSetPaths = Extract<StoreSetMutations, { path: unknown }>["path"];

describe("Paths and StateBatteries (decoupled from AppState)", () => {
  it("should accept valid top-level and nested paths", () => {
    expectTypeOf<Assignable<"section", FakePaths>>().toEqualTypeOf<true>();
    expectTypeOf<Assignable<"section.flag", FakePaths>>().toEqualTypeOf<true>();
    expectTypeOf<
      Assignable<"section.items", FakePaths>
    >().toEqualTypeOf<true>();
    expectTypeOf<
      Assignable<"section.byKey", FakePaths>
    >().toEqualTypeOf<true>();
    expectTypeOf<
      Assignable<"section.createdAt", FakePaths>
    >().toEqualTypeOf<true>();
  });

  it("should reject unknown paths and members of opaque built-ins", () => {
    expectTypeOf<
      Assignable<"section.flagg", FakePaths>
    >().toEqualTypeOf<false>();
    expectTypeOf<
      Assignable<"section.items.concat", FakePaths>
    >().toEqualTypeOf<false>();
    expectTypeOf<
      Assignable<"section.byKey.get", FakePaths>
    >().toEqualTypeOf<false>();
    expectTypeOf<
      Assignable<"section.createdAt.getTime", FakePaths>
    >().toEqualTypeOf<false>();
  });

  it("should enforce Paths<TState> on StateBatteries.get and StateBatteries.set", () => {
    expectTypeOf<
      Assignable<"section.flag", FakeStateGetPaths>
    >().toEqualTypeOf<true>();
    expectTypeOf<
      Assignable<"section.flagg", FakeStateGetPaths>
    >().toEqualTypeOf<false>();
    expectTypeOf<
      Assignable<"section.items.concat", FakeStateGetPaths>
    >().toEqualTypeOf<false>();

    expectTypeOf<
      Assignable<"section.count", FakeStateSetKeys>
    >().toEqualTypeOf<true>();
    expectTypeOf<
      Assignable<"section.countt", FakeStateSetKeys>
    >().toEqualTypeOf<false>();
    expectTypeOf<
      Assignable<"section.items.slice", FakeStateSetKeys>
    >().toEqualTypeOf<false>();
  });
});

describe("Reffects wrappers wiring to Paths<AppState>", () => {
  it("should wire typedState.get and typedState.set to Paths<AppState>", () => {
    expectTypeOf<StateGetPaths>().toEqualTypeOf<AppPaths>();
    expectTypeOf<StateGetPaths>().not.toBeNever();
    expectTypeOf<Assignable<string, StateGetPaths>>().toEqualTypeOf<false>();
    expectTypeOf<
      Assignable<"nonexistent.path", StateGetPaths>
    >().toEqualTypeOf<false>();

    expectTypeOf<StateSetKeys>().toEqualTypeOf<AppPaths>();
    expectTypeOf<StateSetKeys>().not.toBeNever();
    expectTypeOf<Assignable<string, StateSetKeys>>().toEqualTypeOf<false>();
    expectTypeOf<
      Assignable<"nonexistent.path", StateSetKeys>
    >().toEqualTypeOf<false>();
  });

  it("should wire typedStore.getState and typedStore.setState to Paths<AppState>", () => {
    expectTypeOf<StoreGetPaths>().toEqualTypeOf<AppPaths>();
    expectTypeOf<StoreGetPaths>().not.toBeNever();
    expectTypeOf<Assignable<string, StoreGetPaths>>().toEqualTypeOf<false>();
    expectTypeOf<
      Assignable<"nonexistent.path", StoreGetPaths>
    >().toEqualTypeOf<false>();

    expectTypeOf<Assignable<StoreSetPaths, AppPaths>>().toEqualTypeOf<true>();
    expectTypeOf<Assignable<AppPaths, StoreSetPaths>>().toEqualTypeOf<true>();
    expectTypeOf<StoreSetPaths>().not.toBeNever();
    expectTypeOf<Assignable<string, StoreSetPaths>>().toEqualTypeOf<false>();
    expectTypeOf<
      Assignable<{ path: "nonexistent.path"; newValue: 1 }, StoreSetMutations>
    >().toEqualTypeOf<false>();
  });
});
```

We split these tests into two groups so they stay decoupled from concrete `AppState` fields, with each group protecting against a different kind of regression:

- Decoupled tests (`Paths` and `StateBatteries` on `FakeState`): check the generic type logic against a small, controlled state type. They verify that valid top-level and nested paths are accepted, typos are rejected, opaque built-ins (arrays, `Map`s, `Date`s) are not descended into, and `StateBatteries.get` and `StateBatteries.set` actually enforce `Paths<TState>`.

- Wiring tests (`typedState` and `typedStore`): testing `Paths<FakeState>` and `StateBatteries<FakeState>` alone would not have caught the bug in this post, because `Paths<T>` itself was never broken, whereas the wiring to the application wrappers was. These wiring checks verify that `typedState.get`, `typedState.set`, `typedStore.getState`, and `typedStore.setState` stay connected to `Paths<AppState>`, do not widen to `string` or `any`, do not collapse to `never` from a hidden `skipLibCheck` error, and reject `"nonexistent.path"`. Notice that none of these wiring checks depend on any specific field of `AppState`.

There is an important detail about these tests that I also only learned while writing this post: at runtime, Vitest's `expectTypeOf` is a no-op proxy, because TypeScript erases types before JavaScript runs. Running `vitest run` by itself (without `--typecheck` or a separate `tsc` step) would still pass even if some type assertions were broken, so running `typecheck:test` (`tsc --project tsconfig.test.json --noEmit`) before Vitest inside our `test` and `agent-validate` scripts is what actually checks them.

## Conclusions

Examining the surviving mutants led us to a problem we hadn't been looking for. We knew enough about our codebase to recognize that invalid state paths compiling successfully contradicted our mental model: we thought the wrappers already protected us against those mistakes. That contradiction made us question the types instead of simply adding integration tests to kill the mutants (as the agent was suggesting).

The investigation showed a gap in the declarations that an agent had introduced while working on other changes. `get` accepted arbitrary strings, and a relative import of `Paths` inside an ambient module declaration was hidden by `skipLibCheck`, so `set` wasn't actually being checked either. The declarations looked fine, but they weren't protecting us as we thought. At runtime, an invalid path could return `undefined`, and the handler's defensive fallbacks would hide the mistake.

Moving `StateBatteries<TState>` into a regular module and declaring `state` as `unknown` in the shim fixed both problems. Six surviving path-string mutants became compilation errors, and path checking started working for `set` for the first time (all 67 existing call sites passed without changes).

To protect these types against regressions, we added type tests using Vitest's `expectTypeOf` and a derived `Assignable` boolean type, which are checked by running `typecheck:test` before Vitest. By splitting them into decoupled tests for the generic helpers and small wiring tests for `typedState` and `typedStore`, we can test both the type logic and how it is wired to the wrappers without coupling the tests to specific fields of `AppState`.

I was amazed by how the agent investigated the gap, worked through the declaration problem, and wrote tests for generic types that still felt like magic to me. My knowledge of the system helped me spot that something was wrong; the agent helped investigate and fix details I didn't yet understand well enough. That experience, several months ago, encouraged me to study TypeScript and these recursive and conditional generic types more deeply, so I could understand, review, and explain the protection we were relying on. As part of that study, I read *Essential TypeScript* by Adam Freeman ([reading list](https://garajeando.blogspot.com/2026/12/books-i-read-january-november-2026.html)) and wrote the two previous posts on Codesai's blog: [Using Reffects from TypeScript]({% post_url 2026-12-14-typing-reffects-for-typescript %}) and [Making Reffects Safer to Use with TypeScript Adapters and a Decorator]({% post_url 2026-12-16-typed-reffects-application-adapters %}).

In the end, writing these last three posts (counting this one) has been an exercise in reducing my [comprehension debt](https://codemanship.wordpress.com/2025/09/30/comprehension-debt-the-ticking-time-bomb-of-llm-generated-code/), by learning and trying to explain how the types that an AI agent created actually work. That exercise also helped us improve the code: while writing this post, I realized our original type tests were coupled to `AppState` and refactored them, and I learned what actually checks `expectTypeOf` in our validation scripts.

## Acknowledgements

Thanks to [Tima Miroshnichenko](https://www.pexels.com/@tima-miroshnichenko/) for his great photo.

## References

- [Essential TypeScript: From Beginner to Pro](https://www.goodreads.com/book/show/48666324-essential-typescript), [Adam Freeman](https://www.goodreads.com/author/show/1507742.Adam_Freeman)

- [Comprehension Debt: The Ticking Time Bomb of LLM-Generated Code](https://codemanship.wordpress.com/2025/09/30/comprehension-debt-the-ticking-time-bomb-of-llm-generated-code/), [Jason Gorman](https://codemanship.wordpress.com/)

- [Testing Types (Vitest Guide)](https://vitest.dev/guide/testing-types.html)

- [Using Reffects from TypeScript]({% post_url 2026-12-14-typing-reffects-for-typescript %}), [Manuel Rivero](https://www.linkedin.com/in/manuel-rivero-54411271/)

- [Making Reffects Safer to Use with TypeScript Adapters and a Decorator]({% post_url 2026-12-16-typed-reffects-application-adapters %}), [Manuel Rivero](https://www.linkedin.com/in/manuel-rivero-54411271/)

- [A Flash from the Past: Why We Built Reffects]({% post_url 2026-10-20-a-flash-from-the-past %}), [Manuel Rivero](https://www.linkedin.com/in/manuel-rivero-54411271/)

- [Cleaning Up AI Slop with the Help of AI, Piece by Piece]({% post_url 2026-10-05-cleaning-up-ai-slop-with-ai %}), [Manuel Rivero](https://www.linkedin.com/in/manuel-rivero-54411271/)

- [A test coverage improvement skill]({% post_url 2026-11-09-a-test-coverage-improvement-skill %}), [Manuel Rivero](https://www.linkedin.com/in/manuel-rivero-54411271/)

- [Tailoring Our Architectural Guardrails to a New Project]({% post_url 2026-11-17-evolving-our-architectural-guardrails %}), [Manuel Rivero](https://www.linkedin.com/in/manuel-rivero-54411271/)

- [Relevant mutants]({% post_url 2024-07-22-relevant-mutants %}), [Manuel Rivero](https://www.linkedin.com/in/manuel-rivero-54411271/)

- [An Expensive Errand: Chasing 100% Mutation Coverage with an Agent Can Make Your Test Suite Worse]({% post_url 2026-04-21-agents-blindly-killing-mutants %}), [Manuel Rivero](https://www.linkedin.com/in/manuel-rivero-54411271/)

## Notes

<a name="nota1"></a> [1] Notice how the skill was protecting us from the problems we described in [An Expensive Errand: Chasing 100% Mutation Coverage with an Agent Can Make Your Test Suite Worse]({% post_url 2026-04-21-agents-blindly-killing-mutants %}). Instead of blindly writing tests to kill every surviving mutant, the agent classified each one, suggested removing unused code for `params`, left the event ID mutant alone, and even questioned two tests it had just added.

<a name="nota2"></a> [2] Even though extracting `params` was unnecessary, its original path was valid; whether an extraction is useful and whether its path is valid are separate questions.

<a name="nota3"></a> [3] This was one of the first times an agent's work genuinely impressed me. It was September 30th, and it has happened quite a few more times since then. You can read the English translation of the live Slack messages I sent my colleagues at Codesai that evening in the Raw AI Lab [Watching an Agent Track Down a Type-Safety Hole and Write Type Tests](/labs/2026/12/watching-an-agent-track-down-a-type-safety-hole).

<a name="nota4"></a> [4] While writing this post, we realized that the tests we had originally written back in September asserted directly against real `AppState` paths (such as `forecast.scenario.dirtyKeys` and `forecast.page.standards`). Coupling type tests to real application paths creates two problems:

1. Positive assertions break whenever one of those fields is renamed or removed from `AppState`, even when path typing itself is still working fine.

2. Negative edge-case assertions (like rejecting `.concat` on an array or `.get` on a `Map`) can silently stop testing what they were meant to check if the parent field is later removed or changed in `AppState`, because they will keep passing simply because the parent path no longer exists.

We refactored them right away into the split shown in the post: decoupled generic tests plus minimal wiring tests. You can still see the original September 30th version of the tests in [Watching an Agent Track Down a Type-Safety Hole and Write Type Tests](/labs/2026/12/watching-an-agent-track-down-a-type-safety-hole).
