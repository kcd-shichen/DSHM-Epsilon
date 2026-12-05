// What an imported pack archive may hold, and the shape of the pictures a
// page accepts for a cover. Shared by the theme, pet and companion libraries;
// nothing here touches the network, preferences or a widget tree.

/// An archive file as handed to the installer.
const packArchiveBytes = 50 * 1024 * 1024;

/// An archive once expanded on disk.
const packExpandedBytes = 256 * 1024 * 1024;

/// A cover or preview: square, at most this side and this many bytes.
const packPreviewSide = 512;
const packPreviewPixels = packPreviewSide * packPreviewSide;
const packPreviewBytes = 2 * 1024 * 1024;

/// A short, printable, non-blank string of at most [cap] runes: what pack
/// metadata (names, versions, licenses) may carry.
bool packText(Object? value, int cap) =>
    value is String &&
    value.trim().isNotEmpty &&
    value.runes.length <= cap &&
    !value.runes.any((r) => r < 32 || r >= 0xd800 && r <= 0xdfff);

/// Licenses a pack may declare (the shown set, not legal advice).
const packLicenses = {
  'CC0-1.0', 'CC-BY-4.0', 'CC-BY-SA-4.0', 'MIT', 'Apache-2.0',
  'BSD-2-Clause', 'BSD-3-Clause', 'LicenseRef-Author-Permission',
};

/// A lowercase SHA-256, as the manifests spell it.
bool packHash(Object? value) => value is String && RegExp(r'^[a-f0-9]{64}$').hasMatch(value);
