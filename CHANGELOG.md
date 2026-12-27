# Changelog

All notable changes to Ohbee Preview are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.1.2] - 2026-12-27

### Fixed

- Kept a second decode slot available so one stalled image read no longer blocks
  the next selected image.
- Allowed Move to Trash after metadata-only changes such as Finder tags while
  still rejecting edited or replaced files.
- Allowed Reveal in Finder whenever the displayed path still exists.
- Estimated decoded size from the actual channel count for grayscale and opaque
  16-bit RGB TIFF and PNG images, so valid large images are no longer rejected.
- Accepted HEIC image sequences and displayed their first image.

## [1.1.1] - 2026-12-26

### Fixed

- Cancelled obsolete image, GIF, thumbnail, and folder work during navigation.
- Kept animated frames tied to the active image and shared thumbnail decodes
  active while a visible row still needs them.
- Cleared stale thumbnails when reopening folders and preferred the exact
  selected path when hard links share a file identity.
- Revalidated the displayed file version before Finder actions and rejected
  same-size replacements with the original modification time.
- Released inactive viewer models and closed superseded display measurements.
- Ran the native integration suites with both Xcode and Command Line Tools.

### Performance

- Reduced peak memory during large-folder discovery and removed full-list
  lookups from keyboard navigation in the thumbnail sidebar.

### Security

- Limited image decoding to supported local formats and strengthened image
  dimension and decoded-size checks.
- Documented the Apple system updates that address ImageIO vulnerabilities.

## [1.1.0] - 2026-08-03

### Added

- Added a complete native command surface including standard Command-O, stable
  privacy-safe accessibility identifiers, explicit viewer/sidebar focus, and a
  keyboard-reachable folder-access dismissal.
- Added concise VoiceOver image/position, selection, loading, error, empty-state,
  folder-authorization, Trash, and Finder-action semantics with duplicate
  announcement suppression.
- Added Reduce Motion-aware thumbnail synchronization and local-only accessibility
  focus, suppression, and branch diagnostics.
- Added deterministic shortcut-collision, identifier-stability, focus-intent,
  selected-state, safe-confirmation, and Reduced Motion regression checks.
- Added native Reveal in Finder and confirmed Move to Trash commands with
  immutable target identity, deterministic next/previous/empty reconciliation,
  accessible errors, and privacy-safe local diagnostics.
- Added targeted thumbnail eviction and GIF playback suspension around Trash.
- Added bounded, cancellable animated GIF playback using ImageIO with safe delay
  normalization, finite/infinite loop handling, lifecycle pause/restart, and
  generation-safe frame publication.
- Added an independent eight-frame / 64 MiB decoded frame store, concurrency-one
  frame scheduler, selected-GIF resource guards, and local GIF diagnostics.
- Added a collapsible, resizable thumbnail sidebar with persisted visibility.
- Added progressive ImageIO thumbnails, keyboard selection, selected-item
  highlighting, and automatic scroll synchronization.
- Added a dedicated bounded thumbnail scheduler, byte-cost cache, cancellation,
  stale-result rejection, memory-pressure handling, and local diagnostics.

### Fixed

- Added overflow-safe static-image resource validation and a stable failure for
  dimensions above 32,768 pixels or estimated decoded cost above 512 MiB.
- Released selected-image, folder authorization, navigation, rotation, and
  obsolete task state when the viewer window closes.
- Restored the native File > Open command that had been displaced by the custom
  File command group, and made command enablement consistent in empty states.
- Ensured closing the sidebar, cancelling Trash, dismissing an error, completing
  Trash, and warm Finder open restore a predictable focus target without reacting
  to GIF frames or thumbnail publication.
- Prevented a confirmation opened for image A from ever deleting image B after
  rapid navigation, warm open, or overlapping action cleanup.
- Preserved zoom, pan, rotation, centering, and document geometry while animated
  frames replace one another in the existing AppKit viewport.
- Isolated frame task/cache identity by playback session and URL so obsolete GIF
  work cannot publish into or cancel a newer selection.
- Ensured thumbnail cancellation remains attached to the bounded scheduler task
  instead of allowing detached ImageIO work to outlive its request.
- Released row-owned thumbnail images when rows leave the visible working set so
  the bounded cache remains the sole retained thumbnail store.

### Changed

- Finalized a measurement-driven large-folder policy without introducing a
  database, persistent index, disk cache, or eager thumbnail generation.
- Improved native keyboard, VoiceOver-ready semantics, semantic appearance,
  Reduced Motion behavior, and privacy-safe local diagnostics.

### Performance

- Added deterministic optimized benchmarks for 100, 1,000, 10,000, and 100,000
  mixed directory entries with isolated-process RSS measurement.
- On the documented Apple M1 / 16 GB / internal SSD environment, complete
  discovery measured approximately 154 ms at 1,000 entries, 823 ms at 10,000,
  and 7.63 seconds at 100,000; selected-image decoding remains independent.
- Confirmed a 100,000-entry thumbnail model requests only the 20-item visible
  working set, with three peak decodes and bounded cache cost.

### Security

- Preserved App Sandbox with user-selected read/write access only, balanced
  same-session security scopes, no bookmark persistence, no network behavior,
  and no source mutation outside confirmed Trash operations.

## [1.0.2] - 2026-07-31

### Fixed

- Fixed replacement images sometimes aligning to the leading edge after
  Previous or Next navigation.
- Ensured Fit-to-Window centering remains valid after SwiftUI and AppKit layout
  updates.

## [1.0.1] - 2026-07-31

### Changed

- Improved application icon readability in Finder and Open With menus.
- Added purpose-designed bee artwork for small macOS display sizes.

### Fixed

- Fixed the application icon appearing as an indistinct multicolor shape at
  16×16 and 32×32 sizes.

## [1.0.0] - 2026-07-31

**Release name:** Version 1.0.0

**Status:** Stable MVP

The first stable Ohbee Preview baseline: a native, sandboxed macOS image viewer
for opening an image from Finder, browsing its folder, and inspecting images
with keyboard, trackpad, and native window controls.

### Added

- Finder cold- and warm-open URL handling, including Open With.
- Static display for JPEG, PNG, HEIC, HEIF, GIF, and TIFF images.
- Direct-child sibling discovery with natural filename sorting.
- Non-wrapping Previous and Next navigation with boundary-aware controls.
- Contextual, same-session folder authorization fallback.
- Fit to Window, Actual Size, bounded zoom, pinch, scrolling, and pointer panning.
- Non-destructive, per-image session rotation.
- Native macOS fullscreen and keyboard-accessible image commands.
- Loading, unsupported-file, missing-file, permission, unreadable, and decode-failure states.
- Finder Open With registration and user-invoked default-viewer guidance.
- Privacy-preserving local logging and signpost instrumentation.

### Changed

- Folder-access guidance appears only after the selected image is displayed and
  automatic sibling discovery cannot proceed.
- Image navigation resets zoom and pan to Fit while retaining bounded,
  session-only rotation state for previously viewed images.
- ImageIO now decodes directly from the authorized file URL.

### Fixed

- Replacement images no longer inherit stale document or clip-view origins and
  remain centered after navigation, rotation, resize, and fullscreen changes.
- Late decode and viewport commits cannot replace a newer navigation target.
- Cold-launch URL buffering now honors the latest supported open request.
- Cancelling folder authorization no longer causes automatic repeat prompts.
- Representative sibling access probes close file handles on every path.

### Performance

- Folder enumeration, natural sorting, file access, and image decoding run away
  from the main actor.
- Removed the unnecessary full compressed-file `Data` allocation before decode.
- Suppressed equivalent viewport-scale publications to reduce SwiftUI invalidation.
- Kept geometry calculations deterministic and lightweight.

### Security

- App Sandbox remains enabled with user-selected read/write access only.
- Folder authorization is held in memory for the current application session.
- No security-scoped bookmarks or persistent filesystem authority are stored.
- No analytics, telemetry, cloud service, or third-party dependency is included.
- Release diagnostics do not log full paths, filenames, image contents, EXIF,
  user identifiers, or personally identifiable information.

### Testing

- Added deterministic navigation, sorting, cancellation, and stale-result tests.
- Added image-loading and source-file integrity integration coverage.
- Added pure viewport geometry coverage for fit, actual size, zoom, rotation,
  pan bounds, and resize.
- Added native AppKit viewport regression coverage for image replacement and
  centering across different sizes and aspect ratios.
- Added Launch Services document-declaration checks and Debug/Release signing gates.
- Completed manual Finder, sandbox authorization, fullscreen, viewport, and
  default-handler smoke checks.

### Documentation

- Added public build, testing, architecture, privacy, sandbox, shortcut, and
  default-viewer documentation.
- Reconciled the Milestone 1 and Milestone 2 completion and engineering gates.
