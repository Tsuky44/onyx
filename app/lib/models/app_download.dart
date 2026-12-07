import '../l10n/tr.dart';

/// An installable client app published by the server on /api/downloads.
///
/// The artifacts are baked into the server image at release time, so the set
/// available depends on which machines have published: a Mac can build the DMG
/// and the APK, a Windows machine the EXE and the APK. Platforms nobody has
/// published yet are simply absent from the list.
class AppDownload {
  /// `windows`, `windows-portable`, `macos` or `android`.
  final String platform;

  /// Human-readable platform name, already localised by the server.
  final String label;
  final String file;

  /// Path relative to the server root — resolve against the API base URL.
  final String url;

  /// Version of this specific artifact. It can lag behind the server when the
  /// platform was not rebuilt during the last publish.
  final String version;
  final int size;
  final DateTime? builtAt;

  /// The file's own address on GitHub, when it comes from the Release — empty
  /// for a file the server admin dropped in by hand. The in-app updater
  /// downloads from there first, see [safeDirectUrl].
  final String directUrl;

  const AppDownload({
    required this.platform,
    required this.label,
    required this.file,
    required this.url,
    required this.version,
    required this.size,
    this.builtAt,
    this.directUrl = '',
  });

  factory AppDownload.fromJson(Map<String, dynamic> json) {
    return AppDownload(
      platform: json['platform'] as String? ?? '',
      label: json['label'] as String? ?? '',
      file: json['file'] as String? ?? '',
      url: json['url'] as String? ?? '',
      version: json['version'] as String? ?? '',
      size: (json['size'] as num?)?.toInt() ?? 0,
      builtAt: DateTime.tryParse(json['built_at'] as String? ?? ''),
      directUrl: json['direct_url'] as String? ?? '',
    );
  }

  /// Le nom sous lequel enregistrer le fichier : son dernier segment seulement.
  /// Il vient du serveur, et un `../` le ferait écrire hors du dossier prévu.
  String get localFileName {
    final last = file.split(RegExp(r'[\\/]')).last;
    return last.isEmpty || last == '.' || last == '..' ? 'onyx-update' : last;
  }

  /// Le chemin à joindre à l'adresse du serveur. Celui du serveur n'est gardé
  /// que s'il est bien un fichier de /api/downloads : sans cette borne, un
  /// `@autre-hôte/…` ou un `&commande` collé à l'adresse partait vers un autre
  /// serveur ou jusqu'au shell qui ouvre le lien.
  String get safePath {
    final valid = RegExp(r'^/api/downloads/[A-Za-z0-9._-]+$');
    if (valid.hasMatch(url)) return url;
    return '/api/downloads/${Uri.encodeComponent(localFileName)}';
  }

  /// [directUrl] when it is a GitHub Release file, null otherwise.
  ///
  /// The address comes from the server, so only an HTTPS link to a Release
  /// asset on github.com is followed: a server must not be able to send the
  /// updater anywhere else. What is downloaded is still checked by the update
  /// itself (Onyx's signature on macOS and Windows, the APK's on Android).
  Uri? get safeDirectUrl {
    final uri = Uri.tryParse(directUrl);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host != 'github.com' ||
        uri.hasPort ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      return null;
    }
    final valid = RegExp(
      r'^/[A-Za-z0-9._-]+/[A-Za-z0-9._-]+/releases/download/[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$',
    );
    return valid.hasMatch(uri.path) ? uri : null;
  }

  /// Size as `142 Mo`, or an empty string when the server reported none.
  String get formattedSize {
    if (size <= 0) return '';
    final mb = size / (1024 * 1024);
    if (mb >= 1024) return tr('{0} Go', [(mb / 1024).toStringAsFixed(1)]);
    return tr('{0} Mo', [mb.toStringAsFixed(0)]);
  }
}
