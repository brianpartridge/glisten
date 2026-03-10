# SwiftUI MVVM Architecture

This document describes how to build SwiftUI based screens within the codebase. It uses an MVVM (model-view-viewmodel) architecture that leverages SwiftUI’s built in binding and observability using the `Observable` framework. The patterns vary slightly from Apple’s examples in an effort to improve testability and debuggability, but there is no additional infrastructure and no additional dependencies required outside of SwiftUI itself (well…one small test helper, and one small helper view).

The pattern is outlined as a series of rules below. These rules are also implemented as linters to help guide you during development. Generally, you don’t need to memorize these rules — they’re there to answer questions if you have them. The architectural patterns should be easy to learn, and reasonably obvious.

This architecture aims to minimize boilerplate and infrastructure, instead using linters to guide people towards the right usage of the existing tools and patterns. This is in contrast to something like TCA which is compiler-enforced (not linter-enforced) but which also requires a lot of boilerplate and departure from SwiftUI’s standard usage.

<aside>
📱

## The View

The view is just a standard SwiftUI view. The one thing we add is our state definition as a nested struct:

```swift
struct MainView: View {
    struct ViewState: Equatable, Sendable {
        var count: Int = 0
        
        let title = "The Main View"
    }

    @State var viewModel: MainViewModel

    var body: some View { 
       // Use viewModel.state in here to populate the view.
       …
    }
}
```

<aside>
📏

### Rules for the view definition

- It must include a nested struct named `ViewState`. It should always be named `ViewState`.
- The visibility of `ViewState` must match the visibility of the view (`internal` usually).
- It must have a property named `viewModel`. It should be defined like so:

```swift
@State private(set) var viewModel: MainViewModel
```

- The view model type must have the same prefix as the view (`Main` in our example), and the suffix should be `ViewModel`.
- The view body should read `viewModel.state` to get the data it needs.

- The view may use bindings to the state, like `text: $viewModel.state.username`
</aside>

## The View State

The view state, or just "state” contains all of the data backing the view. Throughout this document, the term “view state” refers to the nested ViewState struct inside the view.
The word “model” is reserved for domain or backend models and should not be used to refer to ViewState.

<aside>
📏

### Rules for the view state

- It must be a value type. It will usually be a `struct`, although it could also be an `enum`.
- *All* data should be in the view state, even if it’s constant (a `let`). Strings and other static values should be in the view state, and not buried within the view itself. Large lazy-loaded collections are an exception discussed elsewhere.
- There should not be a separate `Strings` or `Constants` enum. Put those values into the view state instead.
- All data within the view state should be primitives (strings, numbers, data, etc), or structs/enums containing nested primitives. What belongs in the view state:
    - ✅ IDs, strings, numbers, simple enums
    - ✅ lightweight structs
    - ❌ closures, services, formatters, images, database objects
    - ❌ reference-type domain models unless proven safe
- The view state must conform to `Equatable`. This is largely for testability.
- The view state must conform to `Sendable`. As a general rule, state should be sendable (not just in the UI), and enforcing `Sendable` conformance helps avoid accidentally putting “heavy” non-primitive objects in the state.

- The state should not be marked as `@Observable`, and no fields within the state should be marked as `@Observable`. It’s not necessary and creates noise/bloat.
</aside>

## The ViewModel

The ViewModel contains the business logic that populates the state. It’s very similar to the presenter in our existing UIKit-based MVP architecture.

```swift
@MainActor @Observable
final class MainViewModel {
    var state = MainView.ViewState()

    func incrementTapped() {
        state.count += 1
    }
}
```

<aside>
📏

### Rules for the view model

- If the view has a snapshot test, and the view model is sufficiently complex that the snapshot test needs a fake, then use the `FooViewModel` (protocol) and `RealFooViewModel` (class) naming convention. If not, then no protocol is likely required.
- The view model must be marked as `@MainActor`. All UI code executes on the main actor.

- The view model must be marked as `@Observable`. This allows SwiftUI bindings to work.
- Do not conform to `ObservableObject`. This is the old way of doing things.
- The view model must have a `state` property. It should be defined like:

```swift
var state = MainView.ViewState()
// or if no bindings are used:
private(set) var state = MainView.ViewState()
```

- The visibility of `state` should match that of the view model. Usually `internal`.
- The `state` field should not be marked as `@Published`. This is the old way of doing things.

- The first parameter of the view model’s `init` should always be `state`. A default value for the parameter should be specified if at all possible, and callers should generally use that default (not specify a parameter). Snapshot tests may specify a model to mock out a specific case. Convenience initializers may also be added as extensions on the view model to allow converting from specific domain models into the view model’s state type.
- All properties other than `state` should be marked as `private`. If you need to test the state of things, then check values within `state`.

- For screens that contain a large collection (one that would go in a `LazyVStack` or `LazyHStack`), the property containing that collection to be directly on the view model, and be non-`private`. This allows for performance sparse collections, while still allowing the state to be `Equatable`.
- Any “actions” that the view needs to send to the view model are defined as methods. For example, the view would invoke `viewModel.incrementTapped()` in our example above.
- Action methods cannot return a value. Any data that needs to make it back to the view should do so via the `state`.
- Action methods can be marked as `async`. This can be valuable for testing, or for use in things like the [refreshable](https://developer.apple.com/documentation/swiftui/view/refreshable(action:)) modifier. Async methods can be invoked within the view using `Task { viewModel.asyncMethod() }` if needed.
- Action methods cannot be marked as `throws`. Any error states should be communicated through the `state`.
- Action methods may contain parameters, like `func searchQueryChanged(query: String)`
- Action methods should have the same visibility (usually `internal`) as the view model itself.
- Any non-action methods must be marked as `private`. There are no restrictions on private method signatures. Unlike actions, they can throw or return values.
- View models may contain two types of non-action, non-private methods: view factories and view model factories. These must start with `make` and must return either a view model or view. These can be used to create child views and view models.
</aside>

## ViewModel → View Data Flow

The view model communicates with the view by simply updating its own `state` property. The view is observing this property, and so any changes to that model will immediately (and automatically) trigger a view refresh. This is straightforward, and covers 98% of cases.

The other 2% are “transient updates”. Things like shaking an invalid text field, performing one-time animation, or showing a toast. These are covered in the Transient State Changes section.

## View → ViewModel Data Flow

The view also needs to communicate “actions” taken by the customer back to the view model. This includes things like tapping of buttons, views appearing, or anything else that happens in the view and which the view model might want to know about.

Actions are modeled as methods on the view model, and the view calls these methods directly. These methods can be `async`, but should not throw or return a value. Instead, they should update the state, which will trigger a view update.

### Action Method Naming

The names of action methods should reflect what the customer did, not what should happen as a result. Some guidelines:

- Use the format “<affected control><verb>”, like `settingsButtonTapped()` or `searchQueryChanged(…)`.
- Avoid “did” prefixes, like `didTapSettingsButton`. This format doesn’t work consistently, or can get awkward. It’s also repetitive and harder to read.
- Avoid prescriptive names about what *should* happen, like `openSettings()` or `updateSearchResults(…)`. The business logic is an implementation detail of the view model and shouldn’t leak into the API.
- For actions that are not triggered by direct customer action, try to use the same spirit of naming if possible, like `viewAppeared()`.
- For pull-to-refresh, use `refreshData() async`. This is a slight exception that is much easier to read than something like `vstackPulledToRefresh() async`.

<aside>
✅

### Good Naming Examples

- `settingsButtonTapped()`
- `searchQueryChanged(…)`
- `viewAppeared()`
- `scrolledToTop()`
- `refreshData() async` (special case)
</aside>

<aside>
❌

### Bad Naming Examples

- `didTapSettingsButton()`
- `tappedSettingsButton()`
- `openSettings()`
- `updateSearchResults(…)`
- `vstackPulledToRefresh() async`
</aside>

# Components vs. “Screens”

This document defines how to architect complex SwiftUI views that are generally used for screens or partial screens. For highly reusable “component views” (buttons, graphs, etc) a view model should not be used. The view should take any configuration directly as initialization parameters.

For those coming from UIKit, the same views that required a `UIViewController`, also require a `ViewModel`.

# View Model Life Cycle and Relationships

We’re using SwiftUI’s [`@State` property wrapper](https://developer.apple.com/documentation/swiftui/state) to “magically” retain/reuse our view model even as its containing `View` gets regularly recreated. Using the `@State` wrapper is effectively the only modern way to hook into SwiftUI’s management of a view’s life cycle. Roughly, you can think of a `@State` variable as being created/initialized when a view is first added to the view hierarchy, and being deinitialized/freed when the view is removed from the hierarchy. Those view add/remove events are part of [SwiftUI’s internal calculation logic](https://medium.com/@karthikpala/understanding-state-in-swiftui-how-it-works-under-the-hood-bc686e0f6c03), and we don’t have access to them directly (they are not exactly the same as [onAppear](https://developer.apple.com/documentation/swiftui/view/onappear(perform:)) and [onDisappear](https://developer.apple.com/documentation/swiftui/view/ondisappear(perform:))).

So, we can use `@State` to match the view’s life cycle, but unfortunately, `@State`'s implementation also has a significant, and non-obvious sharp edge: you can’t read the current value without first creating the view, and to create the view you must assign the state property a (possibly ignored) new value. This means that a naive approach ends up creating a new view model every time the view is recreated.

For example, an obvious way to set up our view model/view relationship would be to pass the view model into the view’s initializer:

```swift
struct MainView: View {
   @State private(set) var viewModel: MainViewModel
   init(viewModel: MainViewModel) {
       self.viewModel = viewModel
   }
}
```

And indeed, this is the recommended way that views are defined using this architecture. For the cases that are normally complicated we offer helpers to make them simple, as discussed below.

The most common case to be aware of (and avoid) is creating the view model directly within a view as shown below, as this will create a new `MainViewModel` every time the view changes. They’re *supposed* to have different life cycles (that’s the whole point of `@State`):

```jsx
// In your view
var body: View {
   // ❌ Don't do this. You recreate the view model unnecessarily.
   MainView(viewModel: MainViewModel())
}
```

Additionally, we often want to pass dependencies into `MainViewModel(…)`, and the view shouldn’t need to know about those dependencies.

Below are the prescribed patterns which let us manage our view model life cycles correctly.

## Child View Models

For cases where a single screen is too complex, you can break it into smaller pieces easily using child view models. In this scenario the parent view model directly “owns” the child view models:

```swift
@MainActor @Observable
final class ParentViewModel {
    let headerViewModel: HeaderViewModel
    let footerViewModel: FooterViewModel
    
    // Inject the header/footer view models into the init, or construct
    // them in the init as appropriate.
    init(…) { … }
}
```

In the view, you can safely access these properties and not worry about the view models being recreated each time:

```swift
struct ParentView: View {
   …
   var body: some View {
      HeaderView(viewModel: viewModel.headerViewModel)
      …
      FooterView(viewModel: viewModel.footerViewModel)
   }
}
```

With this method the child view models have the same life cycle as the parent view model, and won’t be recreated every time the child views are recreated.

Additionally, this makes communication between the child and parent straightforward, in both directions, for both state updates and actions.

### Read Child Model Values From Parent

If the parent view needs to read the state from a child view (model), it can do so directly in its view:

```swift
struct ParentView: View {
    var body: some View {
       Text(
           "Tap the \(viewModel.footerViewModel.state.buttonTitle) button to continue"
       )
    }
}
```

If needed, the parent can subscribe to events on the child view model as well.

### Call Child Actions From Parent

Similarly, the parent view can directly call methods on the child view model:

```swift
struct ParentView: View {
    var body: some View {
       Button("Advance") {
           viewModel.footerViewModel.advanceButtonTapped()
       }
    }
}
```

### Read Parent Model Values From Child

To share a parent model with the child view, add that value into the view directly as an additional parameter:

```swift
struct HeaderView: View {
    @State var viewModel: HeaderViewModel

    let title: String
    …
}
```

In the parent view:

```swift
struct MainView: View {
    var body: some View {
       HeaderView(
           viewModel: viewModel.headerViewModel.
           title: viewModel.state.title,
       )
    }
}
```

If the child also needs to update this parent value then `@Binding` can be used with the property, but the need for this should be rare.

### Call Parent Actions From Child

If a child wants to call a parent action, then the parent can pass or assign that action to a closures on the child view models:

```swift
// The child view model
@MainActor @Observable
final class FooterViewModel {
    var advanceAction: (() -> Void)?
}
```

```swift
@MainActor @Observable
final class ParentViewModel {
    init(…) {
        self.footerViewModel = FooterViewModel(…)
        // Use `unowned self` to avoid a retain cycle.
        self.footerViewModel.advanceAction = { [unowned self] in
	          self.validateAndSubmit()
	      }
    }

    private func validateAndSubmit() { … }
}
```

## Sheets and Transient Modals

A sheet view is similar to a child view, except that the view model will come and go with the presence of the sheet. We can directly tie the visibility of the sheet to the life cycle of the view model to provide additional convenience, and a single source of truth.

```swift
@MainActor @Observable
final class MainViewModel {
    let sheetViewModel: SheetViewModel?
    …
    func detailsButtonTapped() {
        // The sheet is shown as long as `sheetViewModel` is non-nil
        sheetViewModel = DetailsSheetViewModel(
	          …,
            dismiss: dismissSheet,
        )

        // Or even better, invert control:
        // sheetViewModel = sheetViewModelFactory(dismiss: dismissSheet)
    }
    
    private func dismissSheet() {
        sheetViewModel = nil
    }
}
```

Then, bind this to a `.sheet` modifier in the view:

```swift
var body: some View {
    VStack { … }
    .sheet(item: $viewModel.sheetViewModel) { sheetViewModel in
        DetailsSheet(viewModel: sheetViewModel)
    }
}
```

Inside of the `DetailsSheet` view, call `viewModel.dismiss()` (where `viewModel` is a `DetailsSheetViewModel`) to dismiss the sheet.

<aside>
❕

In order for the `.sheet` binding to work, `DetailsSheetViewModel` must conform to `Identifiable`:

```swift
final class DetailsSheetViewModel: Identifiable {
    let id = UUID()
    …
}
```

</aside>

# Testing

One of the most important parts of any architecture is its testability, and the described architecture is aimed at making testing easy and reliable, for the view model in particular.

## State Unit Tests: Rarely Needed

The state is fully declarative, and shouldn’t have any logic that needs testing. If it does have some convenience extensions (like `var fullName: String { firstName + " " + lastName }`), these can be easily tested using standard unit testing techniques.

## View Unit Tests: Impossible

With SwiftUI, the view is also largely declarative and shouldn’t require unit testing. Additionally, SwiftUI makes it difficult to evaluate the resolved output, thus making unit testing impractical for its value in this case. For example, there is no easy programmatic way to determine how many rows were actually rendered in a `VStack`. We won’t worry about unit testing the view.

Although tooling like [ViewInspector](https://github.com/nalexn/ViewInspector) does exist, it’s a heavy dependency that requires constant maintenance to keep up with Apple’s changing view ecosystem. Even as of now, there are many [unsupported](https://github.com/nalexn/ViewInspector/blob/0.10.4/readiness.md) pieces which would make testing error prone and complicated. It also introduces significant risk to our testing suite if the framework ever stopped being maintained.

## View Snapshot Tests

We don't do this yet. Maybe some day.

## View Model Unit Tests: Very Common

That, then leaves the view model, and this is where we’ll focus our testing efforts. The asynchronous updates to the state can be easy to miss, and lead to flaky tests. Having a single state object (vs. independent fields on the view model, as Apple prescribes) means that we can create a stream of state updates, and read from that stream at our own pace, without missing anything. We’ll do this using a provided `.test { … }` method:

```swift
extension MyViewModel: TestableViewModel {}

// In the tests

func test() {
    let viewModel = MyViewModel()

    try await viewModel.test { stream in
       …
       // This call will wait for an update to the state.
       // If the state has already updated, then this will return,
       // and pop, that most recent update.
       let state = try await stream.awaitState()
       // Verify the state is correct
       …
    }
}
```

Here’s a more complete example:

```swift
extension MyViewModel: TestableViewModel {}

// In the tests

func test() {
    let viewModel = MyViewModel()

    try await viewModel.test { stream in
        // Verify the initial state
        let initialState = try await stream.awaitState()
        #expect(initialModel.count == 0)

        // The simple case: synchronously update state and
        // then verify that the state reflects that change.
        viewModel.increment()

        let state1 = try await stream.awaitState()
        #expect(state1.count == 1)

        // The async case: the view model does some fully
        // async/await-compatible work and we can cleanly wait
        // for it to finish.
        // Relatively rare today, but will become more common.

        await viewModel.asyncIncrement()

        let state2 = try await stream.awaitState()
        #expect(state2.count == 2)

        // The fire-and-forget case: the view model does async
        // work, but doesn't necessarily know when it's done.
        // This is common for things like client sync where
        // there's no completion -- we just wait for data updates.
        //
        // This is the case that is commonly flaky without our state stream.

        viewModel.asyncNonBlockingIncrement()

        let state3 = try await stream.awaitState()
        #expect(state3.count == 3)
    }
}
```

# Transient State Changes

Some views will need to show transient, fire-and-forget updates, like a [toast notification](https://open-ui.org/components/toast.research/), shaking a text field, or making a button wiggle for attention. These types of changes are awkward to represent in the state object, so for these cases we have a separate mechanism: Events. This mechanism is discussed more below.

# FAQ

### Why not go directly with what Apple recommends?

There are largely two reasons not to go with Apple’s direct recommendations. The biggest one is that Apple doesn’t have a direct architecture recommendation. Their example apps effectively use singletons that don’t scale in a real application.

The one place we do concretely differ from the Apple examples is that we create a single `State` struct within the view model, rather than having many fields on the view model directly. This improves clarity (we clearly separate the shared state from other properties and methods on the view model), and importantly, enables async-friendly, flake free, testing.

### Do I need a protocol for my view model?

Maybe, but in many cases it’s not required. You might need the `Real` / `Fake` / Protocol trio if:

- You have a reusable screen that has multiple business logic implementations. For example, a `MoneyEntryScreenView` might have a `BitcoinMoneyEntryScreenViewModel` and `FiatMoneyEntryScreenViewModel`, both of which conform to a `MoneyEntryScreenViewModel` protocol. This is relatively rare though.
- You have a snapshot test and the view model for the view has dependencies or behavior that are tough to mock out and/or tailor for your snapshot test. This also should be relatively rare. In most cases a snapshot test can use the real view model initialized with model values you want to show in the snapshot.

### When should I use withObservationTracking?

In short, you shouldn’t. With the `Observation` framework that we’re using (iOS 17+), it’s almost never required to manually use `withObservationTracking`; any changes within a `View` will be tracked automatically. You *may* need it if you’re trying to track changes to a `@State` property from outside of a view, but that’s a rare case.

### Is this a “one way data flow”?

Many architectures are based around the idea that data only flows one way. Generally that flow is “views send actions to the business logic” and “business logic sends state updates to the view”. Importantly, what’s not happening in a one way data flow is that one side “asks” for something and gets a response (calls a method and gets data back), and the view doesn’t mutate its own state.

This architecture is *mostly* one-way, although there are some pragmatic exceptions that improve its usability (such as allowing the state to be read-write to allow using bindings). For all intents and purposes, it should be thought of, and used, as if it is a one-way data flow.

### Should I use @Environment?

This document doesn’t impose strong opinions about how or when to use SwiftUI’s `@Environment`, other than as it relates to MVVM architecture. In that context, avoid using `@Environment` to inject dependencies into view models, either directly or indirectly. Standard dependency injection should be employed, with values passed down through initializers, and using factories where appropriate.

This document has no opinions about `@Environment` generally, such as for passing around themes, colors, image managers (specifically those used within the view, not the view model), etc.

### How does this relate to navigation?

This document explicitly does not cover navigation. As of February 2026, our navigation is still rooted in `UIViewController` and by extension `UIHostingController` for SwiftUI. That will eventually be updated to support SwiftUI natively, at which point the new proposal/guidelines will be linked here.

In general, this architecture allows for injecting a “navigator” of some sort into our view models, which gives us a strong basis for future designs.

In order to support that theoretical future, **don’t use `@Environment(\.dismiss)`.** Instead, have a `dismiss` method or block on the view model which handles the dismiss explicitly.

### Why the name “ViewState” and not “State” or “Model” for the data backing the view?

The data object that backs the view is tightly coupled to the view itself. A natural name for this would be a nested object named `State`, like:

```swift
struct MyView: View {
    // ❌ Use "ViewState", not "State"
    struct State { … }
}
```

The problem is that there is also the `@State` property wrapper that we use in the view from SwiftUI itself, and these names conflict. We can do `@SwiftUI.State`, but this isn’t obvious, and it would be common to get hung up on the confusing compiler warning.

Alternatively, we could do a top-level `struct MyViewState` type, but this less-clearly declares the tight coupling between the view and its state/model. This is the state specifically for this view type, and should be represented as such. This also has the small disadvantage of muddying the top-level autocomplete namespace.

Finally, we could go with `MyView.Model`, but the term “model” is already overloaded and confusing, as there is the “view model”, and “model” in the MVVM sense, which refers to the domain data (like what’s in your app’s database). Neither of these are what we’re representing here, so reusing the term is confusing.

### Why the name “ViewModel” and not “Presenter”

The use of SwiftUI’s `@State` bindings means that we’re moving away from an MVP (presenter based) architecture to an MVVM (view model based) architecture. The primary difference is that we’re using `@State` bindings instead of the presenter having a direct reference to the view/view controller. The use of “ViewModel” accurately reflects the change in architectures from our UIKit-based code.

### Why isn’t it MyView.ViewModel, like with MyView.State?

We could nest the view model definition within the view definition, like we do with the state. Unlike the state, however, the view model will commonly have a `Real` / `Fake` / Protocol trio (where the protocol would be the nested part), which means you’ll have something like `final class RealMainViewModel: MainView.ViewModel`. It works, but it’s incongruous and doesn’t mesh well with our standard naming guidelines.

Additionally, the state is tightly coupled to the view. The view interacts directly with the state, and the state is modified to meet the requirements of the view. The view model, on the other hand, has logic which is opaque to the view, and which should be replaceable (say with a fake, or another version for a different feature). This makes its interface (protocol) coupled to the view, but not the view model implementation itself.

### Why are actions modeled as methods and not an enum like in other MVVM implementations?

Other MVVM architectures, like [TCA](https://github.com/pointfreeco/swift-composable-architecture), have a single `Action` enum, with a case for each possible action. We’ve chosen, instead, to make each action a method on the view model for a few reasons:

- First and foremost, a method can be made `async`. This enables us to use things like SwiftUI’s [refreshable](https://developer.apple.com/documentation/swiftui/view/refreshable(action:)), [task](https://developer.apple.com/documentation/SwiftUI/View/task(priority:_:)), and other APIs (including ones we build). Async actions also make testing cleaner, as we can cleanly wait for them to complete.
- We’re not using the pure “reducer” pattern (where we’d need an enum to reduce). This is what TCA is based around, and ultimately we’ve decided it’s too cumbersome compared to solutions closer to what Apple recommends for SwiftUI MVVM.
- Using methods means we don’t need a “router” function for the enum, avoiding some boilerplate.
- One advantage of the enum is that it enforces a one-way data model, since there’s no return value from sending an enum action. We can, however, enforce this via linters (action methods cannot return values) to the same effect, with less boilerplate.

We do model the `Event` (ViewModel → View) as an enum, but this path is different in a few subtle ways:

- There is no real need for `async` events (like “shake the text field”). They are, by definition, fire and forget.
- We want to avoid the ViewModel knowing about the View type (this is core to MVVM). The `Event` enum lets us keep them decoupled.

- Events are needed sparingly, whereas actions are essential to every screen and should be easy to use. Most ViewModel → View communication is done via the view state.
