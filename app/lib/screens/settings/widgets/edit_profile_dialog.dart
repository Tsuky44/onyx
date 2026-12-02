import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/profile_avatar.dart';
import '../../../models/server_account.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/api_client.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import '../../../theme/profile_avatars.dart';
import '../../../tv/nav/tv_focusable.dart';
import '../../../tv/tv_deferred_keyboard.dart';
import '../../../tv/tv_mode.dart';
import '../../../widgets/global/onyx_dialog.dart';
import '../../../widgets/global/profile_disc.dart';
import '../../auth/avatar_photo_pick.dart';
import '../../auth/widgets/profile_pin_dialog.dart';
import 'account_profile_card.dart' show accountRoleLabel;
import 'settings_ui.dart';

/// « Modifier le profil » : l'image, le nom et le code du profil du compte
/// connecté, enregistrés ensemble. Le nom et le code demandent un serveur qui
/// les connaît (`User.canEditProfile`) ; sans, seule l'image se change. Voir
/// l'ADR 2026-12-02-tsuky-mon-compte-et-son-profil.
Future<void> showEditProfileDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const _EditProfileDialog(),
  );
}

class _EditProfileDialog extends StatefulWidget {
  const _EditProfileDialog();

  @override
  State<_EditProfileDialog> createState() => _EditProfileDialogState();
}

class _EditProfileDialogState extends State<_EditProfileDialog> {
  late final ServerAccount _account;
  late final TextEditingController _name;
  late final bool _canEdit;
  late final bool _wasLocked;

  /// L'image choisie, pas encore envoyée ; null tant qu'on n'y touche pas.
  ProfileAvatar? _avatar;

  /// Une photo choisie, envoyée à l'enregistrement.
  Uint8List? _photo;

  /// Le nouveau code ; "" pour retirer celui du profil, null pour n'y rien
  /// changer.
  String? _pin;

  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthProvider>();
    _account = auth.activeServer!;
    final user = auth.currentUser;
    _name = TextEditingController(text: user?.username ?? _account.username);
    _canEdit = user?.canEditProfile ?? false;
    _wasLocked = user?.profileLocked ?? false;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  ProfileAvatar get _shownAvatar =>
      _avatar ?? ProfileAvatar.parse(_account.avatar);

  bool get _locked => _pin == null ? _wasLocked : _pin!.isNotEmpty;

  Future<void> _pickPhoto() async {
    final pick = await pickAvatarPhoto();
    if (!mounted) return;
    setState(() {
      if (pick.png != null) {
        _photo = pick.png;
        _avatar = null;
      }
      _error = pick.error;
    });
  }

  Future<void> _toggleLock(bool on) async {
    if (!on) {
      setState(() => _pin = '');
      return;
    }
    final pin = await askNewProfilePin(context);
    if (pin != null && mounted) setState(() => _pin = pin);
  }

  Future<void> _save() async {
    final api = context.read<ApiClient>();
    final auth = context.read<AuthProvider>();
    final navigator = Navigator.of(context);
    final name = _name.text.trim();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final photo = _photo;
      final avatar = _avatar;
      if (photo != null) {
        await uploadAvatarPhotoCached(api, _account, photo);
      } else if (avatar != null) {
        await api.setAvatarPreset(
            _account, avatar is PresetAvatar ? avatar.key : null);
      }
      if (_canEdit && name.isNotEmpty && name != _account.username) {
        await api.renameAccount(_account, name);
      }
      final pin = _pin;
      if (_canEdit && pin != null && (pin.isNotEmpty || _wasLocked)) {
        await api.setProfilePin(_account, pin.isEmpty ? null : pin);
      }
      await auth.refreshProfile();
      navigator.pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error =
            settingsErrorText(e, tr('Le profil n’a pas pu être enregistré.'));
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final wide = MediaQuery.sizeOf(context).width >= 760;
    final onTv = TvScope.of(context);
    final name = _name.text.trim();

    final preview = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _photo != null
            ? ClipRRect(
                borderRadius: ProfileDisc.radiusFor(112),
                child: Image.memory(_photo!,
                    width: 112, height: 112, fit: BoxFit.cover))
            : ProfileDisc(account: _account, size: 112, avatar: _shownAvatar),
        const SizedBox(height: 12),
        Text(
          name.isEmpty ? _account.username : name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
              fontSize: AppType.headline, fontWeight: FontWeight.w700),
        ),
        Text(
          accountRoleLabel(auth),
          style: const TextStyle(
              color: AppColors.textSecondary, fontSize: AppType.footnote),
        ),
        const SizedBox(height: 12),
        if (!onTv)
          OutlinedButton.icon(
            onPressed: _busy ? null : _pickPhoto,
            icon: const Icon(Icons.photo_outlined, size: 18),
            label: Text(tr('Importer une photo')),
          ),
        TextButton(
          onPressed: _busy
              ? null
              : () => setState(() {
                    _avatar = const InitialAvatar();
                    _photo = null;
                  }),
          child: Text(tr('Utiliser mon initiale')),
        ),
      ],
    );

    final form = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _Label(tr('Image du profil')),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final (i, preset) in ProfileAvatars.gallery.indexed)
              _PresetChoice(
                account: _account,
                preset: preset,
                index: i + 1,
                selected: _photo == null &&
                    _shownAvatar is PresetAvatar &&
                    (_shownAvatar as PresetAvatar).key == preset.key,
                onSelect: _busy
                    ? null
                    : () => setState(() {
                          _avatar = PresetAvatar(preset.key);
                          _photo = null;
                        }),
              ),
          ],
        ),
        if (_canEdit) ...[
          const SizedBox(height: 22),
          _Label(tr('Nom du profil')),
          TvDeferredKeyboard(
            builder: (context, node, canRequestFocus) => TextField(
              controller: _name,
              focusNode: node,
              canRequestFocus: canRequestFocus,
              enabled: !_busy,
              maxLength: 32,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                counterText: '',
                helperText: tr(
                    'S’affiche dans « Qui regarde ? » et sert à vous connecter.'),
                helperMaxLines: 2,
              ),
            ),
          ),
          const SizedBox(height: 14),
          SettingsSwitchTile(
            icon: Icons.lock_outline_rounded,
            title: tr('Code du profil'),
            subtitle: tr('Demander un code à 4 chiffres avant d’ouvrir '
                'ce profil dans « Qui regarde ? ».'),
            value: _locked,
            onChanged: _busy ? null : _toggleLock,
          ),
          if (_locked && _wasLocked && _pin == null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _busy ? null : () => _toggleLock(true),
                child: Text(tr('Changer le code')),
              ),
            ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: const TextStyle(color: AppColors.error)),
        ],
      ],
    );

    return OnyxDialog(
      title: tr('Modifier le profil'),
      message: tr(
          'Ce que les membres de {0} voient de vous, sur tous vos '
          'appareils.',
          [_account.displayName]),
      width: wide ? 760 : 420,
      content: Padding(
        padding: const EdgeInsets.only(top: 18),
        child: wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 180, child: preview),
                  const SizedBox(width: 28),
                  Expanded(child: form),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [preview, const SizedBox(height: 20), form],
              ),
      ),
      actions: [
        OnyxDialogAction(
          label: tr('Annuler'),
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
        ),
        OnyxDialogAction(
          label: tr('Enregistrer'),
          primary: true,
          onPressed: _busy ? null : _save,
        ),
      ],
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(
          text,
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: AppType.footnote,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
}

class _PresetChoice extends StatelessWidget {
  const _PresetChoice({
    required this.account,
    required this.preset,
    required this.index,
    required this.selected,
    required this.onSelect,
  });

  final ServerAccount account;
  final AvatarPreset preset;
  final int index;
  final bool selected;
  final VoidCallback? onSelect;

  static const _size = 44.0;

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      onSelect: onSelect,
      borderRadius: ProfileDisc.radiusFor(_size + 10),
      child: Semantics(
        button: true,
        selected: selected,
        label: tr('Image {0}', [index]),
        excludeSemantics: true,
        child: GestureDetector(
          onTap: onSelect,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                borderRadius: ProfileDisc.radiusFor(_size + 10),
                border: Border.all(
                  color: selected ? AppColors.textPrimary : Colors.transparent,
                  width: 2,
                ),
              ),
              child: ProfileDisc(
                account: account,
                size: _size,
                avatar: PresetAvatar(preset.key),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
