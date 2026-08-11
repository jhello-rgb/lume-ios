/// Configuration volontairement inactive tant que les deux valeurs ne sont
/// pas fournies au build. La cle attendue est la cle publique Supabase,
/// jamais la cle `service_role`.
final class SharedAlbumConfig {
  const SharedAlbumConfig({
    required this.projectUrl,
    required this.publishableKey,
  });

  factory SharedAlbumConfig.fromEnvironment() {
    const rawUrl = String.fromEnvironment('LUME_SUPABASE_URL');
    const publishableKey = String.fromEnvironment(
      'LUME_SUPABASE_PUBLISHABLE_KEY',
    );
    const legacyAnonKey = String.fromEnvironment('LUME_SUPABASE_ANON_KEY');
    return SharedAlbumConfig(
      projectUrl: _secureOrigin(rawUrl),
      publishableKey: publishableKey.trim().isNotEmpty
          ? publishableKey.trim()
          : legacyAnonKey.trim(),
    );
  }

  const SharedAlbumConfig.disabled() : projectUrl = null, publishableKey = '';

  static const bucket = 'lume-shared';

  final Uri? projectUrl;
  final String publishableKey;

  bool get isEnabled =>
      projectUrl != null &&
      projectUrl!.scheme == 'https' &&
      projectUrl!.hasAuthority &&
      publishableKey.isNotEmpty;

  Uri rest(String resource, [Map<String, String>? query]) =>
      _endpoint('/rest/v1/$resource', query);

  Uri rpc(String functionName) => _endpoint('/rest/v1/rpc/$functionName');

  Uri storageObject(String objectPath) =>
      _endpoint('/storage/v1/object/$bucket/${_encodePath(objectPath)}');

  /// Les objets d'un bucket prive utilisent le meme endpoint `/object` que
  /// l'upload ; c'est le JWT et la policy SELECT qui rendent la lecture privee.
  Uri authenticatedObject(String objectPath) => storageObject(objectPath);

  Uri storageBatch() => _endpoint('/storage/v1/object/$bucket');

  Uri _endpoint(String path, [Map<String, String>? query]) {
    final origin = projectUrl;
    if (!isEnabled || origin == null) {
      throw const SharedAlbumsDisabledException();
    }
    return origin.replace(path: path, queryParameters: query);
  }

  static Uri? _secureOrigin(String raw) {
    final parsed = Uri.tryParse(raw.trim());
    if (parsed == null || parsed.scheme != 'https' || !parsed.hasAuthority) {
      return null;
    }
    return parsed.replace(path: '', query: null, fragment: null);
  }

  static String _encodePath(String value) => value
      .split('/')
      .where((part) => part.isNotEmpty)
      .map(Uri.encodeComponent)
      .join('/');
}

final class SharedAlbumsDisabledException implements Exception {
  const SharedAlbumsDisabledException();

  @override
  String toString() =>
      'Les albums partages ne sont pas configures sur cette version de Lume.';
}
