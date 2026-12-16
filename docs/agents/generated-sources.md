# Swift sources generated at build time

Generate a Swift source at build time (overloads for each arity, tables from a data file): the
generator is a Bazel executable that writes the source to standard output, or, given output
names, gets their paths before a `--`. List it in `GENERATED_SOURCES` under the module, the test
target or `MigraineTrackerTestSupport`
(`{"<Module>": [("<Name>", "//tools/<generator>", [<input labels>], [])]}`), create an empty
`Generated/<Name>.swift` in the target's directory, then `just modules` and `just sources`.
Bazel compiles the generator's output. The copy under `Generated/` stands in for it where the
generator can't run (`APPLE_ONLY_GENERATED_SOURCES`, below); `just sources` rewrites it, and
`<Name>_test` fails while it differs from what the generator writes. Commit the copy, and run
`just sources` after a change to the generator or its inputs.
`check()` refuses a copy that doesn't exist, and a speed-reliant, iOS or firmware target.

A generator that runs on a Mac alone (a macOS-only binary, such as a vendor's code generator) also
goes in `APPLE_ONLY_GENERATED_SOURCES`, by name. Bazel then compiles its output on Apple OSes and
the checked-in copies elsewhere, and the generator and `<Name>_test` are incompatible off a Mac,
so Linux skips them and `just sources` refreshes those copies only on a Mac. `check()` refuses a
name there that `GENERATED_SOURCES` doesn't list, since no copies would stand in for it.
