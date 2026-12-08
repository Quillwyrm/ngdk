# Project vision

Make native 2D game and tool development in Odin more convenient through a small, opinionated framework powered by SDL3.

SDL already provides much of the underlying capability we need. The recurring friction is in turning those facilities into comfortable game development primitives and consistent application code. This project supplies those missing conventions and operations.

Recover the useful parts of Newt’s development experience while working directly in Odin, with ordinary data, explicit ownership and access to native SDL resources.

The guiding principles are:

- **Own useful semantics.** Establish coherent drawing, coordinate, input, resource and failure conventions that repeatedly benefit the applications we build.
- **Remove repeated mechanical work.** An operation earns its place by adding useful functionality, removing recurring boilerplate or completing a workflow the framework owns.
- **Keep SDL accessible.** Ordinary development should be convenient through the framework, with native resources available for direct SDL use.
- **Leave game architecture to the application.** The application controls its main loop, simulation and game data.
- **Keep the implementation understandable.** State, costs, mutation and lifetimes should remain clear enough to reason about and maintain.

Organize the core multimedia functionality cohesively. Introduce separate packages where their independence provides concrete value.

Develop the framework through deliberate design exploration and use in actual games and tools. Repeated friction should guide what it owns next.
