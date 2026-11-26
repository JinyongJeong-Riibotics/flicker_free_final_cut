# REA findings — 2026-11-26

Scope: identify the installed Flicker Free artifact, host-facing bundle contract,
architectures, dependencies and installation shape to guide an independent
implementation. No original binary or installation was modified.

## Observed through REA

- Installed application: `/Applications/Digital Anarchy/Flicker Free 3.1.1/Flicker Free FxPlug.app`.
- Wrapper executable SHA-256: `a399fd6188985f872d4d5c9c4cbea58024123ce1109b49f2169e3a6ff5e248eb`.
- Plug-in executable SHA-256: `1f34c40e84927120c290d5f1403ab987b1bdd79d5dd11cc78eaf4c0e69b073cb`.
- Plug-in plist declares version 3.1.1, `XPC!` package type, FxPlug PlugInKit
  attributes, `FxPrincipal`, a filter class and static registration.
  Evidence: `ev_c244648964ed78715f98153a8310fbb648e9fc2f6946be16263affe6722798e1`.
- Wrapper includes x86_64 and arm64 slices.
  Evidence: `ev_439c24e28f202f6e5269bc85a4e4473d003cee5409d056db441d7fb3274c3045`.
- Plug-in includes x86_64 and arm64 slices. Dependencies include FxPlug,
  CoreMedia, Accelerate, OpenCL, Metal, Cocoa and other system libraries.
  Dependency presence does not establish which rendering path ran.
  Evidence: `ev_71797c60a78f0bdda289633c58a1f4728a660729b3e42257bd21376d15e52cde`.

The complete three-record evidence bundle is in `rea-evidence.json`. Native
sessions were closed after export. These are static shipped-artifact observations,
not runtime or pixel-equivalence observations.

## Separately observed with local tools

- Motion template exists at `/Library/Application Support/Final Cut Pro/Templates.localized/Effects.localized/Digital Anarchy/Flicker Free/Flicker Free.moef`.
- `pkgutil --files com.digitalanarchy.FlickerFreeFxPlug3tmpl` lists that template
  and two thumbnail files. Another receipt is `com.digitalanarchy.FlickerFreeFxPlug3`.
- The template links its filter by UUID and publishes parameter channels.
  Only structural interoperability fields informed the newly authored template.
- Only Command Line Tools were selected, with no FxPlug development SDK or
  installed Motion found in the inspected standard application/developer paths.

## Inferences/design choices

An independently identified app containing a `.pluginkit` extension plus an
independently authored `.moef` template can follow the same installation shape.
This is corroborated by Apple's public FxPlug documentation. Clear Flicker uses
new bundle identifiers and UUIDs. Its CPU estimator is an original design;
neither the estimator nor the parameter scales came from decompilation.

## Remaining unknowns

REA session diagnostics reported Ghidra not configured, Hopper executable absent,
and IDA not configured. No deep provider was installed during the task. Therefore
the original algorithm, motion-compensation behavior, presets and rendering
implementation remain unknown. No watermark/license logic was investigated.

Subsequently the user supplied official SDK 4.3.6. The independent adapter compiled, registered, rendered in FCP and exported synthetic test footage. See `validation.md`. Retiming, comprehensive color behavior, Motion editing, full Installer execution and distribution signing/notarization remain unverified.
There is no claim of equivalent output to Flicker Free.

## Checklist

| Question | Status |
| --- | --- |
| Identify installed target and bundle contract | Answered, static evidence |
| Identify installation layout | Answered, local template and receipts |
| Implement independent temporal correction | Implemented, synthetic tests pass |
| Recover/verify original algorithm | Unresolved, no deep provider or oracle |
| Build and render an FxPlug in FCP | Compiled with SDK 4.3.6; FCP preview and synthetic export passed |
| Provide a working installer | Local .pkg produced and payload checked; Installer execution not tested |
