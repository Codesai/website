---
layout: post
title: "Making Reffects Safer to Use with TypeScript Adapters and a Decorator"
date: 2026-12-22 06:30:00.000000000 +01:00
type: post
published: true
categories:
  - TypeScript
  - JavaScript
  - Effects and Coeffects
  - React
  - Reffects
  - Comprehension Debt
author: Manuel Rivero
linkedin: https://www.linkedin.com/in/manuel-rivero-54411271/
written_in: english
small_image: small-reffects-adapters-and-decorator.jpg
---

## Introduction.

In a [previous post]({% post_url 2026-12-14-typing-reffects-for-typescript %}), we described the type declarations we wrote to use [Reffects](https://github.com/trovit/reffects) from TypeScript and mentioned that we had also created some application adapters.

When using Reffects from JavaScript, we could make several kinds of mistakes:

- Read or update state paths that didn't exist.
- Use a value read from state as if it had a different type.
- Write a value of the wrong type to a valid state path.
- Supply incorrectly typed injected props to subscribed components.
- Register two handlers under the same event ID, with the later registration shadowing the earlier one.

These mistakes could go unnoticed until the affected code ran, possibly in production. We wanted to shorten that feedback cycle.

In this post, we'll explain how we used application adapters to detect some of these mistakes at compile time and a registration decorator to detect duplicate event registrations during bootstrap.

## Avoiding mistakes when reading and updating state.

The type declarations we wrote in the previous post were a first step towards avoiding some of these mistakes. However, the store API still accepts arbitrary path strings, returns `unknown` when reading state, and accepts replacement values of any type when updating state.

To improve on this, we need information that the Reffects package declarations don't have: the structure of our application's state, described by `AppState`.

We have two ways of reading and updating state when using Reffects:

- Indirectly, by creating descriptions of state effects and coeffects.
- Directly, through the store API.

We wrote an adapter for each of them, using `AppState` to provide additional compile-time checks.

### Reading or updating a path that doesn't exist.

When using the original Reffects API, something as simple as a typo in a path, writing `"user.nmae"` when we meant `"user.name"`, could go unnoticed until we ran the affected code. To let TypeScript detect these mistakes, we first needed a way of describing all the valid paths into our application's state.

We wrote a generic type, `Paths<TState>`, that generates a union of dotted paths from the structure of a given state type. For example:

```typescript
type State = {
  user: {
    name: string;
    active: boolean;
  };
};

type StatePaths = Paths<State>;
// "user" | "user.name" | "user.active"
```

Notice that we include paths to objects as well as paths to their children. We've chosen not to descend into certain types, such as arrays, maps, sets, dates, regular expressions, and functions. We can still access these values through their containing keys<a href="#nota1"><sup>[1]</sup></a>.

This is how we implemented `Paths<TState>`:

```typescript
// Types we treat as opaque when generating dotted state paths.
// We include the path to the value itself but don't descend into it.
type OpaqueValue =
  | readonly unknown[]
  | Map<unknown, unknown>
  | Set<unknown>
  | WeakMap<object, unknown>
  | WeakSet<object>
  | Date
  | RegExp
  | ((...args: never[]) => unknown);

// Recursively builds all valid dot-notation path strings for a given type
export type Paths<T, Prefix extends string = ""> = T extends OpaqueValue
  ? never
  : T extends object
    ? {
        [K in keyof T & string]:
          `${Prefix}${K}` | Paths<T[K], `${Prefix}${K}.`>;
      }[keyof T & string]
    : never;
```

#### Checking paths in state effects and coeffects.

When working with event handlers, we use the `state` object exported by `reffects-store` to create descriptions of state effects and coeffects.

To let TypeScript check the paths used in those descriptions, we wrote the following generic interface in `state-batteries.ts`:

```typescript
interface StateBatteries<TState extends object> {
  get(extractions: Record<string, Paths<TState>>): CoeffectDescription;

  set(mutations: Partial<Record<Paths<TState>, unknown>>): {
    "state.set": Record<string, unknown>;
  };

  merge(deepPartialState: Record<string, unknown>): {
    "state.merge": Record<string, unknown>;
  };
}
```

`TState` describes the application's state. Using `Paths<TState>` for the path values in `get` and the path keys in `set` lets the compiler check them against that structure.

Using our previous example of `State`, suppose we have an object `exampleState` typed as `StateBatteries<State>`:

```typescript
exampleState.get({ currentName: "user.name" });
// Returns a CoeffectDescription.

exampleState.set({ "user.name": "Ada" });
// Returns a "state.set" effect description.

exampleState.merge({ user: { active: true } });
// Returns a "state.merge" effect description.
```

If we make the typo we saw earlier in either of these object literals, TypeScript will now report an error<a href="#nota2"><sup>[2]</sup></a>:

```typescript
exampleState.get({ currentName: "user.nmae" });
// Type error: "user.nmae" is not a valid path.

exampleState.set({ "user.nmae": "Ada" });
// Type error: "user.nmae" is not a valid path.
```

Although we've managed to make TypeScript check the paths used in `get` and `set`, there are still some limitations to what it can check through this interface:

- In the case of `get`, the returned `CoeffectDescription` doesn't determine the types of the values that the event handler receives in its coeffects. In our example, the handler receives a value under `coeffects.state.currentName`, but we still have to type or narrow it where we consume it.

- In the case of `set`, TypeScript doesn't check the types of the replacement values. We could still supply a value of a different type from the one expected at `"user.name"`, since replacement values are typed as `unknown`.

- In the case of `merge`, TypeScript doesn't check the nested patch against `TState`, since its parameter is typed as `Record<string, unknown>`.


#### Applying the checks to our application.

So far, everything we've written is independent of our application's state structure. To apply these checks to our application, we just need to use `StateBatteries<TState>` with `AppState` as its type parameter.

That's what we do in our `typedState` adapter, defined in `src/app/reffects-adapters/typed-state.ts`:

```typescript
import { state } from "reffects-store";
import type { StateBatteries } from "../../types/state-batteries.ts";
import type { AppState } from "../app-state.ts";

export const typedState = state as StateBatteries<AppState>;
```

As we saw in the previous post, our package declaration types the imported `state` as `unknown`. By asserting its type as `StateBatteries<AppState>`, we let TypeScript check the paths we use when creating descriptions of state effects and coeffects without changing anything in Reffects.

At runtime, `typedState` is just the original `state` object exported by `reffects-store`<a href="#nota3"><sup>[3]</sup></a>.

The following event handler describes two effects: updating the application's state to indicate that a logout request is in progress and performing the HTTP request to log out.


```typescript
function logoutRequestedHandler() {
  return {
    ...typedState.set({ "shell.auth.submitting": true }),
    ...http.post({
      url: AUTH_ENDPOINT,
      body: { action: "logout" },
      successEvent: AUTH_EVENTS.logoutSucceeded,
      errorEvent: AUTH_EVENTS.logoutFailed,
    }),
  };
}
```

Thanks to `typedState`, TypeScript can check whether `"shell.auth.submitting"` is a valid path into our application's state.

This shortens the feedback cycle considerably. We don't even need to compile the application explicitly to discover that we've used a path that doesn't exist. As you can see in the following video, the IDE detects the mistake as we're writing the code.

<figure>
  <video controls preload="metadata"
         width="960" height="540"
         style="max-width: 100%; height: auto;">
    <source src="/assets/compiler-gets-wrong-app-state-paths.mp4" type="video/mp4">
    <a href="/assets/compiler-gets-wrong-app-state-paths.mp4">Download the video</a>.
  </video>
  <figcaption>The IDE detecting an invalid state path in a state effect description.</figcaption>
</figure>



### Using a state value as if it had a different type.

Checking that a path exists is useful, but it would be even more useful if TypeScript also knew the type of the value at that path.

For instance, this is what we'd like to happen when reading `"shell.user.name"` from our application's state:

```typescript
const name = typedStore.getState("shell.user.name");
// name: string

name.toUpperCase();
name.toFixed(2); // Type error: toFixed does not exist on string.
```

The package declarations give us some protection by returning `unknown`: we have to narrow or otherwise type the value before using it. However, the compiler still doesn't know the type associated with the path. 

Since we already know the structure of our application's state, we should be able to infer the type of the value from its path. This is what we wanted to achieve with our `typedStore` adapter, which we use when accessing the store directly in bootstrap, infrastructure, and test setup code.

Let's start by using `Paths` to obtain the valid paths into our application's state:


```typescript
type AppPath = Paths<AppState>;
```

What we need now is a way of obtaining the type of the value at any of those paths. To do that, we wrote another generic type, `PathValue<T, P>`:

```typescript
type PathValue<T, P extends string> = P extends `${infer Head}.${infer Tail}`
  ? Head extends keyof T
    ? PathValue<T[Head], Tail>
    : never
  : P extends keyof T
    ? T[P]
    : never;
```

This type recursively traverses the structure of the state type, following the segments of the dotted path until it obtains the type of the value we're interested in. An invalid segment yields `never`<a href="#nota4"><sup>[4]</sup></a>.

The following examples use the same `State` type we used to explain `Paths<TState>`:

```typescript
type Name = PathValue<State, "user.name">;
// string

type Active = PathValue<State, "user.active">;
// boolean
```

By combining these two types, `AppPath` and `PathValue`, we can provide two overloads of `getState` in our `typedStore` adapter:

- When we don't supply a path, it returns `AppState`.

- When we supply a path, TypeScript checks that it's valid and infers the type of the value at that path.

This allows us to read values from the store without having to narrow their types or use type assertions every time.

It's worth mentioning that our adapter delegates the reads to the original Reffects store and doesn't perform any runtime validation of the returned values. Also, this inference applies to direct reads through `typedStore`; the state coeffect descriptions from the previous section still don't determine the types received by event handlers.


### Writing a value of the wrong type to a valid path.


Checking that a path exists doesn't prevent us from writing `"false"` to a boolean field. With the illustrative state above, `"user.active"` is a valid path, but its replacement value should be a boolean. In JavaScript, the string could be stored and cause incorrect behavior later, for example because `"false"` is truthy.

Since we can already obtain the type of the value at a given path using `PathValue`, we should also be able to use that information to check the type of the value we want to write at that path.

For this purpose, we defined another type, `TypedMutation`:

```typescript
type TypedMutation = {
  [P in AppPath]: {
    path: P;
    newValue: PathValue<AppState, P>;
  };
}[AppPath];
```

This type uses a mapped type to associate each valid path in `AppPath` with its corresponding replacement value type. Indexing the resulting mapped type with `[AppPath]` gives us a discriminated union of all the possible types of mutations.

Applying the same idea to our previous example of `State` would produce the following union:

```typescript
type ExampleMutation =
  | { path: "user"; newValue: { name: string; active: boolean } }
  | { path: "user.name"; newValue: string }
  | { path: "user.active"; newValue: boolean };
```

Notice how each path is associated with a specific type of replacement value. This allows TypeScript to check whether the value we're trying to write is of the right type for the path we've specified.

We use `TypedMutation` in the signature of `setState` in our `typedStore` adapter. This allows us to check both the path and its replacement value when supplying a single mutation or an array of mutations.


#### Applying the read and update checks through `typedStore`.

Now that we've defined the types we need to check paths and their associated values, we can use them to define a more restrictive contract for accessing our application's state directly.

That's what we do in the `TypedStore` interface. In addition to the checks we've described so far, this interface requires complete `AppState` values when initializing or resetting the store.

To implement this interface, we wrote a small adapter that delegates all the operations to the original Reffects store. This way, both `typedStore` and the state effect and coeffect handlers continue working with the same store.

The following excerpt from `typed-store.ts` uses the types above. Imports are omitted:

```typescript
export interface TypedStore {
  getState(): AppState;
  getState<P extends AppPath>(path: P): PathValue<AppState, P>;
  setState(mutation: TypedMutation | TypedMutation[]): void;
  initialize(state: AppState): void;
  reset(state: AppState): void;
}

class AppStore implements TypedStore {
  private readonly delegate: Store;

  constructor(delegate: Store) {
    this.delegate = delegate;
  }

  getState(): AppState;
  getState<P extends AppPath>(path: P): PathValue<AppState, P>;
  getState(path?: AppPath): AppState | unknown {
    return path === undefined
      ? (this.delegate.getState() as AppState)
      : this.delegate.getState(path);
  }

  setState(mutation: TypedMutation | TypedMutation[]): void {
    this.delegate.setState(mutation as Mutation | Mutation[]);
  }

  initialize(state: AppState): void {
    this.delegate.initialize(state);
  }

  reset(state: AppState): void {
    this.delegate.reset(state);
  }
}

export const typedStore: TypedStore = new AppStore(store);
```

Let's see some examples of how we can now read and update our application's state using `typedStore`.

When reading state, TypeScript infers the return type depending on whether we supply a path and, if we do, which path we supply:

```typescript
const state = typedStore.getState();
// state: AppState

const submitting = typedStore.getState("shell.auth.submitting");
// submitting: boolean
```

It will also report an error if we try to read from a path that doesn't exist:

```typescript
typedStore.getState("shell.auth.submiting");
// Type error: "shell.auth.submiting" is not a valid path.
```

Similarly, when updating state, TypeScript checks both the paths and the types of their replacement values:

```typescript
typedStore.setState({
  path: "shell.auth.submitting",
  newValue: false,
});

typedStore.setState({
  path: "shell.auth.submitting",
  newValue: "false", // Type error: this path requires a boolean.
});
```

These checks also work when we supply several mutations at once:

```typescript
typedStore.setState([
  { path: "shell.user.name", newValue: "Ada" },
  { path: "shell.auth.submitting", newValue: true },
]);
```

Notice that we've gained more extensive checks when accessing the store directly than when describing state effects and coeffects. While `typedStore` checks both paths and their associated value types, `typedState` currently only checks the paths supplied to `get` and `set`.


## Supplying injected props of the wrong type to subscribed components.


A subscribed component can receive props from three different sources:

- Its parent component (own props).

- Application state, through `mapStateToProps`.

- Values injected directly when subscribing the component (injected props).

In JavaScript, we could supply an injected callback with the wrong signature and only discover the mistake when the component used it. For instance, we could inject a callback that expected an argument into a component that called it without arguments.

The declarations in the previous post already distinguished a component's own props from those selected from state. However, they didn't check whether the injected props matched the types of the props expected by the component. We wanted to extend the declarations to cover this third source of props.

Since we already knew the structure of our application's state, we also wanted `mapStateToProps` to receive `AppState` without having to specify the state type every time we subscribed a component.

To achieve both things, we wrote another adapter, `typedSubscribe`, which fixes the state type to `AppState` and provides several overloads of `subscribe`, including one that lets us specify the types of the injected props.

Unlike fixing the state type to `AppState`, adding type checks for injected props doesn't require any knowledge of our application. We could have added those checks to the package declarations, but we decided to keep both improvements together in our adapter.

### Accounting for each source of props.

To distinguish the three sources of props, we use three generic type parameters:

- `P`: the own props, supplied by the parent component.

- `CP`: the props selected from application state by `mapStateToProps`.

- `IP`: the injected props, supplied when subscribing the component.

The original component receives the combination of these three sets of props (`P & CP & IP`), whereas its subscribed version only requires its parent to supply `P`.

We defined three overloads of `typedSubscribe` to accommodate the different ways we subscribe components:

- Components without own props.

- Components with own props and mapped props.

- Components with own props, mapped props, and explicitly typed injected props.


```typescript
import { subscribe } from "reffects-store";
import type { ComponentType, NamedExoticComponent } from "react";
import type { AppState } from "../app-state.ts";

// 1. Subscription without own props.
export function typedSubscribe<CP extends object>(
  ComponentToSubscribe: ComponentType<CP>,
  mapStateToProps: (state: AppState) => CP,
  injectedProps?: Record<string, unknown>,
): NamedExoticComponent<object>;

// 2. Subscription with own props and untyped injected props.
export function typedSubscribe<P extends object, CP extends object>(
  ComponentToSubscribe: ComponentType<P & CP>,
  mapStateToProps: (state: AppState, props: P) => CP,
  injectedProps?: Record<string, unknown>,
): NamedExoticComponent<P>;

// 3. Subscription with own props and typed injected props.
export function typedSubscribe<
  P extends object,
  CP extends object,
  IP extends object,
>(
  ComponentToSubscribe: ComponentType<P & CP & IP>,
  mapStateToProps: (state: AppState, props: P) => CP,
  injectedProps: IP,
): NamedExoticComponent<P>;

// The implementation signature is shared by the public overloads above and
// is not another public API version.
export function typedSubscribe<P extends object, CP extends object>(
  ComponentToSubscribe: ComponentType<P & CP>,
  mapStateToProps: (state: AppState, props: P) => CP,
  injectedProps?: Record<string, unknown>,
): NamedExoticComponent<P> {
  return subscribe<AppState, P, CP>(
    ComponentToSubscribe,
    mapStateToProps,
    injectedProps,
  );
}
```

Notice that all three overloads fix the state type to `AppState`, but only the third one introduces a generic type parameter for the injected props. The first two still accept injected props as `Record<string, unknown>`.

As with our other adapters, we haven't changed how Reffects works at runtime. All three overloads share the same implementation, which just delegates to the original `subscribe` function.

An example of how we use the third overload in our application is `SubscribedAccountControls`, which connects the account controls in our header. The parent can supply `layout`; the mapper supplies `user`, `submitting`, and `visibility` props; and the subscription injects `onLogout`.

We describe each of these three sets of props with its own type. These excerpts omit imports and the component's rendering code:

```tsx
export type AccountControlsParentProps = { layout?: "menu" | "panel" };

export type AccountControlsStateProps = {
  user?: { name?: string; type?: string };
  submitting?: boolean;
  visibility?: {
    userName?: boolean;
    userType?: boolean;
    logout?: boolean;
  };
};

export type AccountControlsInjectedProps = {
  onLogout: () => void;
};

const SubscribedAccountControls = typedSubscribe<
  AccountControlsParentProps,
  AccountControlsStateProps,
  AccountControlsInjectedProps
>(
  AccountControls,
  function mapStateToProps(state): AccountControlsStateProps {
    return {
      ...selectUser(state),
      submitting: Boolean(selectShellAuth(state).submitting),
      visibility: selectVisibility(state, "appHeader.accountControls"),
    };
  },
  {
    onLogout: () => dispatch({ id: AUTH_EVENTS.logoutRequested }),
  },
);

export default SubscribedAccountControls;
```

The original `AccountControls` component receives all three sets of props. However, the parent component doesn't need to know where the mapped or injected props come from.

The parent imports this subscribed component as `AccountControls` and can render it with just its own props:

```tsx
<AccountControls layout="panel" />
```

By specifying `AccountControlsInjectedProps` as the third type argument of `typedSubscribe`, we let TypeScript check whether the injected props match the contract we've defined. In this example, the `onLogout` callback must be callable without arguments.

If we replaced the injected props in the previous call to `typedSubscribe` with the following ones, TypeScript would report an error because the callback requires a number argument:

```typescript
{
  onLogout: (userId: number) => {
    dispatch({ id: AUTH_EVENTS.logoutRequested, payload: { userId } });
  },
}
```

## Detecting duplicate event registrations.

As our application grew and we added more features, we accidentally registered two different event handlers under the same event ID.

Reffects lets the later registration replace the earlier one, so this kind of mistake can go unnoticed until we dispatch the affected event, possibly in production.

Instead of having to exercise the affected behavior to discover this kind of mistake, we wanted to detect it simply by starting the application.

For this purpose, we decided to keep track of event registrations during bootstrap and make the application fail to start if any event ID had been registered more than once. We also wanted to report all duplicate IDs together, rather than discovering them one at a time.

This way, a simple smoke test that starts the application would be enough to detect these mistakes before going to production.

Unlike the checks we've described so far, these checks don't rely on TypeScript's type system or require any knowledge of our application. We could implement them in JavaScript directly in Reffects. However, since we didn't want to modify Reffects at that point, we decided to add this behavior by decorating its event registration function.

### Decorating event registration.

Since we wanted to report all duplicate event IDs together, we decided not to throw an exception as soon as we detected a duplicate. Instead, we would keep track of the registrations and check for duplicates once all the event handlers had been registered.

We wrote a class, `RegistrationsByEventId`, with the responsibility of keeping track of those registrations and reporting the duplicates.

Our decorator of `registerEventHandler` records each registration before delegating to the original Reffects function. We also took the opportunity to add another check: rejecting blank event IDs.

```typescript
import {
  type CoeffectDescription,
  type Effects,
  type EventHandler,
  registerEventHandler as registerRawEventHandler,
} from "reffects";

import { RegistrationsByEventId } from "./registrations-by-event-id.ts";

let _registrationsByEventId: RegistrationsByEventId;

export function configureRegisterEventHandler(
  registrationsByEventId: RegistrationsByEventId,
): void {
  _registrationsByEventId = registrationsByEventId;
}

export function registerEventHandler<
  TPayload = unknown,
  TEffects extends Effects = Effects,
>(
  eventId: string,
  handler: EventHandler<TPayload, TEffects>,
  coeffectDescriptions?: CoeffectDescription[],
): void {
  if (eventId.trim() === "") {
    throw new Error("Event ID must not be blank.");
  }

  _registrationsByEventId.recordEventIdRegistration(eventId);
  registerRawEventHandler(eventId, handler, coeffectDescriptions);
}
```

Notice that the decorator preserves the contract of the original `registerEventHandler` function. From the point of view of the code registering event handlers, the only thing we need to change is where we import the function from.

The implementation of `RegistrationsByEventId` is quite simple. It keeps a count of the registration attempts for each event ID and allows us to obtain a list of the IDs that have been registered more than once, together with their respective registration counts.

```typescript
export interface DuplicatedEventId {
  eventId: string;
  registrations: number;
}

export class RegistrationsByEventId {
  private readonly registrationsByEventId: Map<string, number>;

  constructor() {
    this.registrationsByEventId = new Map<string, number>();
  }

  recordEventIdRegistration(eventId: string): void {
    const previousRegistrations = this.registrationsByEventId.get(eventId) ?? 0;

    this.registrationsByEventId.set(eventId, previousRegistrations + 1);
  }

  getDuplicatedEventIdRegistrations(): DuplicatedEventId[] {
    const duplicatedEventIds: DuplicatedEventId[] = [
      ...this.registrationsByEventId,
    ]
      .filter(([, registrations]) => registrations > 1)
      .map(([eventId, registrations]) => ({ eventId, registrations }))
      .sort((left, right) => left.eventId.localeCompare(right.eventId));
    return duplicatedEventIds;
  }
}
```

Having separated the responsibility of keeping track of registrations from that of registering event handlers, we can now inspect the registrations whenever we consider appropriate. In our case, we do it during bootstrap, once we've registered all the event handlers.


### Checking all registrations together.

Now that we have a mechanism for keeping track of event registrations, we need to integrate it into our application's bootstrap process.

We do this in three steps:

1. Configure our decorated `registerEventHandler` function with an instance of `RegistrationsByEventId`.

2. Register all the application's event handlers.

3. Check whether there are any duplicate registrations and, if there are, throw an exception containing all the duplicate event IDs.

Only if there are no duplicate registrations do we proceed to initialize the store and dispatch the initial events.

The following excerpt from `bootstrap.ts` shows the registration checks in their context. Imports are omitted:

```typescript
export function bootstrapPage(
  routeName: RouteName,
  routeQuery: Record<string, string> = {},
  registrationsByEventId: RegistrationsByEventId = new RegistrationsByEventId(),
  options: InfrastructureOptions = {},
): void {
  configureRegisterEventHandler(registrationsByEventId);
  registerInfrastructure(options);
  registerEvents(registrationsByEventId);

  typedStore.initialize(createDefaultAppState(routeName, routeQuery));

  dispatch({ id: SHELL_EVENTS.appVersionRequested });

  dispatch({
    id: PageRouting[routeName].requestEvent,
    payload: { page: routeName },
  });
}

function registerEvents(registrationsByEventId: RegistrationsByEventId): void {
  registerShellEvents();
  registerFeatureFlagsEvents();
  registerForecastScreenEvents();
  registerStandardsScreenEvents();
  registerRolesScreenEvents();
  registerUsersScreenEvents();
  registerComparisonScreenEvents();

  assertNoDuplicatedEventIdRegistrations(registrationsByEventId);
}

function assertNoDuplicatedEventIdRegistrations(
  registrationsByEventId: RegistrationsByEventId,
): void {
  const duplicateRegisteredEventIds =
    registrationsByEventId.getDuplicatedEventIdRegistrations();
  if (duplicateRegisteredEventIds.length > 0) {
    throw new DuplicatedEventIdRegistrations(duplicateRegisteredEventIds);
  }
}

class DuplicatedEventIdRegistrations extends Error {
  constructor(duplicateRegisteredEventIds: DuplicatedEventId[]) {
    const duplicatedEventIds = duplicateRegisteredEventIds.map(
      ({ eventId }) => eventId,
    );

    super(
      `The following event ids are being registered more than once: ${duplicatedEventIds.join(", ")}`,
    );

    this.name = "DuplicatedEventIdRegistrations";
  }
}
```

By doing the check at this point, we can detect all the duplicate registrations made through our decorator before the application starts processing its initial events.

For instance, if we accidentally registered handlers for two event IDs more than once, we'd get an error message like this one:

```text
DuplicatedEventIdRegistrations: The following event ids are being registered more than once: logoutRequested, usersLoaded
```

The nice thing about this is that we no longer need to dispatch either of those events to discover the mistakes. A smoke test that checks that the application starts successfully is enough to detect them before going to production.

Of course, these checks only work if we register our event handlers using our decorated version of `registerEventHandler`. To prevent ourselves (or our coding agents) from bypassing these checks, we have an architectural rule that prevents production code outside the decorator from importing `registerEventHandler` directly from Reffects, as we explained in a [previous post]({% post_url 2026-11-17-evolving-our-architectural-guardrails %}).

We have similar architectural rules that prevent production code from bypassing the three typed adapters we've described in this post.

By combining these checks with architectural rules, we make the validation an enforced practice rather than a convention that developers (or coding agents) need to remember to follow.

Since the event registration checks aren't specific to our application and don't rely on TypeScript's type system, we could contribute them to Reffects in a future PR. We'd have to decide whether to reject duplicate registrations immediately or collect them and check them later, as we're doing now.

## Conclusions.

We've managed to add several capabilities to Reffects without having to modify the framework itself. By writing a few application adapters, we've been able to make better use of TypeScript's type system to detect mistakes that could previously go unnoticed until we ran the affected code, possibly in production.

These adapters allow us to:

- Check the paths used when reading and updating state.

- Infer the types of the values returned by direct store reads.

- Check the types of replacement values in direct store updates.

- Check injected props when we explicitly specify their type when subscribing a component.

One of the main benefits of these additional checks is how much they shorten our feedback cycles. In fact, as we've seen in the video, we don't even need to compile the application explicitly to discover some of these mistakes. The IDE can detect them as we're writing the code.

Most of these capabilities require knowledge of our application's state structure, which is why we've introduced them through application adapters rather than through the Reffects package declarations. However, others, such as the checks for injected props, could be introduced generically in the package declarations.

Our typed adapters still have some limitations, particularly when typing the values used in state effects and coeffects. Nevertheless, they allow us to detect several kinds of mistakes earlier.

In the case of duplicate event registrations, we've achieved something similar without relying on TypeScript's type system. By decorating Reffects' event registration function, we've moved the detection of duplicate registrations to bootstrap, so a simple smoke test that starts the application is enough to reveal these mistakes.

What's also interesting is how we can complement these mechanisms with architectural rules that prevent us (or our coding agents) from bypassing them. This allows us to rely on automated checks rather than on our ability to remain vigilant while writing or reviewing code.

All in all, with relatively little additional code, we've managed to make some mistakes more difficult to introduce and others much cheaper to discover, while continuing to use the original Reffects implementation.

## Acknowledgements.

Thanks to [Mike van Schoonderwalt](https://www.pexels.com/@mike-van-schoonderwalt-1884800/) for his great photo.

## Notes.

<a name="nota1"></a> [1] As we saw in the previous post, the original Reffects store API also supports paths expressed as arrays of string and numeric segments, which allow us, for instance, to address individual elements of an array. Our typed adapters restrict the paths we can use to the dotted strings generated by `Paths<TState>`.

<a name="nota2"></a> [2] The path checks in `set` benefit from TypeScript's [excess property checks](https://www.typescriptlang.org/docs/handbook/2/objects.html#excess-property-checks) when we pass object literals directly. If we pass a previously declared object, some additional properties corresponding to invalid paths may go undetected.

<a name="nota3"></a> [3] The type assertion is erased during compilation and doesn't introduce any runtime validation. We continue using the package's builders and registered handlers.


<a name="nota4"></a> [4] The implementations of `Paths` and `PathValue` aren't intended to support every possible state structure. For instance, optional intermediate objects and certain union types can result in paths generated by `Paths` for which `PathValue` resolves to `never`.

