import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';

import '../../services/api_client.dart';
import '../../services/link_relay/tv_link_courier.dart';
import '../../services/tv_offer.dart';
import '../../theme/app_colors.dart';
import '../../utils/app_platform.dart';
import 'tv_pairing_screen.dart';
import 'widgets/relay_confirmation.dart';
import 'widgets/scanner_zoom.dart';
import '../../l10n/tr.dart';

/// The phone's half of every QR sign-in: point the camera at the other screen.
///
/// Two codes land here. A television shows a direct-linking offer, handled
/// below. A browser or a desktop app shows a server pairing link (ADR-0020),
/// which is handed to [TvPairingScreen] for the same confirmation as a typed
/// code.
///
/// The television is offering, not asking. Its QR carries its own address on
/// the local network and a one-time code; everything the TV is missing — which
/// server, and a session on it — is here on the phone, and this screen is what
/// carries it across. Nothing goes through the server except the request that
/// mints the session, which is why this works on a television that has never
/// reached the server at all.
///
/// When nothing answers on the local network, the same delivery goes through
/// the relay, sealed for that one screen and after a confirmation.
class TvLinkScannerScreen extends StatefulWidget {
  const TvLinkScannerScreen({super.key});

  @override
  State<TvLinkScannerScreen> createState() => _TvLinkScannerScreenState();
}

enum _LinkPhase { scanning, sending, confirming, done, failed }

class _TvLinkScannerScreenState extends State<TvLinkScannerScreen> {
  final MobileScannerController _controller = MobileScannerController(
    // One format, one camera: everything else is battery and false positives.
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
    // Sans objectif précisé, un iPhone à trois caméras s'ouvre sur l'ultra
    // grand-angle (0,5x) : le code y est deux fois plus petit, et illisible du
    // canapé. Tous ont le grand-angle (1x). Android, lui, part déjà de 1x.
    lensType:
        AppPlatform.isIOS ? CameraLensType.normal : CameraLensType.any,
    // Android seulement : la caméra se rapproche d'elle-même d'un code qu'elle
    // voit sans pouvoir le lire.
    autoZoom: true,
  );

  _LinkPhase _phase = _LinkPhase.scanning;
  String? _error;
  String? _deviceName;
  TvLinkCourier? _courier;

  /// Le passage a pris la session, l'écran ne l'a peut-être pas encore.
  bool _sentByRelay = false;

  @override
  void dispose() {
    // Annuler ou revenir en arrière, c'est le même refus : la session déjà
    // ouverte pour cet appareil ne servira pas.
    if (_phase == _LinkPhase.confirming) unawaited(_courier?.discard());
    unawaited(_controller.dispose());
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_phase != _LinkPhase.scanning) return;

    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.isEmpty) continue;

      final pairing = PairingLink.parse(raw);
      if (pairing != null) {
        if (!mounted) return;
        _phase = _LinkPhase.sending;
        unawaited(_controller.stop());
        // Replaced, not stacked: once the code is read, the camera has nothing
        // left to do, and "back" from the confirmation should leave the flow.
        await Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => TvPairingScreen(
              initialCode: pairing.code,
              linkOrigin: pairing.origin,
            ),
          ),
        );
        return;
      }

      final offer = TvOffer.parse(raw);
      if (offer == null) continue;

      setState(() {
        _phase = _LinkPhase.sending;
        _deviceName = offer.deviceName;
      });
      unawaited(_controller.stop());
      await _deliver(offer);
      return;
    }
  }

  /// Le réseau local d'abord. Muet, et seulement alors, le passage (ADR du
  /// 2026-12-28), une fois l'accord donné.
  Future<void> _deliver(TvOffer offer) async {
    _courier?.close();
    final courier = _courier =
        TvLinkCourier(context.read<ApiClient>(), offer, alive: () => mounted);
    final LocalDelivery local;
    try {
      local = await courier.deliverLocally();
    } catch (error) {
      // Le serveur du téléphone n'a pas ouvert de session.
      debugPrint('TvLinkScannerScreen: $error');
      _fail(tr('Votre serveur n’a pas répondu. Réessayez.'));
      return;
    }
    if (!mounted) return;
    switch (local) {
      case LocalDelivery.delivered:
        setState(() => _phase = _LinkPhase.done);
      case LocalDelivery.refused:
        _fail(tr('L’appareil a refusé la connexion. Affichez un nouveau '
            'code sur son écran et réessayez.'));
      case LocalDelivery.timedOut || LocalDelivery.unreachable
          when offer.box != null:
        setState(() => _phase = _LinkPhase.confirming);
      case LocalDelivery.timedOut:
        _fail(tr('L’appareil n’a pas répondu. Vérifiez que le téléphone et '
            'lui sont sur le même réseau.'));
      case LocalDelivery.unreachable:
        _fail(tr('Connexion impossible. Vérifiez que le téléphone et '
            'l’appareil sont sur le même réseau.'));
    }
  }

  Future<void> _deliverByRelay(String serverUrl) async {
    final courier = _courier!;
    setState(() => _phase = _LinkPhase.sending);
    final RelayDelivery result;
    try {
      result = await courier.deliverByRelay(serverUrl);
    } catch (error) {
      debugPrint('TvLinkScannerScreen: $error');
      _fail(tr('Votre serveur n’a pas répondu. Réessayez.'));
      return;
    }
    switch (result) {
      case RelayDelivery.delivered || RelayDelivery.waiting:
        if (!mounted) return;
        setState(() {
          _phase = _LinkPhase.done;
          _sentByRelay = true;
        });
      case RelayDelivery.used:
        await courier.discard();
        _fail(tr('L’appareil a refusé la connexion. Affichez un nouveau '
            'code sur son écran et réessayez.'));
      case RelayDelivery.unavailable:
        await courier.discard();
        _fail(tr('La connexion à distance est indisponible pour le moment. '
            'Mettez le téléphone et l’appareil sur le même réseau, puis '
            'réessayez.'));
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _phase = _LinkPhase.failed;
      _error = message;
    });
  }

  /// Le cran vient de la caméra, pas du geste : le zoom automatique d'Android
  /// déplace lui aussi le curseur.
  double? _zoomLevel() =>
      _controller.value.isRunning ? _controller.value.zoomScale : null;

  Future<void> _zoom(double zoom) async {
    try {
      await _controller.setZoomScale(zoom);
    } on Exception catch (e) {
      // La caméra s'est arrêtée entre le geste et l'appel (un code vient
      // d'être lu) : il n'y a plus rien à grossir.
      debugPrint('TvLinkScannerScreen: zoom: $e');
    }
  }

  /// La caméra repart d'elle-même quand l'aperçu revient (`autoStart`). La
  /// démarrer ici en plus lançait deux démarrages à la fois, et le second
  /// levait une erreur que personne n'attrapait.
  void _retry() {
    setState(() {
      _phase = _LinkPhase.scanning;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(tr('Connecter un appareil')),
        backgroundColor: Colors.transparent,
      ),
      body: switch (_phase) {
        _LinkPhase.scanning => _buildScanner(),
        _LinkPhase.sending => _buildBusy(),
        _LinkPhase.confirming => RelayConfirmation(
            deviceName: _deviceName,
            serverUrl: context.read<ApiClient>().baseUrl,
            onConfirm: _deliverByRelay,
            onCancel: () => Navigator.of(context).pop(),
          ),
        _LinkPhase.done => _buildDone(),
        _LinkPhase.failed => _buildFailed(),
      },
    );
  }

  Widget _buildScanner() {
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(24, 8, 24, 20),
          child: Text(
            tr('Ouvrez Onyx sur le téléviseur, l’ordinateur ou le '
                'navigateur à connecter, et cadrez le code QR affiché.'),
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary, height: 1.4),
          ),
        ),
        Expanded(
          child: ScannerZoom(
            camera: _controller,
            zoom: _zoomLevel,
            android: AppPlatform.isAndroid,
            onZoom: _zoom,
            preview: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: MobileScanner(
                controller: _controller,
                onDetect: _onDetect,
                errorBuilder: (context, error) => _buildCameraError(error),
              ),
            ),
          ),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => const TvPairingScreen()),
          ),
          child: Text(tr('Saisir le code à la main')),
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _buildCameraError(MobileScannerException error) {
    final denied =
        error.errorCode == MobileScannerErrorCode.permissionDenied;
    return _Message(
      icon: Icons.no_photography_outlined,
      title: denied ? tr('Accès à la caméra refusé') : tr('Caméra indisponible'),
      body: denied
          ? tr('Autorisez l\'appareil photo pour Onyx dans les réglages du '
              'téléphone, puis revenez sur cet écran.')
          : tr('L\'appareil photo n\'a pas pu démarrer sur ce téléphone.'),
    );
  }

  Widget _buildBusy() {
    return _Message(
      icon: Icons.cast_connected_rounded,
      title: tr('Connexion de l’appareil…'),
      body: _deviceName == null
          ? tr('Envoi de la session à l’appareil.')
          : tr('Envoi de la session à {0}.', [_deviceName]),
      busy: true,
    );
  }

  Widget _buildDone() {
    return _Message(
      icon: Icons.check_circle_outline_rounded,
      title: _sentByRelay ? tr('Connexion envoyée') : tr('Appareil connecté'),
      body: _sentByRelay
          ? tr('L’appareil s’ouvre sur votre compte dans quelques secondes.')
          : _deviceName == null
          ? tr('L’appareil est connecté à votre compte.')
          : tr('{0} est connecté à votre compte.', [_deviceName]),
      action: FilledButton(
        onPressed: () => Navigator.of(context).pop(true),
        child: Text(tr('Terminé')),
      ),
    );
  }

  Widget _buildFailed() {
    return _Message(
      icon: Icons.error_outline_rounded,
      title: tr('Connexion impossible'),
      body: _error ?? tr('La connexion à l’appareil a échoué.'),
      action: FilledButton(
        onPressed: _retry,
        child: Text(tr('Réessayer')),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  final Widget? action;
  final bool busy;

  const _Message({
    required this.icon,
    required this.title,
    required this.body,
    this.action,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy)
              const CircularProgressIndicator(color: AppColors.primary)
            else
              Icon(icon, size: 56, color: AppColors.textSecondary),
            const SizedBox(height: 24),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            Text(
              body,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.textSecondary,
                height: 1.45,
              ),
            ),
            if (action != null) ...[
              const SizedBox(height: 28),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
