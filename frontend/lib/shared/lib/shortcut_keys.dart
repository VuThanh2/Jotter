import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Keyboard shortcuts that respect the platform and the browser.
///
/// On the web the browser sees every key first: Ctrl/⌘+N, T and W never reach
/// the page, and the rest only skip the browser's own action when the app
/// handles them (Flutter then calls `preventDefault`).
abstract final class ShortcutKeys {
  static bool get _apple => switch (defaultTargetPlatform) {
    TargetPlatform.macOS || TargetPlatform.iOS => true,
    _ => false,
  };

  /// ⌘ on Apple platforms, Ctrl elsewhere. Only one of the two is bound, so
  /// Ctrl+K and friends keep their text-editing meaning in macOS text fields.
  static SingleActivator primary(
    LogicalKeyboardKey key, {
    bool includeRepeats = true,
  }) => SingleActivator(
    key,
    control: !_apple,
    meta: _apple,
    includeRepeats: includeRepeats,
  );

  /// Label of the primary modifier for hints.
  static String get primaryLabel => _apple ? '⌘' : 'Ctrl';

  /// Ctrl/⌘+N opens a browser window instead, so the web uses Alt+N. Holding
  /// the keys down must not create a note per key repeat.
  static List<SingleActivator> get newNote => [
    const SingleActivator(
      LogicalKeyboardKey.keyN,
      alt: true,
      includeRepeats: false,
    ),
    if (!kIsWeb) primary(LogicalKeyboardKey.keyN, includeRepeats: false),
  ];

  static String get newNoteLabel => kIsWeb ? 'Alt+N' : '$primaryLabel+N';

  /// A [HardwareKeyboard] handler: notes save themselves, so Ctrl/⌘+S must
  /// never open the browser's "Save page as" dialog, even while focus is
  /// somewhere no page binds it (a menu, a dialog, or nothing at all). Page
  /// shortcuts still receive the key; this only marks it handled.
  static bool guardBrowserKeys(KeyEvent event) {
    if (!kIsWeb || event is KeyUpEvent) return false;
    if (event.logicalKey != LogicalKeyboardKey.keyS) return false;
    final keyboard = HardwareKeyboard.instance;
    return (_apple ? keyboard.isMetaPressed : keyboard.isControlPressed) &&
        !keyboard.isAltPressed;
  }
}
