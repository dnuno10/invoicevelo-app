// Traducción mínima sin dependencias de Flutter.
//
// Vive aparte de app_localization.dart para que los modelos y enums (y el
// motor de PDF que se compila para el servidor) no arrastren Flutter.
// app_localization.dart la re-exporta y mantiene el idioma sincronizado.

bool _trEnglish = false;

/// Lo llama syncAppPresentationSettings al cambiar el idioma de la empresa.
void setTrEnglish(bool isEnglish) {
  _trEnglish = isEnglish;
}

String tr(String es, String en) => _trEnglish ? en : es;
