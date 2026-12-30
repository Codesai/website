---
layout: post
title: "Reducing Comprehension Debt with an Agent Helped Us Improve Our Types"
date: 2026-12-16 00:00:00 +01:00
author: Manuel Rivero
linkedin: https://www.linkedin.com/in/manuel-rivero-54411271/
written_in: english
categories: [Agentic-AI, AI experiments, TypeScript, Effects and Coeffects, Testing, Reffects, Comprehension Debt]
---

While writing our [last post]({% post_url 2026-12-14-typing-reffects-for-typescript %}), we were going through the TypeScript declarations that a coding agent had written for our frontend. We wanted to understand them well enough to explain them. This session started with a question about one sentence in an agent-generated explanation of the Reffects type declarations.

## Checking what a handler can return

<!-- ==================== AGENT TRANSCRIPT ==================== -->

{% capture return_question %}{% raw %}> A handler can return an empty effect map, null, undefined, or nothing when there are no effects to run. <- is this true?{% endraw %}{% endcapture %}
{% include agent-message.html role="user" content=return_question %}

{% capture runtime_answer %}{% raw %}Yes. In the implementation, applyEffects returns immediately for null or undefined. An empty map ({}) has no entries to execute.

“undefined, or nothing” is redundant: a function with no return statement, or a bare return, returns undefined. You could write:

When there are no effects to perform, a handler can return an empty effects map, null, or undefined, or simply omit the return statement.{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" content=runtime_answer %}

{% capture types_question %}{% raw %}> and what about in our TypeScript types?{% endraw %}{% endcapture %}
{% include agent-message.html role="user" content=types_question %}

{% capture types_answer %}{% raw %}Yes—your declaration explicitly allows all those cases:

export type Effects = Record<string, unknown> | void | null | undefined;

Here, Record<string, unknown> allows an empty map ({}), and void allows a handler with no return value. null and undefined are explicitly included too.

So the sentence is accurate for both Reffects’ runtime behavior and your TypeScript types.{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" content=types_answer %}

<!-- ===================== LAB CONTENT ===================== -->

This surprised us. We thought our types required event handlers to return an effects map, but the declaration also allowed `void`, `null`, and `undefined`. Were any of our handlers actually returning those values?

## Looking at how we used the type

<!-- ==================== AGENT TRANSCRIPT ==================== -->

{% capture usage_question %}{% raw %}> have a look at how it's used in the project. is there any event handler that returns null, void or undefined?{% endraw %}{% endcapture %}
{% include agent-message.html role="user" content=usage_question %}

{% capture usage_answer %}{% raw %}Yes: reloadRequestedHandler returns void:

export function reloadRequestedHandler(
  _coeffects: Coeffects,
  params: Record<string, unknown>,
): void {
  return dispatch({
    id: FORECAST_PAGE_EVENTS.selectionChanged,
    payload: params,
  });
}

Because dispatch returns nothing, this handler returns undefined at runtime. It dispatches directly rather than returning an effects map.

I found no explicit return null or return undefined in the event handler files. Several handlers use return {} when there are no effects to perform.{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" content=usage_answer %}

<!-- ===================== LAB CONTENT ===================== -->

That handler had a side effect. In our architecture, event handlers should be pure functions: they receive their inputs and return descriptions of the effects to perform. Reffects then executes those effects. Here, calling the handler dispatched another event immediately.

<!-- ==================== AGENT TRANSCRIPT ==================== -->

{% capture bug_observation %}{% raw %}> ok, that handler is wrong... it has as side effect... it should use the dispatch effect instead. Dont' change it yet. Where is it?{% endraw %}{% endcapture %}
{% include agent-message.html role="user" content=bug_observation %}

{% capture location_answer %}{% raw %}It’s reloadRequestedHandler in events.ts, line 9.

Registered in eventsRegistry.ts, line 5. No changes made.{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" content=location_answer %}

{% capture path_question %}{% raw %}> give me the path{% endraw %}{% endcapture %}
{% include agent-message.html role="user" content=path_question %}

{% capture path_answer %}{% raw %}frontend/src/app/pages/forecast/ForecastPage/ForecastSelectors/events.ts{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" content=path_answer %}

<!-- ===================== LAB CONTENT ===================== -->

We had started documenting these declarations to reduce our [comprehension debt](https://codemanship.wordpress.com/2025/09/30/comprehension-debt-the-ticking-time-bomb-of-llm-generated-code/). The agent had written them incrementally while we were moving the frontend to TypeScript, and we hadn't examined every decision in them. Trying to explain one of those decisions had now led us to a bug.

## Could the types have caught it?

<!-- ==================== AGENT TRANSCRIPT ==================== -->

{% capture restriction_question %}{% raw %}> ok, if the types were more restrictive this error could not have happened right?{% endraw %}{% endcapture %}
{% include agent-message.html role="user" content=restriction_question %}

{% capture restriction_answer %}{% raw %}Yes—requiring event handlers to return an effects map would catch this particular mistake.

If Effects were just:

export type Effects = Record<string, unknown>;

then this handler’s void return type would be rejected when registering it. Returning effects.dispatch(...) would satisfy the requirement, and handlers with no effects could return {}.

That wouldn’t guarantee purity, though. A handler could still call dispatch(...) directly and then return {}. Types can enforce the return shape; preventing direct side effects requires additional rules.{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" content=restriction_answer %}

{% capture gap_question %}{% raw %}> yes, of course. But we still can fix the easy type gap, right?{% endraw %}{% endcapture %}
{% include agent-message.html role="user" content=gap_question %}

{% capture gap_answer %}{% raw %}Yes. Removing void, null, and undefined from Effects would close that gap: every handler would have to return an effects map, using {} when there are no effects. The incorrect handler would then fail type-checking.{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" content=gap_answer %}

<!-- ===================== LAB CONTENT ===================== -->

We had two things to fix: the handler and the type that had allowed its return value. We decided to fix the handler first, with a regression test showing the problem.

## Agreeing on the regression test

<!-- ==================== AGENT TRANSCRIPT ==================== -->

{% capture protocol_request %}{% raw %}> Please do the following: treat that handler as a bug and follow the protocol in the skills{% endraw %}{% endcapture %}
{% include agent-message.html role="user" content=protocol_request %}

{% capture regression_contract %}{% raw %}The proposed regression contract is:

- Register the forecast-selector handler and call it with selection parameters.
- Current bug: it immediately dispatches selectionChanged and returns undefined.
- Expected: it returns a dispatch effect targeting selectionChanged, preserving those parameters, without executing the event.

Does this capture the bug you want fixed?

The regression protocol requires that “the human has reviewed the complete contract” before writing the reproducer. After demonstrating the failure, it also requires your review before changing production code.{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" content=regression_contract %}

{% capture test_request %}{% raw %}> yes, show me the test before going on{% endraw %}{% endcapture %}
{% include agent-message.html role="user" content=test_request %}

{% capture proposed_test %}{% raw %}I’d add tests/app/pages/forecast/ForecastPage/ForecastSelectors/events.spec.ts:

import { getEventHandler } from "reffects";
import { describe, it } from "vitest";
import { FORECAST_PAGE_EVENTS } from "../../../../../../src/app/pages/forecast/event_ids.ts";
import { EVENTS } from "../../../../../../src/app/pages/forecast/ForecastPage/ForecastSelectors/events.ts";
import { registerForecastSelectorsEvents } from "../../../../../../src/app/pages/forecast/ForecastPage/ForecastSelectors/eventsRegistry.ts";
import {
  EFFECT_IDS,
  expectDispatchEffectIn,
  expectEffectIdsInInsertionOrder,
} from "../../../../../test-helpers/effectsExpects.ts";
import { applyHandlersFixture } from "../../../../../test-helpers/fixtures.ts";

applyHandlersFixture(registerForecastSelectorsEvents);

describe("forecast selection reload", () => {
  it("returns a selection-change dispatch effect with the supplied parameters", () => {
    const reloadRequestedHandler = getEventHandler(EVENTS.reloadRequested);
    const params = { hotelId: 7, scenarioId: 12 };

    const effects = reloadRequestedHandler({}, params);

    expectDispatchEffectIn(effects).toEqual({
      id: FORECAST_PAGE_EVENTS.selectionChanged,
      payload: params,
    });
    expectEffectIdsInInsertionOrder(effects).toEqual([EFFECT_IDS.dispatch]);
  });
});

Only the reload handler is registered. The current implementation should fail by trying to execute the unregistered selection-change event; the corrected handler should return the expected data.

I haven’t created or run the test yet.{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" content=proposed_test %}

<!-- ===================== LAB CONTENT ===================== -->

The test calls the registered handler and checks the effects it returns. Leaving `selectionChanged` unregistered also means that trying to dispatch it inside the handler will fail. We can reproduce the unwanted execution without mocking `dispatch`.

<!-- ==================== AGENT TRANSCRIPT ==================== -->

{% capture test_approval %}{% raw %}> perfect go on{% endraw %}{% endcapture %}
{% include agent-message.html role="user" content=test_approval %}

<!-- ===================== LAB CONTENT ===================== -->

## Seeing the test fail, then fixing the handler

<!-- ==================== AGENT TRANSCRIPT ==================== -->

{% capture red_result %}{% raw %}The regression test fails as expected:

Error: There is no handler called 'forecast/selectionChanged'.
❯ reloadRequestedHandler events.ts:13
    return dispatch({

This reproduces the bug: the handler executes the dispatch instead of returning an effect. Type-checking passed; production code is unchanged.

Does this failure communicate the bug clearly enough?

The regression protocol says to “stop and report the red result” and review the failure message with you before proceeding to the fix.{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" content=red_result %}

<!-- ===================== LAB CONTENT ===================== -->

Notice that type-checking still passed. We had a test exposing the side effect, but our declaration continued to accept the handler's `void` return type.

<!-- ==================== AGENT TRANSCRIPT ==================== -->

{% capture fix_approval %}{% raw %}> everything is ok, go on{% endraw %}{% endcapture %}
{% include agent-message.html role="user" content=fix_approval %}

{% capture fix_plan %}{% raw %}I’ll change the handler to return a dispatch effect, rerun the regression test, then complete the review and frontend validation.{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" content=fix_plan %}

{% capture green_result %}{% raw %}The regression test now passes: the handler returns the dispatch description with the original payload. Formatting is complete, and the full frontend validation is running.

The test covers the agreed bug through the registered-handler boundary. The handler has no conditional branches, and the test checks both the dispatch contents and that it is the only returned effect.{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" content=green_result %}

{% capture fix_report %}{% raw %}Fixed reloadRequestedHandler to return effects.dispatch(...).

Behavior-protection results: The regression test failed before the fix and passes afterward. npm run agent-validate passed: lint, 2,136 tests, and production build.

Writing-rule findings: None.{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" content=fix_report %}

<!-- ===================== LAB CONTENT ===================== -->

## Closing the gap in the types

With the handler fixed, we went back to the declaration. We wanted handlers with no effects to return `{}`. There was no need for our application's types to accept every alternative supported by the JavaScript implementation.

<!-- ==================== AGENT TRANSCRIPT ==================== -->

{% capture tighten_request %}{% raw %}> ok, now restrict the types{% endraw %}{% endcapture %}
{% include agent-message.html role="user" content=tighten_request %}

{% capture tighten_plan %}{% raw %}I’ll restrict Effects to an effects map, check for handlers affected by that change, and run the frontend validation.{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" content=tighten_plan %}

{% capture type_inspection %}{% raw %}Ran cat .SKILLS/parallel-change/SKILL.md src/types/reffects.d.ts
Ran git status --short
Searched for \bEffects\b|\bEventHandler\b in src
Searched for registerEventHandler[^\n]*|=> undefined|=> null in reffects-adapters (exit 1){% endraw %}{% endcapture %}
{% include agent-message.html role="tool" content=type_inspection collapsible="true" summary="Show the type and usage inspection" %}

{% capture direct_change %}{% raw %}I’m applying the parallel-change skill’s direct-change path. The affected type declarations and adapter are local to the frontend, and this deliberately tightens their contract, so no staged compatibility layer is needed.

Effects will become Record<string, unknown>. Handlers with no effects will need to return {}.{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" content=direct_change %}

{% capture compiler_findings %}{% raw %}The stricter type found two test helpers that explicitly used void handlers. I’ll update those helpers to return {}; no additional production handlers need changes.

A separate compiler check also confirmed that the new type rejects direct dispatch returns, missing returns, null, and undefined, while accepting effects maps.{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" content=compiler_findings %}

<!-- ===================== LAB CONTENT ===================== -->

The only other changes needed were in two test helpers. The rest of the production handlers already returned effects maps.

<!-- ==================== AGENT TRANSCRIPT ==================== -->

{% capture type_progress %}{% raw %}The affected tests and type-checking pass with the stricter contract. Two test helpers now return empty effects maps. Formatting is complete, and the full frontend gate is running.{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" content=type_progress %}

{% capture validation_result %}{% raw %}npm run agent-validate passed: lint, type-checking, all 2,136 tests, and production build.{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" content=validation_result %}

<!-- ===================== LAB CONTENT ===================== -->

We ended up with this declaration:

```typescript
export type Effects = Record<string, unknown>;
```

## What we got from documenting the declarations

Documenting the type declarations and writing the post forced us to go through code written by an agent and ask questions about decisions we hadn't fully understood. We expected event handlers to return effects maps, so finding that their return type also allowed `void`, `null` and `undefined` made us investigate how those alternatives were being used. That led us to a side effect in a handler that should have been pure

We first fixed the handler to make it pure, protecting the fix with a regression test. Then we made the type more restrictive so that returning `void` would no longer pass type-checking. As we discussed with the agent, this doesn't guarantee purity: a handler could still execute a side effect and return `{}`. But it catches the particular mistake we found.

We had set out to reduce our comprehension debt by documenting the declarations. Along the way, we also found and fixed two problems with the help of the agent.

