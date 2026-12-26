import 'server_account.dart';

/// Un téléphone à qui le serveur peut proposer un nouveau mot de passe
/// (`GET /api/users/:id/password-reset`).
class ResetPhone {
  const ResetPhone({
    required this.id,
    this.name = '',
    this.client = '',
    this.signedOutAt,
  });

  final String id;
  final String name;
  final String client;

  /// Null tant que le compte y est connecté.
  final DateTime? signedOutAt;

  factory ResetPhone.fromJson(Map<String, dynamic> json) => ResetPhone(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        client: json['client'] as String? ?? '',
        signedOutAt:
            DateTime.tryParse(json['signed_out_at'] as String? ?? '')?.toLocal(),
      );
}

/// L'autorisation qu'un administrateur vient d'ouvrir
/// (`POST /api/users/:id/password-reset`).
class PasswordResetTicket {
  const PasswordResetTicket({required this.token, this.sent = 0});

  final String token;

  /// Combien de téléphones le message vise. Rien ne dit combien l'ont reçu.
  final int sent;

  factory PasswordResetTicket.fromJson(Map<String, dynamic> json) =>
      PasswordResetTicket(
        token: json['token'] as String? ?? '',
        sent: (json['sent'] as num?)?.toInt() ?? 0,
      );
}

/// Où choisir un nouveau mot de passe : le serveur, et le jeton qui l'autorise.
class PasswordResetLink {
  const PasswordResetLink({required this.serverUrl, required this.token});

  static const _parameter = 'reset';

  final String serverUrl;
  final String token;

  /// Lu par l'app web à son ouverture, et par [tryParse] une fois collé.
  String get url => '$serverUrl/?$_parameter=$token';

  /// Le jeton de l'adresse [page], celle d'où vient l'app web.
  static String? tokenIn(Uri page) {
    final token = page.queryParameters[_parameter];
    return token == null || token.isEmpty ? null : token;
  }

  /// Lit le lien reçu, message autour compris, ou le code seul : il vaut alors
  /// pour [fallbackServer]. Null quand ce n'est ni l'un ni l'autre.
  static PasswordResetLink? tryParse(String raw, {String fallbackServer = ''}) {
    final text = raw.trim();
    final link = RegExp(r'https?://\S+').firstMatch(text)?.group(0);
    if (link == null) {
      if (fallbackServer.isEmpty || !RegExp(r'^[0-9a-f]{32,}$').hasMatch(text)) {
        return null;
      }
      return PasswordResetLink(
        serverUrl: ServerAccount.normalizeUrl(fallbackServer),
        token: text,
      );
    }
    final uri = Uri.tryParse(link);
    final token = uri == null ? null : tokenIn(uri);
    if (uri == null || token == null || uri.host.isEmpty) return null;
    return PasswordResetLink(
      // Un serveur derrière un préfixe (/onyx/?reset=) garde ce préfixe.
      serverUrl: ServerAccount.normalizeUrl('${uri.origin}${uri.path}'),
      token: token,
    );
  }
}
