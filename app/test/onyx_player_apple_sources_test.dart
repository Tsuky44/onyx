@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Le lecteur Apple n'a qu'un code Swift, et deux endroits où il doit vivre.
///
/// SwiftPM ne sert à Flutter que `darwin/` pour iPhone et Mac, et flutter-tvos
/// ne lit que `tvos/`. Un paquet Swift ne peut pas désigner des sources hors de
/// son dossier, et un lien symbolique ne survit pas à un clone sous Windows :
/// `tvos/` porte donc une copie, écrite par `tool/sync_tvos.dart`. Ce test
/// empêche la copie de dériver — une correction faite d'un côté seulement ne
/// se verrait que sur une Apple TV.
const _package = '../packages/onyx_player_apple';
const _darwin = '$_package/darwin/onyx_player_apple/Sources/onyx_player_apple';
const _tvos = '$_package/tvos/Sources/onyx_player_apple';

const _fix = 'Lancer `dart run tool/sync_tvos.dart` depuis '
    'packages/onyx_player_apple.';

/// Le contenu de [path], fins de ligne d'un dépôt cloné sous Windows ramenées à
/// celles du dépôt : les règles ci-dessous lisent plusieurs lignes à la fois.
String _read(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

Map<String, String> _swiftSources(String dir) => {
      for (final file in Directory(dir).listSync().whereType<File>())
        file.uri.pathSegments.last:
            _read(file.path),
    };

void main() {
  test('les sources Swift de l’Apple TV sont celles d’iPhone et Mac', () {
    final darwin = _swiftSources(_darwin);
    final tvos = _swiftSources(_tvos);

    expect(tvos.keys.toSet(), darwin.keys.toSet(),
        reason: 'Les deux dossiers ne portent pas les mêmes fichiers. $_fix');
    final drifted = [
      for (final name in darwin.keys)
        if (tvos[name] != darwin[name]) name,
    ];
    expect(drifted, isEmpty,
        reason: 'Copie tvOS périmée pour ${drifted.join(', ')}. $_fix');
  });

  test('le code généré par Pigeon importe Flutter sur l’Apple TV', () {
    // Pigeon n'importe `Flutter` que sous `os(iOS)` : régénérer le contrat sans
    // repasser le script casse la compilation tvOS, et seulement elle.
    final generated = _read('$_darwin/Messages.g.swift');
    expect(generated, contains('#if os(iOS) || os(tvOS)\n  import Flutter'),
        reason: 'Garde d’import de Pigeon non corrigée. $_fix');
  });

  test('les deux paquets Swift épinglent le même AetherEngine', () {
    // Un FFmpeg par build, et le même sur les trois appareils : une Apple TV
    // qui lit autrement qu'un iPhone serait un bug qu'on ne reproduit pas.
    String requirement(String manifest) {
      final source = _read(manifest);
      final match =
          RegExp(r'AetherEngine",\s*(\.upToNextMinor\(from: "[^"]+"\))')
              .firstMatch(source);
      expect(match, isNotNull,
          reason: '$manifest ne dépend plus d’AetherEngine');
      return match!.group(1)!;
    }

    expect(
      requirement('$_package/tvos/Package.swift'),
      requirement('$_package/darwin/onyx_player_apple/Package.swift'),
    );
  });

  test('une session HLS du serveur va droit à AVPlayer', () {
    // Sans `nativeRemoteHLS`, le moteur tente de démultiplexer la playlist
    // comme un fichier, échoue, la relit et télécharge la tête du premier
    // segment avant de la confier à AVPlayer : des allers-retours et un
    // segment payés à chaque changement de qualité, pour une vérification
    // (HEVC en MPEG-TS) que nos segments fMP4 ne déclenchent jamais. Seul
    // Xcode compile ce fichier : ce test tient la règle.
    final player = _read('$_darwin/AetherPlayer.swift');
    expect(player, contains('options.nativeRemoteHLS = !isRawFile'));
  });

  test('« Diffuser sur… » tient seul la sortie AirPlay', () {
    // Sans ce verrou, le lecteur du téléphone prend lui aussi l'écran choisi
    // (AetherEngine reconstruit sa session vers le téléviseur), et les deux se
    // le disputent. Et un AVPlayer neuf à chaque saut rend le téléviseur à son
    // accueil. Seul Xcode compile ces fichiers : ce test tient la règle.
    final player = _read('$_darwin/AetherPlayer.swift');
    expect(player,
        contains('allowsExternalPlayback = !AirPlayCast.claimsRoute'));
    final cast = _read('$_darwin/AirPlayCast.swift');
    expect(cast, contains('if open { Self.claimsRoute = true }'));
    expect('AVPlayer(playerItem:'.allMatches(cast), hasLength(1));
    expect(cast, contains('player.replaceCurrentItem(with: item)'));
  });

  test('le natif dit quand la première image est à l’écran', () {
    // Le cache du lecteur se lève sur le verrou du moteur, pas sur l'horloge
    // qui avance : la couche vidéo tient une image avant que la réserve ne
    // laisse partir la lecture. Il faut l'état dans l'instantané, et un
    // instantané quand il change.
    final player = _read('$_darwin/AetherPlayer.swift');
    expect(player,
        contains('firstFrameShown: engine.hasFirstFrameReadyForDisplay'));
    expect(player,
        contains(r'Self.signal(engine.$hasFirstFrameReadyForDisplay)'));
  });

  test('le démarrage part plus tôt sur une réserve qui grossit vite', () {
    // Deux seuils, et la règle qui choisit entre eux : 2 s de réserve, ou
    // 1 s quand elle se remplit au moins deux fois plus vite qu'elle ne se
    // lit. Le second sans le premier ferait caler une ligne juste.
    final fastStart = _read('$_darwin/FastStart.swift');
    expect(fastStart, contains('static let minimumBufferAhead: Double = 2.0'));
    expect(fastStart,
        contains('static let minimumGrowingBufferAhead: Double = 1.0'));
    expect(fastStart, contains('static let minimumFillRate: Double = 2.0'));
    expect(fastStart,
        contains('guard Self.isEnough(ahead: ahead, fillRate: fillRate)'));
  });

  test('l’appareil dit s’il décode le HEVC en matériel', () {
    // La même question qu'AetherEngine pose avant de choisir sa route : sans
    // elle, une Apple TV HD ouvre en Direct Play ce qu'elle décode en
    // logiciel.
    final host = _read('$_darwin/PlayerHost.swift');
    expect(
        host,
        contains(
            'hardwareHevc: VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC)'));
    expect(host, contains('import VideoToolbox'));
  });

  test('un chargement repris par le moteur rend la main au play() de Dart', () {
    // Une piste audio choisie pendant l'ouverture fait reconstruire la
    // session par le moteur (ADR-0093) : `load` lève alors
    // `CancellationError` sans que notre tâche soit annulée, et la session
    // revient en pause. Tant que `loadTask` restait posé, `play()` retenait sa
    // demande pour une fin de chargement qui ne venait plus — vingt-cinq
    // secondes d'attente puis « La lecture ne démarre pas » devant une
    // session prête (journal iOS 1.1.52). Seul Xcode compile ce fichier : ce
    // test tient la règle faute de pouvoir l'exécuter.
    final player = _read('$_darwin/AetherPlayer.swift');
    final superseded = RegExp(
      r'catch is CancellationError \{(.*?)\n      \} catch \{',
      dotAll: true,
    ).firstMatch(player)?.group(1);

    expect(superseded, isNotNull,
        reason: 'L’ouverture ne distingue plus un chargement remplacé.');
    expect(superseded, contains('guard !Task.isCancelled else { return }'),
        reason: 'Une ouverture plus récente doit garder la main : seule la '
            'reprise par le moteur libère `loadTask`.');
    expect(superseded, contains('self.loadTask = nil'),
        reason: '`loadTask` reste posé après une reprise par le moteur : '
            'play() est retenu pour toujours.');
    expect(superseded, contains('self.deliverWantedTransport()'),
        reason: 'Le play() demandé pendant le chargement n’est plus porté '
            'au moteur : la session reste en pause.');
  });

  test('une session démontée en arrière-plan est reconstruite avant de lire',
      () {
    // Sur l'Apple TV, tout passage en arrière-plan (économiseur d'écran
    // derrière une pause, bouton TV, veille) fait démonter au moteur son
    // pipeline vidéo et le laisse en `.paused` : il attend de l'hôte qu'il le
    // reconstruise (`needsForegroundVideoRestore`). Personne ne le faisait.
    // play() partait sur un lecteur sans item : l'état passait à `.playing`,
    // la phase restait `.loading`, et le film restait bloqué en pause quoi
    // qu'on presse. Seul Xcode compile ce fichier : ce test tient la règle.
    final player = _read('$_darwin/AetherPlayer.swift');
    String? body(String signature) => RegExp(
          '${RegExp.escape(signature)} \\{(.*?)\\n  \\}\\n',
          dotAll: true,
        ).firstMatch(player)?.group(1);

    final restore =
        body('private func restoreAfterBackground(at positionMs: Int64? = nil)');
    expect(restore, isNotNull,
        reason: 'Plus personne ne reconstruit la session démontée.');
    expect(restore, contains('engine.needsForegroundVideoRestore'),
        reason: 'La reconstruction ne vaut que pour une session démontée.');
    expect(restore, contains('!isInBackground'),
        reason: 'Reconstruire en arrière-plan fait traverser la veille de '
            'l’Apple TV à un décodeur : c’est ce que le démontage évite.');
    expect(restore, contains('try await self.engine.reloadAtCurrentPosition()'));
    expect(restore, contains('self.deliverWantedTransport()'),
        reason: 'La session doit revenir dans l’état demandé, pas dans '
            'celui de son premier montage.');

    for (final command in ['func play()', 'func seek(toMs positionMs: Int64)']) {
      expect(body(command), contains('restoreAfterBackground('),
          reason: '`$command` part sur une session démontée : rien ne lit.');
    }
    // Le moteur remet son horloge à zéro pendant la reconstruction : une
    // reconstruction qui échoue rouvrait sinon le film à la seconde zéro.
    expect(restore, contains('restoringAtMs = positionMs ??'));
    expect(player, contains('if let held = self.restoringAtMs'),
        reason: 'La position rapportée retombe à zéro pendant la '
            'reconstruction.');
    final play = body('func play()')!;
    expect(
      play.indexOf('restoreAfterBackground()'),
      lessThan(play.indexOf('engine.play()')),
      reason: 'play() doit attendre la reconstruction, pas la devancer.',
    );
  });

  test('chaque projet Xcode fige le moteur que le paquet demande', () {
    // Un `Package.resolved` en retard sur `Package.swift` fait résoudre autre
    // chose à Xcode, ou échouer le build là où la résolution est figée.
    final pinned = RegExp(r'AetherEngine",\s*\.upToNextMinor\(from: "([^"]+)"')
        .firstMatch(_read('$_package/tvos/Package.swift'))!
        .group(1)!;
    for (final project in const [
      'ios/Runner.xcodeproj/project.xcworkspace',
      'ios/Runner.xcworkspace',
      'macos/Runner.xcodeproj/project.xcworkspace',
      'macos/Runner.xcworkspace',
      'tvos/Runner.xcworkspace',
    ]) {
      final resolved =
          _read('$project/xcshareddata/swiftpm/Package.resolved');
      final version = RegExp(
              r'superuser404notfound/AetherEngine".*?"version" : "([^"]+)"',
              dotAll: true)
          .firstMatch(resolved)
          ?.group(1);
      expect(version, pinned, reason: project);
    }
  });

  test('le fichier brut s’ouvre sans rien télécharger deux fois', () {
    // Voir l'ADR 2026-12-28-tsuky-aetherengine-7-87. Seul Xcode compile ce
    // fichier : ce test tient les réglages.
    final player = _read('$_darwin/AetherPlayer.swift');
    expect(player, contains('options.sharesSourceBytes = isRawFile'),
        reason: 'Le lecteur de sous-titres télécharge le film une 2e fois.');
    expect(player, contains('options.skipsContainerAttachments = isRawFile'),
        reason: 'Les polices jointes passent avant la première image.');
    expect(player, contains('options.vodSegmentDuration = isRawFile ? 2 : nil'),
        reason: 'Sous 1,5 s, le premier segment ne suffit plus au départ '
            'rapide ; à 4 s, chaque saut attend le double.');
    expect(player, contains('audioSourceStreamIndex: audioStream'));
  });

  test('un sous-titre image ne s’encode pas sur le thread principal', () {
    final frames = _read('$_darwin/SubtitleFrames.swift');
    expect(frames, contains('await Task.detached'));
    // `position` est déjà en fractions : la diviser par le canevas peignait
    // chaque PGS large d'un millième de l'image.
    expect(frames, isNot(contains('canvas.width')));
    final player = _read('$_darwin/AetherPlayer.swift');
    expect(player, contains('self.subtitleRevision == revision'),
        reason: 'Une image encodée trop tard reviendrait par-dessus la '
            'réplique suivante.');
  });

  test('le débit reçu est celui de la source, pas du serveur local', () {
    final player = _read('$_darwin/AetherPlayer.swift');
    expect(player, contains('bytes: telemetry.demuxerBytesFetched'));
    expect(player, isNot(contains('networkThroughputMbps')));
  });

  test('le ticket est masqué avant de précharger l’épisode suivant', () {
    final host = _read('$_darwin/PlayerHost.swift');
    final secret = host.indexOf('AetherPlayer.registerSecrets(of: source)');
    expect(secret, isNonNegative);
    expect(secret, lessThan(host.indexOf('sourcePreload.start(')));
  });

  test('le fichier brut est servi en segments progressifs (ADR-0093)', () {
    // Sans ce réglage, le premier segment d'un remux 4K attend sa coupe
    // entière (~1,1 s mesuré). Il ne vaut que pour le fichier brut : le HLS
    // de transcodage du serveur ne passe pas par la boucle locale.
    final player = _read('$_darwin/AetherPlayer.swift');
    expect(player, contains('options.progressiveSegmentDelivery = isRawFile'),
        reason: 'Démarrage progressif retiré : le premier segment attend '
            'de nouveau sa coupe entière (ADR-0093).');
  });
}
