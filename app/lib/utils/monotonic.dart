final Stopwatch _stopwatch = Stopwatch()..start();

/// Le temps écoulé depuis un instant arbitraire, le même pour toute l'app.
///
/// Il ne sert qu'à mesurer des écarts sur cet appareil : personne ne le règle
/// et il ne recule pas, contrairement à `DateTime.now()`.
Duration monotonicNow() => _stopwatch.elapsed;
