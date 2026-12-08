/// How much of the screen session replay hides on the device. Set per project
/// on the dashboard (Project settings, Session replay); an app can set a floor
/// with [ReplayConfig.minMasking]. The stricter of the two is used.
///
/// At every level, text fields, passwords and anything inside a `VSMask` are
/// hidden, and anything inside a `VSUnmask` is shown.
enum ReplayMasking {
  /// Text and charts are shown.
  relaxed,

  /// Text is shown unless it contains a digit (amounts, balances, account
  /// numbers, dates, phone numbers, in any script). Charts are hidden.
  balanced,

  /// All text and all custom-painted areas (charts) are hidden. The default.
  strict;

  /// The level sent by the server, or null for a missing or unknown value.
  static ReplayMasking? tryParse(Object? value) {
    for (final level in values) {
      if (level.name == value) return level;
    }
    return null;
  }

  /// The stricter of this level and [other].
  ReplayMasking atLeast(ReplayMasking other) =>
      index >= other.index ? this : other;
}
