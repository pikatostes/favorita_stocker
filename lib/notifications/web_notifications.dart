// Puente con la Notification API del navegador.
//
// En web usa `package:web`; en el resto de plataformas (Windows, Android…)
// compila la versión vacía, para que el mismo código funcione en todas ellas.
export 'web_notifications_stub.dart'
    if (dart.library.js_interop) 'web_notifications_web.dart';
