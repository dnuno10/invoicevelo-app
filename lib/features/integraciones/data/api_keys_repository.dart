import 'package:cotimax/core/config/backend_config.dart';
import 'package:cotimax/core/services/backend_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Permisos que puede tener una API key (deben coincidir con
/// `public.api_keys.permisos` en la base de datos).
enum ApiKeyPermiso { lectura, escritura, eliminacion, administracion }

extension ApiKeyPermisoX on ApiKeyPermiso {
  String get key => name;

  String get label => switch (this) {
    ApiKeyPermiso.lectura => 'Lectura',
    ApiKeyPermiso.escritura => 'Escritura',
    ApiKeyPermiso.eliminacion => 'Eliminación',
    ApiKeyPermiso.administracion => 'Administración',
  };

  String get descripcion => switch (this) {
    ApiKeyPermiso.lectura =>
      'Consultar clientes, productos, cotizaciones, ingresos y gastos.',
    ApiKeyPermiso.escritura =>
      'Crear y editar clientes, productos, cotizaciones, ingresos, gastos y recordatorios.',
    ApiKeyPermiso.eliminacion =>
      'Eliminar registros de forma permanente. Actívalo solo si lo necesitas.',
    ApiKeyPermiso.administracion =>
      'Editar datos de la empresa, invitar miembros y cambiar roles. Solo administradores.',
  };

  static ApiKeyPermiso? parse(String value) {
    for (final permiso in ApiKeyPermiso.values) {
      if (permiso.key == value) return permiso;
    }
    return null;
  }
}

class ApiKeyInfo {
  ApiKeyInfo({
    required this.id,
    required this.nombre,
    required this.prefijo,
    required this.permisos,
    required this.usos,
    required this.createdAt,
    this.ultimoUsoAt,
    this.expiraAt,
    this.revocadaAt,
  });

  final String id;
  final String nombre;
  final String prefijo;
  final List<ApiKeyPermiso> permisos;
  final int usos;
  final DateTime createdAt;
  final DateTime? ultimoUsoAt;
  final DateTime? expiraAt;
  final DateTime? revocadaAt;

  bool get revocada => revocadaAt != null;
  bool get expirada =>
      expiraAt != null && expiraAt!.isBefore(DateTime.now().toUtc());
  bool get activa => !revocada && !expirada;

  factory ApiKeyInfo.fromJson(Map<String, dynamic> json) {
    DateTime? date(Object? value) =>
        value == null ? null : DateTime.tryParse(value.toString());
    return ApiKeyInfo(
      id: json['id'].toString(),
      nombre: (json['nombre'] ?? '').toString(),
      prefijo: (json['prefijo'] ?? '').toString(),
      permisos: ((json['permisos'] as List?) ?? const [])
          .map((item) => ApiKeyPermisoX.parse(item.toString()))
          .whereType<ApiKeyPermiso>()
          .toList(growable: false),
      usos: (json['usos'] as num?)?.toInt() ?? 0,
      createdAt: date(json['created_at']) ?? DateTime.now(),
      ultimoUsoAt: date(json['ultimo_uso_at']),
      expiraAt: date(json['expira_at']),
      revocadaAt: date(json['revocada_at']),
    );
  }
}

/// Resultado de crear una llave: el texto completo solo existe aquí.
class CreatedApiKey {
  CreatedApiKey({required this.info, required this.apiKey});

  final ApiKeyInfo info;
  final String apiKey;
}

class ApiKeysRepository {
  ApiKeysRepository(this._client);

  final SupabaseClient _client;

  /// URL pública del servidor MCP (Edge Function `cotimax-mcp`).
  static String get mcpUrl =>
      '${BackendConfig.supabaseUrl}/functions/v1/cotimax-mcp';

  Future<List<ApiKeyInfo>> list() async {
    final response = await _client.rpc('list_api_keys');
    return ((response as List?) ?? const [])
        .map((row) => ApiKeyInfo.fromJson(Map<String, dynamic>.from(row)))
        .toList(growable: false);
  }

  Future<CreatedApiKey> create({
    required String nombre,
    required List<ApiKeyPermiso> permisos,
    int? expiraDias,
  }) async {
    final response = await _client.rpc(
      'create_api_key',
      params: {
        'p_nombre': nombre,
        'p_permisos': permisos.map((p) => p.key).toList(),
        'p_expira_dias': expiraDias,
      },
    );
    final json = Map<String, dynamic>.from(response as Map);
    return CreatedApiKey(
      apiKey: json['api_key'].toString(),
      info: ApiKeyInfo.fromJson({
        ...json,
        'usos': 0,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      }),
    );
  }

  Future<void> revoke(String id) async {
    await _client.rpc('revoke_api_key', params: {'p_id': id});
  }
}

final apiKeysRepositoryProvider = Provider<ApiKeysRepository>((ref) {
  return ApiKeysRepository(ref.watch(supabaseClientProvider));
});
