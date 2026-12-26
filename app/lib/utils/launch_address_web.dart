import 'package:web/web.dart' as web;

void forgetLaunchQuery() =>
    web.window.history.replaceState(null, '', web.window.location.pathname);
