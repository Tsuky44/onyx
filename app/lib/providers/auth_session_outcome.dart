part of 'auth_provider.dart';

/// Ce que donne une tentative d'ouverture de session sur le compte actif.
///
/// Quatre issues et pas deux, parce que l'app n'en tire pas la même
/// conclusion : un refus renvoie à l'écran de connexion, un serveur muet peut
/// valoir une bascule, et un serveur qui répond de travers ne prouve pas
/// qu'il est éteint.
enum _SessionOutcome {
  /// Le profil est arrivé : la session est ouverte pour de bon.
  opened,

  /// 401 : la session n'existe plus de l'autre côté.
  unauthorized,

  /// Aucune réponse : le serveur est injoignable d'ici.
  unreachable,

  /// Une réponse, mais inexploitable — un 500, un corps illisible.
  faulted,
}

extension _ProfileRefresh on AuthProvider {
  /// Remplace le profil de la session ouverte par celui que rend le serveur.
  ///
  /// Un compte devenu profil enfant pendant qu'il regardait, ou dont un parent
  /// a changé les réglages : l'accueil et la bibliothèque en mémoire datent
  /// d'avant la limite, et le profil en cache rouvrirait l'app sans elle au
  /// prochain lancement hors ligne.
  Future<void> _adoptProfile(User fresh) async {
    final previous = _currentUser;
    _currentUser = fresh;
    if (previous == null || previous.asChild == fresh.asChild) return;
    _onServerChanged?.call();
    await apiClient.cacheProfile(fresh);
  }
}
