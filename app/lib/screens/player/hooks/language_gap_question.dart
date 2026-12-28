import 'package:flutter/foundation.dart';
import '../playback/audio_language_gap.dart';

/// La question « continuer ou attendre ? » d'un épisode qui n'existe pas dans
/// la langue qu'on suit (ADR-0057) : est-elle posée, et qu'y a-t-on répondu.
mixin LanguageGapQuestion on ChangeNotifier {
  /// La question en cours : l'épisode suivant n'existe pas dans la langue
  /// qu'on suit. Elle tient l'écran comme les deux autres cartes de fin.
  AudioLanguageGap? _languageGap;
  AudioLanguageGap? get languageGap => _languageGap;
  bool get showLanguageGapCard => _languageGap != null;

  /// « Non » a été répondu, ou la carte fermée : plus rien n'enchaîne de
  /// lui-même sur cet épisode. Redemander la suite à la main repose la
  /// question — on a le droit de changer d'avis.
  bool _languageGapDeclined = false;
  bool get languageGapDeclined => _languageGapDeclined;

  /// La même question, posée au lancement : c'est l'épisode qu'on vient
  /// d'ouvrir qui n'existe pas dans la langue qu'on suit.
  AudioLanguageGap? _launchLanguageGap;
  AudioLanguageGap? get launchLanguageGap => _launchLanguageGap;
  bool get showLaunchLanguageCard => _launchLanguageGap != null;

  void askLaunchLanguage(AudioLanguageGap gap) {
    _launchLanguageGap = gap;
    notifyListeners();
  }

  void closeLaunchLanguageCard() {
    if (_launchLanguageGap == null) return;
    _launchLanguageGap = null;
    notifyListeners();
  }

  /// Retient le passage à l'épisode suivant quand il lui manque la langue
  /// qu'on suit, et lève la carte qui pose la question. Rend vrai tant que
  /// l'enchaînement ne doit pas se faire.
  ///
  /// [automatic] pour un enchaînement que personne n'a demandé — compte à
  /// rebours, fin du fichier : après un « non », il ne repose pas la question.
  bool holdForLanguageGap(AudioLanguageGap? gap, {required bool automatic}) {
    if (gap == null) return false;
    if (_languageGap != null) return true;
    if (_languageGapDeclined && automatic) return true;
    _languageGap = gap;
    onLanguageQuestionRaised();
    notifyListeners();
    return true;
  }

  /// Range la carte sans enchaîner. Ce que ce refus vaut pour la suite de la
  /// série — attendre sa langue — est l'affaire de l'écran, pas la sienne.
  void declineLanguageGap() {
    if (_languageGap == null) return;
    _languageGap = null;
    _languageGapDeclined = true;
    notifyListeners();
  }

  /// La question vient de prendre l'écran : plus aucun compte à rebours ne
  /// doit y répondre à la place de quelqu'un.
  @protected
  void onLanguageQuestionRaised();
}
