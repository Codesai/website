---
layout: post
title: "Using Reffects from TypeScript"
date: 2026-12-14 06:30:00.000000000 +01:00
type: post
published: false
categories:
  - TypeScript
  - JavaScript
  - Effects and Coeffects
  - React
tags:
  - Reffects
  - TypeScript
author: Manuel Rivero
linkedin: https://www.linkedin.com/in/manuel-rivero-54411271/
written_in: english
small_image: reffects_visual_metaphor-480.webp
---

## Introduction.

In a [previous post]({% post_url 2026-10-05-cleaning-up-ai-slop-with-ai %}), we mentioned that we had written local type declarations to use Reffects from TypeScript in our current client project.

The versions of `reffects`, `reffects-store`, and `reffects-batteries` installed in our project are written in JavaScript and don't include TypeScript declarations. We wanted to keep using them while moving the application's frontend to TypeScript.

We generated the declarations incrementally with coding agents while porting Reffects' TODO example and its tests to TypeScript. That gave us a small application in which to use the declarations before bringing in the first screen of the client's application.

## Describing the existing JavaScript API.

Reffects is a small synchronous event bus implementing the Effects as Data pattern. We described why we developed it in [another post]({% post_url 2026-10-20-a-flash-from-the-past %}).

When we dispatch an event, Reffects resolves the inputs declared by its handler, which we call *coeffects*. It then calls the handler with those inputs and the event's payload. The handler returns descriptions of the *effects* to perform, and Reffects executes them using the corresponding effect handlers.

For example, a handler can receive a value read from application state and return a description of a state update. The handler itself doesn't read or modify the store. This separation lets us test its behavior by passing inputs and checking its return value.

We added three declaration files under `src/types`, one for each package:

- `reffects.d.ts` describes events, handlers, effects, and coeffects.
- `reffects-store.d.ts` describes the store, state builders, and React subscriptions.
- `reffects-batteries.d.ts` describes the built-in HTTP, cookie, global value, and query parameter helpers.

Each file uses `declare module` with the corresponding package name. For example, the declarations for the event bus live inside `declare module "reffects"`.

Both our application and test TypeScript configurations include `src`, so TypeScript picks up these files automatically. Runtime imports still resolve to the installed JavaScript packages through Vite. The declarations describe that code; they don't replace it or add runtime checks.

We also have a fourth file, `state-batteries.ts`. It's a regular TypeScript module exporting an interface for the state builders.

## Typing event handlers.

An `EventDescription` is either a string event ID or an object with an `id` and an optional `payload`. A `CoeffectDescription` follows a similar structure, but its optional configuration is called `data`.

The resolved `Coeffects` passed to a handler are a record with `unknown` values. `Effects` describes the map from effect IDs to the data needed to perform them. A handler can also return `null`, `undefined`, or nothing when there are no effects to run. An empty effect map serves the same purpose.

We used generics to let each event handler declare its payload and return type (simplified here):

```typescript
type NoPayload = void;

type EventHandler<TPayload = unknown, TEffects = Effects> =
  [TPayload] extends [NoPayload]
    ? (coeffects: Coeffects) => TEffects
    : (coeffects: Coeffects, payload: TPayload) => TEffects;
```

This lets a handler with `NoPayload` take only the coeffects argument. A handler that needs a payload takes both arguments.

The brackets around `TPayload` and `NoPayload` make the conditional check the payload type as a whole. A payload such as `SomePayload | undefined` keeps the two-argument signature, with that union as the second argument's type.

`registerEventHandler` takes the event ID, the handler, and an optional list of coeffect descriptions.

The declarations also type the configuration received by coeffect handlers and the records they return for injection. Effect handlers declare the data they consume and return `void`.

These generics apply to individual handler signatures. Event IDs are still strings. Registering a handler for an ID doesn't teach TypeScript which payload must accompany that ID in a later call to `dispatch`.

The list of coeffects supplied during registration doesn't determine the type of the resolved inputs inside the handler. Those values still need to be typed or narrowed where we consume them.

## Describing the store API.

Reffects Store exports `store`, the mutable state container, and `state`, which contains builders for descriptions of state reads and updates. Event handlers can use these builders without accessing the store directly.

`Store.getState` accepts an optional path, either a dotted string or a read-only array of string and number segments. It returns `unknown` because the declaration doesn't specify the structure of the stored state.

For writes, we declared a `Mutation` type with an optional path in the same formats and an optional `newValue`, also typed as `unknown`. `Store.setState` accepts one mutation or an array of them.

`initialize` and `reset` take state records, with the initial state optional for `initialize`. The listener methods are optional in our interface and pass `unknown` state to callbacks.

`registerStateBatteries` registers the read, set, and merge handlers together. `registerStateEffect` and `registerStateCoeffect` register the set effect and get coeffect individually. Each accepts an optional store.

The exported `state` object is declared as `unknown` here. Its builder methods are described separately by `StateBatteries<TState>`.

## Typing subscriptions.

Reffects Store's `subscribe` connects application state to React components.

Our `subscribe<TState, P, CP>` declaration distinguishes three types: the state received by the mapping function (`TState`), the component's own props (`P`), and the props selected from state (`CP`). The wrapped component receives `P & CP`. The returned `NamedExoticComponent<P>` only requires callers to supply the component's own props.

The subscribed component reads state and passes the selected values to the view through props. The view doesn't need to know about Reffects or the structure of application state.

Injected props are a separate optional record, and a fourth argument can supply a store.

## The interface for state builders.

The `StateBatteries<TState>` interface describes the three methods on the package's `state` object: `get`, `set`, and `merge`.

It uses `Paths<TState>`, a type that generates a union of dotted paths from the string keys of a state type. We include paths to objects as well as paths to their children. Path generation stops at arrays, maps, sets, dates, regular expressions, and functions, which can be addressed at their containing key.

- `get` takes a `Record<string, Paths<TState>>`, mapping handler-chosen aliases to paths, and returns a `CoeffectDescription`.
- `set` takes a `Partial<Record<Paths<TState>, unknown>>` and returns a `"state.set"` effect. The keys are checked paths, but replacement values remain `unknown`.
- `merge` takes a `Record<string, unknown>` representing a nested patch and returns a `"state.merge"` effect. The patch isn't recursively checked against `TState`.

The return type of `get` doesn't carry the aliases' value types into an event handler. It describes the coeffect to resolve, so the handler still has to type or narrow the inputs it consumes.

## Typing the built-in effects and coeffects.

HTTP effects reuse `EventDescription` for callbacks. They also accept a tuple containing an event ID followed by additional arguments. The tuple must start with a string ID; an empty tuple is accepted where a callback can be unused.

For example, a success callback can be described as:

```typescript
successEvent: ["rolesLoaded", hotelId]
```

The HTTP battery puts its callback arguments first in the dispatched payload array, followed by `hotelId`.

Our declaration requires a success event for `http.get`, while the callbacks for the mutation builders are optional. `http.post` also exposes configuration and an `alwaysEvent`.

Each builder returns a record with its particular effect key, such as `"http.post"`. That lets an event handler combine it with other effect descriptions using object spread.

Request bodies, configuration, and the values in those effect records remain `unknown`. `registerHttpBatteries` also accepts an optional client typed as `unknown`. These declarations don't validate HTTP responses.

The same file covers cookies, global values, and query parameters. For example, `cookies.remove` describes its key and optional path and domain, while `globals.get` accepts paths or aliases for paths. The values returned by these coeffect builders remain `unknown` in our declarations.

The infrastructure setup registers these batteries and supplies their dependencies. Feature code builds descriptions, and the JavaScript handlers continue to interpret and execute them.

Later, we added application adapters to make more use of these definitions. We'll describe those in a future post.
