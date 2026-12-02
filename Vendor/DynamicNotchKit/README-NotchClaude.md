# DynamicNotchKit (bundled)

A copy of [DynamicNotchKit](https://github.com/MrKai77/DynamicNotchKit) 1.1.0 by Kai Azim, MIT licence (see LICENSE in this folder).

Bundled so Notch Claude builds with only the Xcode Command Line Tools. Two changes:

- `Utility/EnvironmentValues+Extensions.swift`: the `@Entry` macro is written out as plain `EnvironmentKey`s.
- `Views/NotchShape.swift`: the `#Preview` block is removed.

Both macros need the full Xcode app to build. Nothing else is changed.
