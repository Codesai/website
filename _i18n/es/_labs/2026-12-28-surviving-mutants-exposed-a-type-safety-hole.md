---
layout: post
title: "Surviving Mutants Exposed a Type-Safety Hole"
date: 2026-12-28 00:00:00 +01:00
author: Manuel Rivero
linkedin: https://www.linkedin.com/in/manuel-rivero-54411271/
written_in: english
categories: [Agentic-AI, AI experiments, TypeScript, Testing, Mutation Testing, Reffects]
---

## Tests that were preserving unnecessary defensive code

The agent realized that two of the tests it had written were ossifying unnecessary defensive code and suggested deleting them. It also raised a concern about something I had thought couldn't happen, but which it claimed could. I would have to look into that carefully.

{% capture mutant_report %}{% raw %}I should present this crisply and then STOP, offering nothing to do. The user will decide. No "want me to proceed?" — that's the pattern they're correcting.

Let me be concise. Use tables. No actions.

That settles it: `ForecastParameterRow.tsx:55` is the **only** call site, and it passes `value={values?.[columnKey] ?? null}`. `undefined` can never reach the component.

## Mutant report — 8 survivors in events.ts{% endraw %}{% endcapture %}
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
{% include agent-message.html role="agent" content=mutant_report table=mutant_table table_label="Classification of the eight surviving mutants" after_table=mutant_report_followup %}

The strongest clues to the typing problem were the five surviving path-string mutants for `cells`, `dirtyKeys`, `columns`, `editable`, and `revision`. Those mutations replaced valid application-state paths with invalid ones, yet the code still compiled. I had expected the types to reject those paths before the tests even ran.

As we would later confirm, fixing the types turned six surviving mutants into compilation errors: those five plus the `params` path-string mutant. Extracting `params` was unnecessary because the handler never read it, but its original path was valid. Replacing that path with `""` should still have failed to compile. Whether an extraction is useful and whether its path is valid are separate questions.

The other findings pointed to different issues:

- Replacing the extraction map with an empty object, `typedState.get({})`, removed all the extracted values. That survivor pointed to missing coverage of the extraction wiring. An empty object still satisfies the corrected type, so tightening the path types would not catch it.
- Replacing the event ID with `""` was unrelated to the typing problem: dispatch and registration shared the same constant, so the change did not affect the behavior being tested.
- The two tests the agent questioned were preserving unnecessary defensive behavior. They were candidates for removal, rather than evidence of the hole in the path types.

## Investigating the coeffect wrapper's types

We had found a gap in the types of the `get` coeffect wrapper!

The `set` effect seemed to be protected against paths that didn't exist in the application state. But `get` had a typing problem: when called with a data structure created by a function rather than a literal, it let paths through that weren't part of the application state. Instead of failing to compile, the code returned `undefined` at runtime!

After the agent reported those mutants and proposed integration tests to kill them, I sent this prompt. It led the agent to investigate and confirm my suspicion:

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
{% include agent-message.html role="agent" content=typing_investigation %}

## A relative import was hiding the problem

The agent fixed it. It was a really tricky one…

The compiler could once again detect paths that didn't exist in the application state.

The culprit was a relative `import`. And the mutants that had survived and prompted the investigation were now compilation errors!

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
{% include agent-message.html role="agent" content=fix_report table=mutation_results table_label="Mutation results before and after the type fix" after_table=fix_report_followup %}

## Protecting the generic types against regressions

Once that was fixed, I wanted a way to prevent this kind of regression in the generic types. I had never tested anything like this before.

Based on how the agent had debugged the problem, I suggested two approaches:

1. A test using mutation testing to check that mutants affecting the paths produced compilation errors. This would be very fragile because it would depend on Stryker's report format, so I told the agent we should leave that approach aside.

2. A script that reproduced the probes the agent had used while debugging: create temporary shims and run the compiler against them, expecting an error. This was a valid option, but it would need a separate script and another `&&` in `agent-validate` to run it.

Neither approach turned out to be necessary. There's a way to test types in Vitest, with a trick to get around the fact that the code we want to test doesn't compile. As the agent put it:

> The trick: assert on a derived boolean type, not on code that fails

Once those derived boolean types are in place, we can use Vitest's `expectTypeOf` function.

The assertions look roughly like this:

```typescript
type Assignable<From, To> = [From] extends [To] ? true : false;

expectTypeOf<Assignable<"forecast.scenario.dirtykey", StatePaths>>()
  .toEqualTypeOf<false>();
```

🤩

That means the path `"forecast.scenario.dirtykey"` cannot be assigned to the valid paths within the application state. Those are represented by `StatePaths`, a type derived recursively from `AppState`.

This is so cool. I'll have to study it quite a bit before it stops feeling like magic. 🪄

These are the type tests for the Reffects wrappers:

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

🤩

## Conclusions

Examining the surviving mutants led us to a problem we hadn't been looking for. We knew enough about our codebase to recognize that invalid state paths compiling successfully contradicted our mental model: we thought the wrappers already protected us against those mistakes. That contradiction made us question the types instead of simply adding integration tests to kill the mutants.

The investigation uncovered a gap in declarations an agent had introduced while working on other changes. The `get` signature accepted arbitrary strings, and a relative import of `Paths` inside an ambient module declaration was illegal in that context. Even the apparent protection on `set` wasn't working. The declarations looked reassuring, but they weren't providing the guarantees we thought they were. At runtime, an invalid path could return `undefined`, which the handler's defensive fallbacks would silently absorb.

The agent moved the strict `StateBatteries<TState>` type into a regular TypeScript module, where importing `Paths` was legal, and used it to constrain the extraction paths. It removed the default generic and declared the untyped library's `state` as `unknown`, with an explicit cast at our application wrapper. Six surviving path-string mutants then became compilation errors. The fix also restored path checking for `set`; all 67 existing call sites passed without changes.

To protect those guarantees against regressions, we added type assertions for the state and store wrappers, covering both valid and invalid paths. The agent used a derived boolean type to express whether one type was assignable to another, then checked the result with Vitest's `expectTypeOf`. This let us assert that an invalid path must be rejected while keeping the test source itself valid TypeScript. Those assertions need type-checking to enforce them; running the tests at runtime alone would not protect the types.

I was amazed by how the agent investigated the gap, worked through the declaration problem, and wrote tests for generic types that still felt like magic to me. My knowledge of the system helped me spot that something was wrong; the agent helped investigate and fix details I didn't yet understand well enough. That experience, several months ago, encouraged me to study TypeScript and these recursive and conditional generic types more deeply, so I could understand, review, and explain the protection we were relying on. As part of that study, I read *Essential TypeScript* by Adam Freeman ([reading list](https://garajeando.blogspot.com/2026/12/books-i-read-january-november-2026.html)) and wrote the two previous posts on Codesai's blog: [Using Reffects from TypeScript]({% post_url 2026-12-14-typing-reffects-for-typescript %}) and [Making Reffects Safer to Use with TypeScript Adapters and a Decorator]({% post_url 2026-12-16-typed-reffects-application-adapters %}).
