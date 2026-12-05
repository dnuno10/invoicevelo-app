/// Saving files is only wired up on web for now. Returns false so callers can
/// fall back (for example, copy to the clipboard).
Future<bool> downloadTextFile(
  String filename,
  String content, {
  String mimeType = 'text/plain',
}) async {
  return false;
}
