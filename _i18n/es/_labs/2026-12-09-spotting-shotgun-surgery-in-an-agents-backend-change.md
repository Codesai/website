---
layout: post
title: "Spotting Shotgun Surgery in a Diff Led Us to Rethink an Aggregate"
date: 2026-12-09 00:00:00 +01:00
author: Manuel Rivero
linkedin: https://www.linkedin.com/in/manuel-rivero-54411271/
written_in: english
categories: [Agentic-AI, AI experiments, Refactoring, Object-Oriented Design, Code Smells, DDD]
---

In this session, we ask a coding agent to enforce a domain constraint in the frontend and backend. Both implementations pass their checks, but the backend diff shows one rule spread across several domain classes. We propose a new domain abstraction and ask the agent to compare the two designs. The review leads us to a more cohesive design. The way we enforce the invariant then prompts us to reconsider the design of the `Scenario` aggregate itself.

## Implementing an invariant for boarding regime percentages

The active boarding regime percentages must add up to at most 100% in STD, in MAX, and in each period. A period uses its own value for each regime where an override exists and inherits STD otherwise. We asked the agent to implement the constraint in the frontend and backend in parallel.

<!-- ==================== AGENT TRANSCRIPT ==================== -->

{% capture delegation %}{% raw %}> spawn two subagents one to fix the frontend validation (I agree with your view about the UX detail), and another for adding the backend invariant in the aggregate{% endraw %}{% endcapture %}
{% include agent-message.html role="user" content=delegation %}

{% capture spawned %}{% raw %}● Spawned 2 subagents (ctrl+o to expand){% endraw %}{% endcapture %}
{% include agent-message.html role="tool" content=spawned collapsible="true" summary="Show subagents' execution" %}

{% capture subagent_report %}{% raw %}Both subagents have finished and all validation gates passed.

Frontend changes

- frontend/src/app/pages/forecast/domain/cumulativeRegimeValidation.ts
  - Period columns now resolve each active cumulative boarding regime (pct_sa, pct_ad, pct_mp, pct_pc, pct_ti) as override ?? stdValue (summing null as 0), matching buildColumnParams.
  - Only period columns with at least one non-null active cumulative regime override are validated (empty period columns are not flagged when STD > 100%).
  - Editing a regime's STD re-validates all period columns that have at least one active regime override.
  - STD and MAX remain validated independently.
  - adjustableParameterKeys includes all positive effective contributors (both explicit overrides and inherited STD values) so highlighting and validation review work cleanly.
- frontend/tests/app/pages/forecast/domain/forecastInputValidation.spec.ts — added 8 unit tests covering partial overrides + STD fallback, 0 overrides taking precedence, STD edits pushing existing period overrides over 100%, empty periods skipped, out-of-range inherited STD, and independent MAX.
- Validation (frontend/): npm run format:changed and npm run agent-validate passed (ESLint, tsc, 183 test files / 1,953 tests, Vite build).

Backend changes

- src/main/java/com/dreamplace/cde/domain/shared/read/model/parameters/ParameterType.java — added isCumulativeBoardingRegime().
- src/main/java/com/dreamplace/cde/domain/forecast/write/model/exceptions/BoardingRegimeTotalExceededException.java — new domain exception (forStandard, forMax, forPeriod), mapped to HTTP 400 Bad Request in src/main/java/com/dreamplace/cde/infrastructure/shared/adapters/in/web/ApiExceptionHandler.java.
- src/main/java/com/dreamplace/cde/domain/forecast/write/model/NextParamsProducer.java, src/main/java/com/dreamplace/cde/domain/forecast/write/model/ScenarioParam.java, src/main/java/com/dreamplace/cde/domain/forecast/write/model/ScenarioParams.java, src/main/java/com/dreamplace/cde/domain/forecast/write/model/ScenarioPeriodOverrideParam.java, src/main/java/com/dreamplace/cde/domain/forecast/write/model/ScenarioPeriodOverrideParams.java, src/main/java/com/dreamplace/cde/domain/forecast/write/model/Scenario.java:
  - Scenario.update(...) now computes the full effective post-update state alongside the changed/created delta, validates STD <= 100, MAX <= 100, and each period with at least one cumulative boarding regime override (override ?? postUpdateStd ?? 0, sum <= 100) using exact BigDecimal arithmetic before committing state or recording changes (preserving atomicity and delta-only persistence).
- src/test/java/com/dreamplace/cde/domain/forecast/write/model/ScenarioTest.java & src/test/java/com/dreamplace/cde/infrastructure/forecast/write/adapters/in/web/ForecastParamsControllerTest.java — added domain and controller tests covering all cases and atomicity on failure.
- Validation (backend/): make test passed (1,785 tests, 0 failures, including ArchUnit) and make pmd passed (0 violations).{% endraw %}{% endcapture %}

{% include agent-message.html role="agent" render_markdown="true" content=subagent_report collapsible="true" summary="Show the subagents’ report" %}

<!-- ===================== LAB CONTENT ===================== -->

One subagent updated the frontend validation and the other enforced the invariant in `Scenario`. The backend computed the effective state after an update, checked the totals, and recorded only the values that had changed. The agent reported that the frontend validation suite, backend tests, and PMD all passed.

## Spotting shotgun surgery in the diff

As we reviewed the backend changes in [IntelliJ](https://www.jetbrains.com/idea/), what caught our attention was that the work needed to express the rule itself was spread through many files: one collection was summing the standard and maximum values, another the values of each period, etc. That was a sign of [shotgun surgery](https://refactoring.guru/smells/shotgun-surgery).

<!-- ==================== AGENT TRANSCRIPT ==================== -->

{% capture review_question %}{% raw %}> in the backend you changed a lot of files... why? Isn't it possible to create an all AllRegimes collection from the updated parameters and then validate in it? If the validations does not pass then throw the exception. Is this possible? Explain me your design, and compare with the one I'm telling you.{% endraw %}{% endcapture %}
{% include agent-message.html role="user" content=review_question %}

<!-- ===================== LAB CONTENT ===================== -->

The agent reopened the backend diff and distinguished between the state needed to check the invariant and the choice of where to put the rule.

<!-- ==================== AGENT TRANSCRIPT ==================== -->

{% capture design_comparison %}{% raw %}Yes — your AllRegimes idea is completely possible, and in fact it solves a real coupling problem in the current implementation.

1\. Why the current implementation touched so many files

There were two separate reasons:{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" render_markdown="true" content=design_comparison %}

{% capture design_comparison_reasons %}{% raw %}1. Unavoidable (effective vs. changed state): Previously, NextParamsProducer.produce(...) discarded all untouched existing params and returned only the delta (modified + newly created). Any design that validates cumulative sums needs the full post-update state
   (untouched + modified + created) while still emitting only the delta in Scenario.changes(). So NextParamsProducer, ScenarioParams, ScenarioPeriodOverrideParams, and Scenario had to be updated to keep both.
2. Avoidable (distributed validation logic): The subagent placed STD/MAX summing inside src/main/java/com/dreamplace/cde/domain/forecast/write/model/ScenarioParams.java, period summing inside
   src/main/java/com/dreamplace/cde/domain/forecast/write/model/ScenarioPeriodOverrideParams.java (passing ScenarioParams into it for STD fallback), and added helper methods to src/main/java/com/dreamplace/cde/domain/forecast/write/model/ScenarioParam.java and
   src/main/java/com/dreamplace/cde/domain/forecast/write/model/ScenarioPeriodOverrideParam.java. That spread one business rule across 4 classes.{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" render_markdown="true" content=design_comparison_reasons collapsible="true" summary="Show why the implementation touched so many files" %}

<!-- ===================== LAB CONTENT ===================== -->

The agent’s comparison favored building `AllRegimes` from the two collections of effective values. `Scenario` would compose them, and `AllRegimes` would perform the checks without either parameter collection needing to know about the other.

<!-- ==================== AGENT TRANSCRIPT ==================== -->

{% capture alternative_comparison %}{% raw %}2\. How your AllRegimes design would work

In Scenario.update(...), after producing the effective ScenarioParams and ScenarioPeriodOverrideParams:

- Extract only the boarding-regime values into a dedicated AllRegimes domain object (e.g. AllRegimes.from(effectiveScenarioParams, effectiveOverrides) or new AllRegimes(...)).
- Put all the cumulative-regime validation in AllRegimes (either self-validating on construction or via ensureWithinLimit()):
  - STD sum <= 100
  - MAX sum <= 100
  - For each period with a regime override, effective sum (override ?? std ?? 0) <= 100
- If it throws BoardingRegimeTotalExceededException, Scenario never commits state or records changes.

(Note: you still need the NextParamsProducer change so AllRegimes receives untouched existing regimes, not just the incoming delta.)

3\. Comparison{% endraw %}{% endcapture %}
{% capture comparison_table -%}
| Aspect | Current design (distributed) | Your AllRegimes design |
| --- | --- | --- |
| Cohesion | Rule is split across ScenarioParams, ScenarioPeriodOverrideParams, ScenarioParam, and ScenarioPeriodOverrideParam. | One class owns the entire boarding-regime rule (STD, MAX, and period+STD fallback). |
| Coupling | ScenarioPeriodOverrideParams now depends on ScenarioParams just to look up STD fallback. | ScenarioParams and ScenarioPeriodOverrideParams stay completely decoupled; Scenario composes AllRegimes from both. |
| Readability | ScenarioParams and ScenarioPeriodOverrideParams mix generic param collection logic with regime-specific business rules. | Generic collections stay clean and focused; the boarding-regime domain concept is explicit and easy to find. |
| Testability | Tested through the full Scenario aggregate. | Can be tested directly as a small, pure domain object and through ScenarioTest. |
| DDD fit | Tried to apply "each collection validates its own invariant", but the rule actually spans two collections. | Models the cross-collection invariant as an explicit Value Object / first-class collection constructed inside the aggregate boundary. |
{%- endcapture %}
{% capture comparison_conclusion %}{% raw %}Overall, AllRegimes is the cleaner design here because the STD-fallback rule inherently spans both ScenarioParams and ScenarioPeriodOverrideParams. Would you like me to refactor the backend to use AllRegimes?{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" render_markdown="true" content=alternative_comparison table=comparison_table table_label="Comparison of the current design and AllRegimes" after_table=comparison_conclusion %}

<!-- ===================== LAB CONTENT ===================== -->

## Giving the invariant one home

Before asking for the refactoring, we checked what `AllRegimes` would validate.

<!-- ==================== AGENT TRANSCRIPT ==================== -->

{% capture scope_question %}{% raw %}> Inside all regimes the condition should be held for STD, MaX and all the periods. Right?{% endraw %}{% endcapture %}
{% include agent-message.html role="user" content=scope_question %}

{% capture scope_answer %}{% raw %}Yes, exactly. Inside AllRegimes, the <= 100% invariant is enforced for:

1. STD — sum of all cumulative boarding regimes' STD values <= 100
2. MAX — sum of all cumulative boarding regimes' MAX values <= 100
3. All periods — for every period with at least one cumulative boarding regime override, sum of override ?? std ?? 0 across all cumulative boarding regimes <= 100 (periods with no overrides inherit STD verbatim, so they are automatically covered by check #1){% endraw %}{% endcapture %}
{% include agent-message.html role="agent" render_markdown="true" content=scope_answer %}

{% capture approval %}{% raw %}> yes, please!{% endraw %}{% endcapture %}
{% include agent-message.html role="user" content=approval %}

{% capture refactor_activity %}{% raw %}● Explored 9 files (Scenario.java, ScenarioParams.java, ScenarioParam.java, +6)
● Edited 6 files (AllRegimes.java, ScenarioParam.java, ScenarioPeriodOverrideParam.java, +3)
● Ran (make test && make pmd && git status --short) (ctrl+o to expand){% endraw %}{% endcapture %}
{% include agent-message.html role="tool" content=refactor_activity collapsible="true" summary="Show the refactoring and validation commands" %}

<!-- ===================== LAB CONTENT ===================== -->

Earlier, the agent had suggested two ways to check the invariant. `AllRegimes` could validate itself during construction, or `Scenario` could call `ensureWithinLimit()` explicitly. We asked for the explicit call.

<!-- ==================== AGENT TRANSCRIPT ==================== -->

{% capture validation_method %}{% raw %}> execute the invariant via ensureWithinLimit{% endraw %}{% endcapture %}
{% include agent-message.html role="user" content=validation_method %}

<!-- ===================== LAB CONTENT ===================== -->

After the refactoring and the method rename, `Scenario.update` checks the proposed state through one call before assigning the updated collections and recording changes.

```java
AllRegimes.from(effectiveScenarioParams, effectiveOverrides).ensureWithinLimit();
```

`AllRegimes` owns the STD, MAX, and period calculations together. The two generic parameter collections no longer carry regime-specific validation or depend on each other for it, and the two individual parameter classes returned to their original form.

The review also caught a private method named `commitScenarioUpdates` that only assigned two fields. We asked what it added, then agreed to inline the assignments. The agent reported the results of its rerun.

<!-- ==================== AGENT TRANSCRIPT ==================== -->

{% capture final_backend_check %}{% raw %}● Ran (make test && make pmd) (ctrl+o to expand){% endraw %}{% endcapture %}
{% include agent-message.html role="tool" content=final_backend_check collapsible="true" summary="Show the final backend check command" %}

{% capture checks_report %}{% raw %}Both make test (1,785 tests, 0 failures) and make pmd (0 violations) passed.{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" render_markdown="true" content=checks_report %}

<!-- ===================== LAB CONTENT ===================== -->

## What the temporary collection revealed about `Scenario`

A question about the name `ensureWithinLimit` led to a suggestion from the agent that `AllRegimes` could validate itself during construction. We asked what would happen to the resulting object.

<!-- ==================== AGENT TRANSCRIPT ==================== -->

{% capture construction_question %}{% raw %}> The problem with making it slef-validating on construction is that later we don't use the object for anythoing, right?{% endraw %}{% endcapture %}
{% include agent-message.html role="user" content=construction_question %}

{% capture construction_answer %}{% raw %}Exactly. Calling AllRegimes.from(...) and discarding the returned object looks like dead code (and relies on a constructor side effect), which is confusing to readers.{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" render_markdown="true" content=construction_answer %}

<!-- ===================== LAB CONTENT ===================== -->

This raised a question about the model. `Scenario` created an `AllRegimes` object for a single check and had no further use for it. We wondered what that temporary object told us about the design of the aggregate.

<!-- ==================== AGENT TRANSCRIPT ==================== -->

{% capture model_diagnosis %}{% raw %}> This is a symptom that the model is not quite right, the paramters collections are to close to the DB tables, but let's leave it this way for the moment{% endraw %}{% endcapture %}
{% include agent-message.html role="user" content=model_diagnosis %}

{% capture model_diagnosis_reply %}{% raw %}Spot on — ScenarioParams and ScenarioPeriodOverrideParams mirror the two DB tables (scenario_hotel_std_params and scenario_hotel_period_values) rather than modeling domain concepts like boarding regime distributions directly on Scenario, which is why AllRegimes has to be projected on the fly.

Keeping it as-is for now is a good pragmatic stopping point — everything is clean, isolated in src/main/java/com/dreamplace/cde/domain/forecast/write/model/AllRegimes.java, and all frontend and backend checks are green. Let me know whenever you want to tackle anything else!{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" render_markdown="true" content=model_diagnosis_reply %}

{% capture model_proposal %}{% raw %}> If we'd think the model better Scenario would have a BoardingRegimes entity and then other parameters each inside with period, STD and max forecasts, what do you think?{% endraw %}{% endcapture %}
{% include agent-message.html role="user" content=model_proposal %}

<!-- ===================== LAB CONTENT ===================== -->

In that sketch, `BoardingRegimes` would be part of `Scenario` and own the cumulative rule directly. Each other parameter would own its STD, MAX, and period values, so rules that compare those values could live alongside them. The trade-off was more repository mapping to assemble the domain objects from the existing rows and translate changes back into rows.

<!-- ==================== AGENT TRANSCRIPT ==================== -->

{% capture model_proposal_reply %}{% raw %}That's a much better domain model — it's textbook DDD moving from a table-driven model to an invariant-driven model.

Why it works so well here

1. Invariants become native instead of projected:
   - BoardingRegimes owns SA, AD, MP, PC, TI together with their STD, MAX, and period overrides. The <= 100% rule (including STD fallback for periods) lives directly inside BoardingRegimes, and the object is real aggregate state rather than a throwaway validator like AllRegimes.
   - Each other parameter owns its own STD, MAX, and period overrides together, which makes validation of individual parameters more cohesive. In the current design, a check that needs values from both collections would require another cross-collection projection.
2. Matches what DepartmentParameters already started doing:
   - src/main/java/com/dreamplace/cde/domain/forecast/write/model/DepartmentParameters.java already groups a department's STD/MAX and period overrides together under one concept instead of splitting by table. Applying the same idea to scenario parameters makes the whole aggregate consistent.
3. Cleaner update flow:
   - Scenario.update(...) simply routes regime updates to boardingRegimes and other parameter updates to their owning parameter, instead of juggling parallel ScenarioParams / ScenarioPeriodOverrideParams collections and UpdateResult(effective, changes) wrappers.

The main trade-off

- **src/main/java/com/dreamplace/cde/infrastructure/forecast/write/adapters/out/persistence/PostgresSqlScenarioRepository.java** has to do a bit more mapping on load and save (assembling BoardingRegimes + per-parameter objects from the two SQL tables, and flattening ScenarioChanges back into rows). In Hexagonal/DDD that's actually where that translation belongs — keeping the database schema from leaking into the domain model.

If you later add more cross-column rules, refactoring Scenario toward that shape will pay for itself immediately.{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" render_markdown="true" content=model_proposal_reply %}

{% capture exploration_only %}{% raw %}> don't change anything, just to explore{% endraw %}{% endcapture %}
{% include agent-message.html role="user" content=exploration_only %}

{% capture exploration_reply %}{% raw %}Understood — leaving everything untouched! Happy to explore more design ideas whenever you want.{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" render_markdown="true" content=exploration_reply %}

<!-- ===================== LAB CONTENT ===================== -->

We kept the `AllRegimes` refactoring and renamed `AllRegimes` to `BoardingRegimes` in [IntelliJ](https://www.jetbrains.com/idea/). We then asked the agent to document what it would take to make `BoardingRegimes` part of `Scenario`’s state and let each remaining parameter own its STD, MAX, and period values.

<!-- ==================== AGENT TRANSCRIPT ==================== -->

{% capture design_note_request %}{% raw %}> save in a markdown document in docs/suggestions this conversation about a better model. Imagine what changes it would involve, and add them there as well{% endraw %}{% endcapture %}
{% include agent-message.html role="user" content=design_note_request %}

{% capture design_note_activity %}{% raw %}● Edited 1 file (domain-shaped-forecast-scenario-aggregate.md) (ctrl+o to expand){% endraw %}{% endcapture %}
{% include agent-message.html role="tool" content=design_note_activity collapsible="true" summary="Show the design note edit" %}

{% capture design_note_reply %}{% raw %}Saved to docs/suggestions/domain-shaped-forecast-scenario-aggregate.md.

It captures:

- The context and symptoms from the current table-shaped model (ScenarioParams / ScenarioPeriodOverrideParams + throwaway AllRegimes projection).
- The proposed domain-shaped Scenario model (BoardingRegimes + per-parameter ParameterForecast owning STD, MAX, and period overrides together).
- Trade-offs compared to the current design.
- The concrete changes involved across domain model, repository hydration, web adapter (unchanged), tests/builders, and a two-step incremental migration path.{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" render_markdown="true" content=design_note_reply %}

<!-- ===================== LAB CONTENT ===================== -->

## Conclusion

Recognizing [shotgun surgery](https://refactoring.guru/smells/shotgun-surgery) helped us spot a design problem in the backend change. We suggested moving the invariant to `AllRegimes` so the STD, MAX, and period calculations could be understood and changed together.

Exploring further exposed a deeper problem in `Scenario`, whose design mirrored the database tables. We sketched an alternative aggregate design in which `Scenario` would hold `BoardingRegimes` directly and each other parameter would own its STD, MAX, and period values.

We saved the alternative and a possible two-step migration in a design note so we could weigh the trade-offs at our own pace and use the proposed design as the target for a planned refactoring.
