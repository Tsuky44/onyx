import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show InputDecorator;

import '../services/tizen_host.dart';

/// Ouvre une saisie hors de Flutter, et rend le texte à sa fermeture.
typedef TizenKeyboardOpener = void Function({
  required String value,
  required String type,
  required String label,
  required bool multiline,
  required void Function(String value, bool submitted) onClose,
});

/// La saisie de texte sur un téléviseur Samsung : son clavier ne s'ouvre pas
/// sur le champ invisible de Flutter Web, la page en montre donc un vrai
/// (`web/tizen_keyboard.js`). Le champ de l'app ne prend jamais le focus.
abstract final class TizenTextEntry {
  @visibleForTesting
  static TizenKeyboardOpener? debugOpener;

  static bool get isAvailable => debugOpener != null || TizenHost.hasKeyboard;

  /// Ouvre la saisie du champ construit sous [field]. Faux hors Tizen, ou s'il
  /// n'y a rien à écrire : à l'appelant d'ouvrir le clavier comme d'ordinaire.
  static bool open(BuildContext field, {required VoidCallback onClosed}) {
    if (!isAvailable) return false;

    EditableTextState? editable;
    String? label;
    void visit(Element element) {
      if (editable != null) return;
      final widget = element.widget;
      if (widget is InputDecorator) {
        label = widget.decoration.labelText ?? widget.decoration.hintText;
      }
      if (element is StatefulElement && element.state is EditableTextState) {
        editable = element.state as EditableTextState;
        return;
      }
      element.visitChildren(visit);
    }

    field.visitChildElements(visit);
    final target = editable;
    if (target == null || target.widget.readOnly) return false;

    (debugOpener ?? TizenHost.openKeyboard)(
      value: target.textEditingValue.text,
      type: _inputType(target.widget),
      label: label ?? '',
      multiline: target.widget.maxLines != 1,
      onClose: (value, submitted) {
        onClosed();
        if (target.mounted) _write(target, value, submitted);
      },
    );
    return true;
  }

  /// Comme le clavier l'aurait fait : formateurs et `onChanged`, puis la
  /// validation si « Terminé » a fermé la saisie.
  static void _write(EditableTextState target, String value, bool submitted) {
    if (value != target.textEditingValue.text) {
      target.userUpdateTextEditingValue(
        TextEditingValue(
          text: value,
          selection: TextSelection.collapsed(offset: value.length),
        ),
        null,
      );
    }
    if (!submitted) return;
    final text = target.textEditingValue.text;
    final onSubmitted = target.widget.onSubmitted;
    target.widget.onEditingComplete?.call();
    onSubmitted?.call(text);
  }

  static String _inputType(EditableText field) {
    if (field.obscureText) return 'password';
    final type = field.keyboardType;
    if (type == TextInputType.url) return 'url';
    if (type == TextInputType.emailAddress) return 'email';
    // `tel` plutôt que `number`, qui effacerait une valeur qu'il ne lit pas.
    if (type.index == TextInputType.number.index) return 'tel';
    return 'text';
  }
}
