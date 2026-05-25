# Changelog

## 1.0.0 - 2026-05-25

### Added
- macOS app bundle and DMG release workflow.
- Three clear conversion modes: `texture_to_png`, `png_to_raw_pair`, and `png_to_compressed_pair`.
- Default Chinese language, light theme, and Desktop output directory.
- Release-mode user data location under `~/Library/Application Support/TomoKoreMod/`.
- GitHub-ready documentation and repository ignore rules.
- Library thumbnails preserve image aspect ratio with neutral light/dark backgrounds.

### Changed
- Removed legacy conversion mode naming from the user-facing workflow.
- Moved release runtime data out of the source tree.
- Kept the SwiftUI frontend compatible with macOS 13 and later.
- Enlarged the app logo in the sidebar, page headers, and Settings app section.

### Fixed
- Settings persistence for language, theme, output directory, and advanced options.
- Library behavior now queues selected items in Converter instead of converting directly.
- Hardcoded local developer paths were removed from source and release packaging.
- Release app startup was hardened for manually packaged SwiftPM apps.
- Development launcher no longer falls back to the Python UI after SwiftUI has already loaded a window.
