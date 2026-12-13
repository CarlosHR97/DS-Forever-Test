# DS Forever fork guidance

## Scope of changes

- Keep each diff focused on the requested change. Leave unrelated files,
  formatting, and comments alone. Add comments only when they explain something
  necessary to understand the change.
- `AGENTS.md` and `.opencode/` are maintained in this fork. Exclude them
  when preparing contributions to the upstream repository.

## Project conventions

- Edit shared Android companion code in `companion/app/src/main/`. The `dsforever`
  Gradle module copies that source at build time; fix the source rather than the
  generated copy.
- Preserve app and game data when testing on the AYN Thor. If Android rejects an
  update because the APK is signed with a different key, report the signing
  conflict rather than uninstalling the app or clearing its data.
- Report which checks were run: compilation, automated tests, and hardware
  verification. For changes to second-screen behavior or controller input, state
  whether the affected behavior was checked on the actual device.

## Using the installed skills

- For Android build and test verification, use the repository's Gradle wrapper.
  The launcher uses `:app:assembleModernDebug` and `:app:testModernDebugUnitTest`;
  the companion uses `:dsforever:testDebugUnitTest`. The skills' showcase apps
  and benchmarks belong to their upstream repository.
- DS Forever Desktop uses C# 10 and .NET Framework 4.8 (`net48`). Its forms are
  built in code. Use APIs supported by `net48` and follow the build and console
  test workflow in [the Desktop README](desktop/README.md#build).
- When profiling the Thor over USB, check the target with `adb devices -l` and
  select its serial when multiple devices are connected. Keep local traces in
  `.temp/` after confirming Git ignores that directory.

## Skill suggestions

- If the task reveals a recurring workflow or substantial manual work that the
  available skills do not cover, briefly explain what a new skill would improve.
  Link to a specific skill when its source and fit have been verified. Suggest a
  repository-local skill when the workflow is specific to DS Forever.
- Mention the suggestion at a natural pause or in the final response. Wait for
  the user's approval before adding or installing a skill.
