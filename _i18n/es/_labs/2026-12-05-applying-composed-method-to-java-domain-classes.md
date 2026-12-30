---
layout: post
title: "Applying Kent Beck’s Composed Method Pattern to Get More Readable Domain Classes"
date: 2026-12-05 00:00:00 +01:00
author: Manuel Rivero
linkedin: https://www.linkedin.com/in/manuel-rivero-54411271/
written_in: english
categories: [Agentic-AI, AI experiments, Refactoring, Object-Oriented Design]
---

In this session, we asked a coding agent to review the public methods of some domain classes it had recently created. 

We wanted it to apply Kent Beck’s [Composed Method](https://c2.com/ppr/wiki/WikiPagesAboutRefactoring/ComposedMethod.html) pattern where it would improve readability and explain its decision.

## Agreeing on what to look for

<!-- ==================== AGENT TRANSCRIPT ==================== -->

{% capture pattern_question %}{% raw %}> do you know kent Beck's composed method implementation pattern?{% endraw %}{% endcapture %}
{% include agent-message.html role="user" content=pattern_question %}

{% capture pattern_response %}{% raw %}Yes, absolutely. Kent Beck's Composed Method pattern (from Smalltalk Best Practice Patterns and Implementation Patterns) is built on two core rules:

1. Single Level of Abstraction (SLAP):
   Every operation or call inside the method operates at the same conceptual level. It never mixes high-level business workflow steps with low-level details (such as raw loops, list manipulation, or null checks).

2. Read like an outline / recipe:

   The method does one identifiable task by delegating its subtasks to clearly named helper methods. It is typically very short (often 3–8 lines) and reads almost like top-down prose:

   ```java
   public void apply(Order order) {
       validate(order);
       calculateDiscounts(order);
       chargeCustomer(order);
       sendConfirmation(order);
   }
   ```

3. Intent-revealing names:
   Method names communicate what is being done rather than how, allowing readers to understand the policy at a glance before descending into detail.

Are you spotting a place in our newly created or refactored classes where methods are mixing levels of abstraction or doing too much inline?{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" render_markdown="true" content=pattern_response %}

<!-- ===================== LAB CONTENT ===================== -->

With this initial question we were applying [Check Alignment](https://lexler.github.io/augmented-coding-patterns/patterns/check-alignment/) from [Augmented Coding Patterns](https://lexler.github.io/augmented-coding-patterns/). 
Asking the agent to explain Composed Method first let us check that we understood the pattern the same way before it touched the code.

## Reviewing the forecast domain classes

<!-- ==================== AGENT TRANSCRIPT ==================== -->

{% capture review_request %}{% raw %}> Ok, go thorugh the new domain classes, you've created and apply it to the public methods if it's needed. After doing it, report to me where you did it adn why and where you didn't and why not?{% endraw %}{% endcapture %}
{% include agent-message.html role="user" content=review_request %}

{% capture refactoring_activity %}{% raw %}● Ran (find src/main/java/com/dreamplace/cde/domain/forecast/write -type f)
● Explored 16 files (Scenario.java, ScenarioDepartments.java, DepartmentParameters.java, +13)
● Edited 7 files (NewParams.java, Scenario.java, ScenarioDepartments.java, +4)
● Ran 2 commands (make pmd · make test) (ctrl+o to expand){% endraw %}{% endcapture %}
{% include agent-message.html role="tool" content=refactoring_activity collapsible="true" summary="Show file inspection, edits, and commands" %}

{% capture test_update %}{% raw %}I've applied the Composed Method pattern to the domain classes and started make test. I'll report the full breakdown as soon as the test suite finishes.{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" render_markdown="true" content=test_update %}

<!-- ===================== LAB CONTENT ===================== -->

## Where the agent applied the pattern

The report shows how the agent moved parameter extraction and collection handling into named steps. For example, `Scenario.update` now reads in the order the aggregate applies and records forecast changes.

<!-- ==================== AGENT TRANSCRIPT ==================== -->

{% capture applied_report %}{% raw %}I am waiting for make test to complete.

Here is the review and application of Kent Beck’s Composed Method pattern across the domain classes in com.dreamplace.cde.domain.forecast.write.model:

### Where Composed Method Was Applied & Why

#### 1. Scenario.update

- Before: Mixed validation, chained nested parameter extractions (newParams.standardParams().byScenario()), field assignments, and instantiation of ScenarioChanges all inside one 18-line block.
- Why applied: It represents the core lifecycle workflow of the Aggregate Root. By composing it into single-level-of-abstraction helper steps, the public method reads as a direct recipe:

  ```java
  public void update(NewParams newParams, ForecastParamsIdGenerator idGenerator) {
      validate(newParams, idGenerator);
      var updatedScenarioParams = updateScenarioParams(newParams, idGenerator);
      var updatedScenarioOverrides = updateScenarioOverrides(newParams, idGenerator);
      var departmentChanges = updateDepartments(newParams, idGenerator);
      recordChanges(updatedScenarioParams, updatedScenarioOverrides, departmentChanges);
  }
  ```

#### 2. ScenarioDepartments.from and ScenarioDepartments.applyChanges

- Before:
  - from(...) mixed ID set accumulation with stream-mapping to entities.
  - applyChanges(...) mixed outer collection iteration and combining logic with inner department lookup, change slicing, and invocation.
- Why applied: Separated collection traversal from per-department change application (applyDepartmentChanges) and department reconstitution (collectDepartmentIds + createDepartments), keeping each public entry point focused on coordinating the steps.

#### 3. DepartmentParameters.applyChanges

- Before: Contained inline null checks, conditionally mutated fields, and wrapped empty collections inline for standard params and period overrides.
- Why applied: Decomposed into updateParams(...) and updateOverrides(...), bringing applyChanges down to 3 lines at the same conceptual level:

  ```java
  public DepartmentChanges applyChanges(
          DepartmentStandardForecastValues standardChanges,
          List<PeriodOverrideByDepartment> overrideChanges,
          ForecastParamsIdGenerator idGenerator
  ) {
      var updatedParams = updateParams(standardChanges, idGenerator);
      var updatedOverrides = updateOverrides(overrideChanges, idGenerator);
      return new DepartmentChanges(updatedParams, updatedOverrides);
  }
  ```

#### 4. ScenarioParam.update and DepartmentParam.update

- Before: Used inline nested ternary operators with 3-level-deep accessors (change.std().parameter().value() == null ? ... : ...).
- Why applied: Extracted intent-revealing helpers resolveStd(change), resolveMax(change), and hasValue(forecastValue) so the update method reads cleanly as producing the new parameter from resolved parts.

#### 5. NextParamsProducer.produce

- Before: 35-line method mixing two nested loops (matching existing items) and stream existence filters (checking if changes were new) with final list merging.
- Why applied: Divided cleanly into its three constituent tasks at the same level of abstraction:

  ```java
  public static <C, P> List<P> produce(...) {
      var updated = updateExisting(existing, changes, matcher, updater);
      var created = createNew(existing, changes, matcher, creator);
      return CollectionsUtils.merge(updated, created);
  }
  ```{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" render_markdown="true" content=applied_report %}

<!-- ===================== LAB CONTENT ===================== -->

## Where the existing methods were already clear

The second half of the same reply explains why direct delegations, simple value updates, and an application-service method already written as a sequence of steps stayed as they were.

<!-- ==================== AGENT TRANSCRIPT ==================== -->

{% capture remaining_report %}{% raw %}### Where Composed Method Was NOT Applied & Why

1. **ScenarioParams, ScenarioPeriodOverrideParams, DepartmentParams, DepartmentPeriodOverrideParams**:
   - Methods like applyChanges(...) already consist of a single delegation call to NextParamsProducer.produce(...) returning a new instance.
   - Methods like departmentIds(), forDepartment(), and combine() are already single-line, atomic expressions without mixed levels of abstraction.

2. **ScenarioPeriodOverrideParam.update and DepartmentPeriodOverrideParam.update**:
   - Already a single line: return new ScenarioPeriodOverrideParam(id, change);. There are no intermediate steps or mixed abstractions.

3. **ScenarioChanges and DepartmentChanges**:
   - Data records whose public methods (empty(), isEmpty(), combine()) are pure boolean predicates or constructor calls.

4. **UpdatingForecastParamsUseCase.update**:
   - Already composed of 4 simple steps at the application service abstraction level: load aggregate, extract params, invoke aggregate command, and save aggregate.{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" render_markdown="true" content=remaining_report %}

<!-- ===================== LAB CONTENT ===================== -->

## `Scenario.update` before and after the refactoring

These are the versions of one of the methods before and after the refactoring:

### Before

The original method validates its arguments, pulls scenario and department inputs from `newParams`, applies the updates, assigns the updated scenario fields, and constructs a `ScenarioChanges` object. To follow the update sequence, the reader has to work through chained accessors and the details of how the changes are stored. [Open the original method on GitHub Gist](https://gist.github.com/trikitrok/5f5d334de0b07e2f9126a63828f9bc9c).

<script src="https://gist.github.com/trikitrok/5f5d334de0b07e2f9126a63828f9bc9c.js"></script>

### After

The refactored method names each step with a helper. `validate` checks the arguments, `updateScenarioParams` and `updateScenarioOverrides` handle the two scenario updates, and `updateDepartments` applies the department changes. The final call passes all three results to `recordChanges`. [Open the refactored method on GitHub Gist](https://gist.github.com/trikitrok/4e6164a4b2bcde27f972bb81775f4130).

<script src="https://gist.github.com/trikitrok/4e6164a4b2bcde27f972bb81775f4130.js"></script>

The second version makes the order and dependencies visible at a glance. Each statement describes one step in the update, and the final call shows exactly which results it needs. Readers can follow the whole workflow at one level of abstraction and open a helper when they need to see how that step works.

## Conclusion

The agent applied successfuly the Composed Method pattern, explaining where it improved readability and where the existing methods were already clear. 

That convinced us to add the pattern to our skill for writing domain code. Since then, we’ve found the domain code that agents write much easier to read.
