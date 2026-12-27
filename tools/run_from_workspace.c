// Moves a test bundle that Xcode runs to the repository's root. Bazel makes `#filePath` relative to that
// root, and `bazel test` runs in a copy of it, but Xcode starts tests in another directory, where a test
// that finds the repository's files through `#filePath` (SOURCE_READING_TESTS in scripts/modules.py)
// finds none.
//
// C, because Swift runs no code as an image loads, and a test's own setup would be repeated in every
// suite that reads the sources. The generated Xcode schemes set the variable (rules_xcodeproj);
// `bazel test` doesn't, so this does nothing there.

#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

__attribute__((constructor)) static void run_from_workspace(void) {
    const char *workspace = getenv("BUILD_WORKSPACE_DIRECTORY");
    if (workspace != NULL && chdir(workspace) != 0) {
        perror("tools/run_from_workspace.c: chdir to BUILD_WORKSPACE_DIRECTORY");
    }
}
