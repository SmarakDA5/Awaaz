import 'dart:convert';

/// Baked-in public client configuration for Awaaz.
///
/// Safe to ship in Flutter Web / Android / Desktop builds:
/// - `defaultSupabaseUrl` and `defaultSupabasePublishableKey` (`sb_publishable_...`)
///   are public identifiers protected by PostgreSQL RLS and 6-char section keys.
/// - NEVER put `sb_secret_...`, `service_role`, or `GROQ_API_KEY` here.
class AwaazConfig {
  const AwaazConfig._();

  /// Your Supabase project root URL.
  static const String defaultSupabaseUrl =
      'https://jfivcffunhvelkoekfrx.supabase.co';

  /// Paste your Supabase Publishable key (`sb_publishable_...`) here once so
  /// every build connects automatically without asking users for server credentials.
  static const String defaultSupabasePublishableKey =
      'sb_publishable_CqQwewkUNUVroorAek_5ww_t-ZsLDGj';

  /// Deployed Supabase Edge Function slug (matches your Dashboard function slug).
  static const String defaultEdgeFunctionName = 'smart-api';

  static const String _envUrl = String.fromEnvironment('SUPABASE_URL');
  static const String _envKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  );
  static const String _envFn = String.fromEnvironment('SUPABASE_EDGE_FUNCTION');

  static String get supabaseUrl {
    final raw = _envUrl.trim().isNotEmpty ? _envUrl : defaultSupabaseUrl;
    return raw.trim().replaceFirst(RegExp(r'/+$'), '');
  }

  static String get supabasePublishableKey {
    final raw = _envKey.trim().isNotEmpty
        ? _envKey
        : defaultSupabasePublishableKey;
    final trimmed = raw.trim();
    if (trimmed == 'PASTE_YOUR_SB_PUBLISHABLE_KEY_HERE') return '';
    return trimmed;
  }

  static String get edgeFunctionName {
    final raw = _envFn.trim().isNotEmpty ? _envFn : defaultEdgeFunctionName;
    return raw.trim();
  }

  static bool isLegacyServiceRoleJwt(String key) {
    final parts = key.split('.');
    if (parts.length != 3) return false;
    try {
      final normalized = base64Url.normalize(parts[1]);
      final payload = jsonDecode(utf8.decode(base64Url.decode(normalized)));
      return payload is Map &&
          payload['role']?.toString().toLowerCase() == 'service_role';
    } catch (_) {
      return false;
    }
  }

  static String? validateCredentials(String url, String key) {
    if (url.isEmpty || key.isEmpty) {
      return 'Paste your sb_publishable_ key into lib/config/awaaz_config.dart to connect to Supabase.';
    }
    final parsedUri = Uri.tryParse(url);
    final validUrl =
        parsedUri != null &&
        (parsedUri.scheme == 'https' || parsedUri.scheme == 'http') &&
        parsedUri.host.isNotEmpty &&
        parsedUri.path.isEmpty &&
        !parsedUri.hasQuery &&
        !parsedUri.hasFragment &&
        parsedUri.userInfo.isEmpty;
    if (!validUrl) {
      return 'Invalid SUPABASE_URL "$url". Expected https://<project>.supabase.co.';
    }
    if (key.startsWith('sb_secret_') || isLegacyServiceRoleJwt(key)) {
      return 'Refused to boot with a Supabase secret/service_role key. Use sb_publishable_ instead.';
    }
    return null;
  }
}
