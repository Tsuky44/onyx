import 'launch_address_stub.dart'
    if (dart.library.js_interop) 'launch_address_web.dart' as impl;

/// Retire ce qui suit le « ? » de l'adresse du navigateur, une fois lu : un
/// lien à usage unique ne doit pas se rejouer quand la page se recharge, ni
/// rester dans l'historique. Sans effet hors du web.
void forgetLaunchQuery() => impl.forgetLaunchQuery();
