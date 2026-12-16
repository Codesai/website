---
layout: post
title: "Using Reffects from TypeScript"
date: 2026-12-14 06:30:00.000000000 +01:00
type: post
published: true
categories:
  - TypeScript
  - JavaScript
  - Effects and Coeffects
  - React
  - Reffects
author: Manuel Rivero
linkedin: https://www.linkedin.com/in/manuel-rivero-54411271/
written_in: english
small_image: small-typing-reffects.jpg
---

## Introduction.

In a [previous post]({% post_url 2026-10-05-cleaning-up-ai-slop-with-ai %}), we mentioned that we had written local type declarations to use [Reffects](https://github.com/trovit/reffects)<a href="#nota1"><sup>[1]</sup></a> from TypeScript in our current client project.

`reffects`, `reffects-store`, and `reffects-batteries` are written in JavaScript and don't include TypeScript declarations. 

We started while porting Reffects' TODO example and its tests to TypeScript which gave us a small application in which to use 
a minimal set of declarations before bringing in the first screen of the client's application.

Then, we went on generating more type declarations as we needed them while moving the application's frontend to TypeScript with coding agents

## Typing the Reffects event bus.

We added three declaration files under `src/types`, one for each package:

- [`reffects.d.ts`](https://gist.github.com/trikitrok/fa8e9521c74d2f2fa2c2017c40fd5010#file-reffects-d-ts) describes events, handlers, effects, and coeffects.
- [`reffects-store.d.ts`](https://gist.github.com/trikitrok/fa8e9521c74d2f2fa2c2017c40fd5010#file-reffects-store-d-ts) describes the store and React subscriptions.
- [`reffects-batteries.d.ts`](https://gist.github.com/trikitrok/fa8e9521c74d2f2fa2c2017c40fd5010#file-reffects-batteries-d-ts) describes the built-in HTTP, cookie, global value, and query parameter helpers.

Each file uses `declare module` with the corresponding package name. For example, the declarations for the event bus live inside `declare module "reffects"`.

We put the declaration files under src/types, where TypeScript can find them when type-checking either the application or its tests. These files supply type information only. Runtime imports still resolve to the installed JavaScript packages, through Vite in our project.

### Typing event handlers.

A Reffects event handler receives a coeffects map containing the resolved input values it needs, and the event payload as a separate argument. It returns an effects map describing the effects to be performed. When we register the handler, we declare the coeffects it needs and associate it with an event ID.
 
We created several types to describe its inputs and outputs:

| Type | What it describes |
| --- | --- |
| `EventDescription` | A string event ID or an object with an `id` and an optional `payload`. |
| `CoeffectDescription` | A string coeffect ID or an object with an `id` and optional configuration in `data`. |
| `Coeffects` | The resolved inputs passed to a handler, keyed by name with `unknown` values. |
| `Effects` | The handler's returned map from effect IDs to effect data. |

A handler can return an empty effect map when there are no effects to run.

We used generics to let each event handler declare its payload and return type (simplified here):

```typescript
type NoPayload = void;

type EventHandler<TPayload = unknown, TEffects = Effects> =
  [TPayload] extends [NoPayload]
    ? (coeffects: Coeffects) => TEffects
    : (coeffects: Coeffects, payload: TPayload) => TEffects;
```

This lets a handler with `NoPayload` take only the coeffects argument. A handler that needs a payload takes both arguments.

For example:

```typescript
type RefreshHandler = EventHandler<NoPayload>;
// (coeffects: Coeffects) => Effects

type RenameHandler = EventHandler<{ name: string }>;
// (coeffects: Coeffects, payload: { name: string }) => Effects
```

The brackets around `TPayload` and `NoPayload` make the conditional check the payload type as a whole. A payload such as `SomePayload | undefined` keeps the two-argument signature, with that union as the second argument's type.

`registerEventHandler` takes the event ID, the handler, and an optional list of coeffect descriptions.

### Typing effects and coeffects handlers.

We used generics to describe the configuration a coeffect handler receives and the record it returns for injection:

```typescript
type CoeffectHandler<
  TData = unknown,
  TResult extends Record<string, unknown> = Record<string, unknown>,
> = (data?: TData) => TResult;
```

`TData` describes the optional configuration. `TResult` describes the returned record and must satisfy the `Record<string, unknown>` constraint.

For example, our feature flags coeffect receives the names of the requested flags and returns their values under the `features` key:

```typescript
type FeatureNames = string | readonly string[];
type FeatureFlagsCoeffectResult = {
  features: Record<string, unknown>;
};

type FeatureFlagsHandler = CoeffectHandler<
  FeatureNames,
  FeatureFlagsCoeffectResult
>;
// (data?: FeatureNames) => FeatureFlagsCoeffectResult
```

We supply those types when registering the handler:

```typescript
registerCoeffectHandler<FeatureNames, FeatureFlagsCoeffectResult>(
  FEATURE_COEFFECT_ID,
  feature,
);
```

The `feature` function reads the requested flags from the store and returns the record for injection into an event handler that requests this coeffect.

The list of coeffects supplied during event handler registration doesn't determine the type of the resolved inputs inside the handler. Those values still need to be typed or narrowed where we consume them.

An effect handler has one type parameter describing the data it consumes:

```typescript
type EffectHandler<TData = unknown> =
  (effectData: TData) => void;
```

For example, our browser effect for replacing the current path consumes a string:

```typescript
type ReplacePathHandler = EffectHandler<string>;
// (effectData: string) => void

registerEffectHandler<string>(
  BROWSER_EFFECTS.replacePath,
  replacePathEffectHandler,
);

function replacePathEffectHandler(path: string): void {
  browserClient.replacePath(path);
}
```

The declared return type is `void` because the handler performs the effect, and its return value is not used.

### Typing event dispatch.

We also declared the functions that dispatch events: `dispatch` runs one event synchronously, `dispatchMany` runs events in order, and `dispatchLater` schedules an event using `milliseconds`. Their counterparts under `effects` build descriptions that a handler can return for the bus to execute. `coeffect(id, data?)` builds a coeffect description.

These generics apply to individual handler signatures. Event IDs are still strings. Registering a handler for an ID doesn't teach TypeScript which payload must accompany that ID in a later call to `dispatch`.

## Typing the store API.

Reffects Store exports `store`, the mutable state container, and `state`, which contains builders for descriptions of state reads and updates. Event handlers can use these builders without accessing the store directly.

We described the store with an interface:

```typescript
interface Store {
  getState(path?: readonly (string | number)[] | string): unknown;
  setState(mutations: Mutation | Mutation[]): void;
  initialize(initialState?: Record<string, unknown>): void;
  reset(newState: Record<string, unknown>): void;
}

const store: Store;
```

### Reading state.

`getState` accepts an optional path. A path can be a dotted string or a read-only array containing strings and numbers:<a href="#nota2"><sup>[2]</sup></a>

```typescript
store.getState();
store.getState("user.name");
store.getState(["user", "name"]);
store.getState(["items", 0, "name"]);
// Each call returns unknown.
```

Omitting the path lets us read the whole state. Numeric path segments let us address array elements.

The return type is `unknown` because this interface doesn't describe the application's state structure. Callers must narrow or otherwise type the returned value before using it:

```typescript
const name = store.getState("user.name");
// name: unknown

if (typeof name === "string") {
  console.log(name.toUpperCase());
}
```

### Writing state.

We described a state mutation separately:

```typescript
interface Mutation {
  path: readonly (string | number)[] | string;
  newValue?: unknown;
}
```

`path` uses the same formats as `getState`. `newValue` is optional and accepts any value. This declaration describes the mutation's shape, but doesn't check whether the value matches the state at that path.

`setState` accepts either one mutation or an array of mutations:

```typescript
store.setState({
  path: "user.name",
  newValue: "Ada",
});

store.setState([
  { path: ["user", "name"], newValue: "Ada" },
  { path: ["user", "active"], newValue: true },
]);
```

### Initializing the store and registering its handlers.

`initialize` and `reset` accept state records:

```typescript
initialize(initialState?: Record<string, unknown>): void;
reset(newState: Record<string, unknown>): void;
```

`Record<string, unknown>` describes an object with string keys whose values aren't specified by this declaration. The initial state is optional for `initialize`; `reset` requires a state record.

The package also exposes a function for registering the state handlers:

```typescript
function registerStateBatteries(store?: Store): void;
```

It registers the read, set, and merge handlers together. Its optional parameter accepts any object satisfying the `Store` interface.

Finally, we declared the exported state builders as `unknown`:

```typescript
const state: unknown;
```

These package declarations leave the state builders untyped. We'll describe the application adapters for them in a future post.

### Typing subscriptions.

Reffects Store's `subscribe` connects application state to React components. Its declaration distinguishes the application's state, the component's own props, and the props selected from state:

```typescript
function subscribe<
  TState extends object,
  P extends object,
  CP extends object,
>(
  ComponentToSubscribe: ComponentType<P & CP>,
  mapStateToProps: (state: TState, props: P) => CP,
  injectedProps?: Record<string, unknown>,
): NamedExoticComponent<P>;
```

`TState` describes the state received by the mapping function. `P` describes the props supplied by the component's caller, and `CP` describes those selected from state.

The original component receives `P & CP`, combining both sets of props. The subscribed component only requires callers to supply `P`.

For example:

```tsx
type State = {
  user: { name: string };
};

type OwnProps = { greeting: string };
type SelectedProps = { name: string };

function Greeting({ greeting, name }: OwnProps & SelectedProps) {
  return <p>{greeting}, {name}</p>;
}

const SubscribedGreeting = subscribe<State, OwnProps, SelectedProps>(
  Greeting,
  (state) => ({ name: state.user.name }),
);
// SubscribedGreeting: NamedExoticComponent<OwnProps>
```

A caller supplies `greeting`; the subscription supplies `name`:

```tsx
<SubscribedGreeting greeting="Hello" />
```

The view receives ordinary props and doesn't need to know about Reffects or the application's state structure. The optional third argument, `injectedProps`, accepts an additional record of props.

## Typing reffects-batteries.

`reffects-batteries` provides built-in effects and coeffects for HTTP requests, cookies, globals, and query parameters. We described their builders and the dependencies required to register their handlers.

### HTTP effects.

HTTP effects reuse `EventDescription` for callbacks. We added `EventArguments` for a read-only tuple containing a string event ID followed by any number of additional arguments. `RequiredHttpEvent` accepts an event description or that non-empty tuple. `HttpEvent` also accepts `[]` for an unused callback.

For example, a success callback can be described as:

```typescript
successEvent: ["rolesLoaded", hotelId]
```

The HTTP battery puts its callback arguments first in the dispatched payload array, followed by `hotelId`.

| Builder | Options exposed by the declaration |
| --- | --- |
| `http.get` | A URL and a required `successEvent`, plus optional `errorEvent` and `config`. |
| `http.post` | A URL and optional `body`, `config`, `successEvent`, `errorEvent`, and `alwaysEvent`. |
| `http.put`, `http.patch`, `http.delete` | The shared `HttpMutationOptions` shape: a URL and optional `body`, `successEvent`, and `errorEvent`. |

Each builder returns a record with its particular effect key, such as `"http.post"`. That lets an event handler combine it with other effect descriptions using object spread.

Request bodies, configuration, and the values in those effect records remain `unknown`. `registerHttpBatteries` requires an `HttpBatteryClient`, which describes the client's methods and callbacks. Response data starts as `unknown`; these declarations don't validate HTTP responses.

### Cookie effects and coeffects.

`CookieClient` describes the required `get`, `set`, and `remove` methods on the injected client.

`cookies.get(key)` builds a read coeffect whose description is typed as `unknown`. `cookies.set(cookie)` returns a `"cookie.set"` effect with an `unknown` value. `cookies.remove` returns a `"cookie.remove"` effect with a required key and optional path and domain.

### Globals coeffect.

`globals.get` accepts a path string, an array of strings, or a record mapping aliases to either format. It returns `unknown` in our declarations.

The global battery accepts an optional object when registering its handler.

### Query parameters coeffect.

`queryParams.get` accepts an array of parameter names and returns `unknown` in our declarations.

Query-parameter registration requires a `QueryParamsLocationHost` with a `location.search` string.

The infrastructure setup registers these batteries and supplies the clients and other dependencies described by these interfaces.

For our application, we also wrote custom coeffects for reading feature flags and the current local month, and custom effects for browser operations, toast notifications, and Google Identity integration. These cover additional inputs and side effects that our application needs.

## Conclusions.

Writing these definitions let us use Reffects from TypeScript without changing the JavaScript packages. We could declare handler payloads and return types, describe store operations, and distinguish a component's own props from those supplied by a subscription.

Some interactions with Reffects aren't fully typed. For instance, dispatch doesn't relate an event ID to its payload type, and coeffect descriptions don't determine the types of the inputs received by a handler. Store reads return `unknown`, and state updates aren't fully checked against the state type.

All in all, most of these typing limitations haven't been a problem for us so far, and the definitions were enough to let us continue moving the frontend to TypeScript. Later, we added application adapters that address some of the limitations related to reading and updating application state. We'll describe those adapters in a future post.

## Acknowledgements.

Thanks to [Cristi Neagu](https://www.pexels.com/@cristi-neagu-2149061692/) for his great photo.

## Notes.

<a name="nota1"></a> [1] Reffects is a small synchronous event bus implementing the [Effects as Data pattern](https://www.youtube.com/watch?v=6EdXaWfoslc).

In short, the pattern works as follows: when we dispatch an event, Reffects resolves the inputs declared by its handler, which we call *coeffects*. It then calls the handler with those inputs and the event's payload. The handler returns descriptions of the *effects* to perform, and Reffects executes them using the corresponding effect handlers.

This separation makes event handlers pure functions which lets us test its behavior by passing inputs and checking its return value.

We talk about it more in [another post](https://codesai.com/posts/2026/10/a-flash-from-the-past) in which we described why we developed Reffects.

<a name="nota2"></a> [2] The examples in the store API section, including subscriptions, use an illustrative state structure rather than our application's actual state.
