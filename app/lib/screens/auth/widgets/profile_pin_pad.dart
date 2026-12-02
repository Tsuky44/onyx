import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import '../../../tv/nav/tv_focusable.dart';

/// Longueur du code d'un profil : ce qu'une télécommande tape sans clavier.
const kProfilePinLength = 4;

/// Le pavé du code d'un profil : quatre points qui se remplissent, puis dix
/// chiffres et « effacer ». Un pavé plutôt qu'un champ : il se tape au doigt,
/// à la souris et à la télécommande, sans clavier à l'écran qui piège le focus
/// d'un téléviseur. [onComplete] reçoit les quatre chiffres.
class ProfilePinPad extends StatefulWidget {
  const ProfilePinPad({
    super.key,
    required this.onComplete,
    this.error,
    this.busy = false,
  });

  final ValueChanged<String> onComplete;

  /// Ce qui n'a pas marché au dernier essai ; le pavé se vide quand il change.
  final String? error;
  final bool busy;

  @override
  State<ProfilePinPad> createState() => _ProfilePinPadState();
}

class _ProfilePinPadState extends State<ProfilePinPad> {
  String _digits = '';

  @override
  void didUpdateWidget(ProfilePinPad old) {
    super.didUpdateWidget(old);
    if (widget.error != null && widget.error != old.error) _digits = '';
  }

  void _press(String digit) {
    if (widget.busy || _digits.length >= kProfilePinLength) return;
    setState(() => _digits += digit);
    if (_digits.length == kProfilePinLength) widget.onComplete(_digits);
  }

  void _erase() {
    if (widget.busy || _digits.isEmpty) return;
    setState(() => _digits = _digits.substring(0, _digits.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    final error = widget.error;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          label:
              tr('{0} chiffres sur {1}', [_digits.length, kProfilePinLength]),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < kProfilePinLength; i++)
                Container(
                  width: 14,
                  height: 14,
                  margin: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i < _digits.length
                        ? AppColors.textPrimary
                        : Colors.transparent,
                    border:
                        Border.all(color: AppColors.textSecondary, width: 1.5),
                  ),
                ),
            ],
          ),
        ),
        SizedBox(
          height: 36,
          child: Center(
            child: widget.busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : error == null
                    ? null
                    : Text(error,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: AppColors.error)),
          ),
        ),
        for (final row in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
        ])
          _KeyRow(children: [
            for (final d in row)
              _PinKey(
                label: d,
                autofocus: d == '1',
                onPressed: () => _press(d),
              ),
          ]),
        _KeyRow(children: [
          const SizedBox(width: _PinKey.size, height: _PinKey.size),
          _PinKey(label: '0', onPressed: () => _press('0')),
          _PinKey(
            icon: Icons.backspace_outlined,
            label: tr('Effacer'),
            onPressed: _erase,
          ),
        ]),
      ],
    );
  }
}

class _KeyRow extends StatelessWidget {
  const _KeyRow({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, child) in children.indexed) ...[
            if (i > 0) const SizedBox(width: 14),
            child,
          ],
        ],
      ),
    );
  }
}

class _PinKey extends StatelessWidget {
  const _PinKey({
    required this.label,
    required this.onPressed,
    this.icon,
    this.autofocus = false,
  });

  static const size = 64.0;

  final String label;
  final IconData? icon;
  final VoidCallback onPressed;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final icon = this.icon;
    return TvFocusable(
      onSelect: onPressed,
      autofocus: autofocus,
      borderRadius: const BorderRadius.all(Radius.circular(size / 2)),
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: Material(
          color: AppColors.textPrimary.withValues(alpha: 0.08),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: SizedBox(
              width: size,
              height: size,
              child: Center(
                child: icon != null
                    ? Icon(icon, size: 22, color: AppColors.textPrimary)
                    : Text(label,
                        style: const TextStyle(
                          fontSize: AppType.title1,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        )),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
