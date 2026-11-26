# Local validation — 2026-11-26

Built with authentic Apple FxPlug SDK 4.3.6 and the selected macOS Command Line Tools. arm64 and x86_64 slices were produced; runtime tests ran only on this Apple Silicon Mac. Ad-hoc code signatures passed deep/strict verification.

## Automated checks

- Seven CPU-core test groups passed, including temporal/row correction, cut rejection, alpha/HDR, invalid inputs and strength-zero behavior. UBSan passed. ASan could not initialize in the local environment, so no ASan claim is made.
- `scripts/test_adapter.sh` compiles against the actual SDK. Host API doubles provide parameters and timing; image data passes through real IOSurface and Core Image objects. Constant-exposure temporal correction matched expected RGB exactly, preserved alpha 0.5, and rendered a scaled output. Error return lifetime, boundary scheduling and the single-frame Strength-zero path passed.
- Universal service and wrapper signatures, bundle metadata, package payload and nonrelocatable package components inspected.

## Final Cut Pro runtime

A separate `build/Clear Flicker Validation.fcpbundle` contains only generated test media. The user's existing library/media were not used as render fixtures. Clear Flicker was registered from `/Applications/Clear Flicker/Clear Flicker.app`, with the authored template in the user's Motion Templates directory. Eight published controls appeared and the viewer rendered the selected clip.

Exported a 960×270, 30 fps, 2-second H.264 movie twice. Both contain 60 distinct frames, confirming a moving output rather than a frozen frame. No Clear Flicker error log was observed during the final successful preview/export checks.

The input is a deliberately unusual side-by-side fixture: the left half flickers and the right half has already been corrected by the standalone core. Default settings largely reject the inconsistent spatial exposure changes. Motion Sensitivity 2 and Scene Cut Threshold 0.99 allowed correction:

| Variant | Interior-frame mean grayscale brightness CV |
| --- | ---: |
| Input | 0.1016432 |
| Default settings export | 0.1016125 |
| Adjusted settings export | 0.0309931 |

Metrics decode each video to 96×27 grayscale, average each frame, omit five frames at each end, then divide the population standard deviation by the mean. This is a synthetic regression observation, not a perceptual quality score or comparison with Flicker Free. Raising these controls can also admit actual scene cuts/motion.

## Faults found and corrected before packaging

The first incomplete Motion template crashed the host during thumbnail discovery. That template and its package were withdrawn to `build/quarantine`. The authored document was completed with the standard factory/node scaffold, remapped object IDs and media metadata. The host then loaded the effect. No single scaffold change is claimed as the independently isolated root cause.

An inner autorelease pool invalidated an NSError before the SDK serialized its reply. Removing that pool fixed the lifetime; the adapter test now retains and reads a returned error after the call. Finally, FCP requested scaled destination images, so the adapter was changed to analyze full source frames and map corrected pixels through the host's pixel transforms into the requested output tile. Tests cover scaled output.

The final successful export followed these fixes. Prior development crash reports remain in macOS DiagnosticReports. This validation is limited; it is not a stability guarantee across all media/host configurations.

## Not yet validated

4K/1080p performance, Intel runtime, HDR/wide-gamut end-to-end color accuracy, proxy workflows, trimmed/retimed/reversed clips, concurrent high-memory rendering, Motion editing, and full macOS Installer execution. The package is an unsigned local-development installer containing ad-hoc-signed code, without Developer ID notarization.
