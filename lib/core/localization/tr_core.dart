// Minimal text helper with no Flutter dependency.
//
// Lives apart from app_localization.dart so models, enums and the PDF engine
// (which also compiles for the server) do not pull in Flutter.
// app_localization.dart re-exports it. The app is English-only.

bool _trEnglish = true;

/// Called by syncAppPresentationSettings.
void setTrEnglish(bool isEnglish) {
  _trEnglish = isEnglish;
}

String tr(String es, String en) => _trEnglish ? en : es;
