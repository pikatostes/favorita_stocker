// Entrega de un archivo generado por la app.
//
// En web lo descarga el navegador; en el resto de plataformas se abre el menú
// de compartir del sistema, desde el que se puede guardar o enviar.
export 'file_export_native.dart'
    if (dart.library.js_interop) 'file_export_web.dart';
