import 'package:cotimax/core/constants/app_colors.dart';
import 'package:cotimax/core/localization/app_localization.dart';
import 'package:cotimax/features/configuracion/application/configuracion_controller.dart';
import 'package:cotimax/features/integraciones/data/api_keys_repository.dart';
import 'package:cotimax/shared/enums/app_enums.dart';
import 'package:cotimax/shared/widgets/cotimax_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Configuración > Integraciones: conexión MCP para Muse y gestión de API keys.
class ApiKeysSection extends ConsumerStatefulWidget {
  const ApiKeysSection({super.key});

  @override
  ConsumerState<ApiKeysSection> createState() => _ApiKeysSectionState();
}

class _ApiKeysSectionState extends ConsumerState<ApiKeysSection> {
  late Future<List<ApiKeyInfo>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<ApiKeyInfo>> _load() =>
      ref.read(apiKeysRepositoryProvider).list();

  void _reload() => setState(() => _future = _load());

  Future<void> _copy(String text, String message) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) ToastHelper.showSuccess(context, message);
  }

  Future<void> _create() async {
    final isAdmin =
        ref.read(usuarioActualControllerProvider).value?.rol == UserRole.admin;
    final created = await showCotimaxDialog<CreatedApiKey>(
      context: context,
      builder: (_) => _CreateApiKeyDialog(canUseAdmin: isAdmin),
    );
    if (created == null || !mounted) return;
    _reload();
    await showCotimaxDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ShowApiKeyDialog(created: created),
    );
  }

  Future<void> _revoke(ApiKeyInfo key) async {
    final confirmed = await showCotimaxDialog<bool>(
      context: context,
      builder: (_) => ConfirmDialog(
        title: 'Revocar API key',
        message:
            '"${key.nombre}" dejará de funcionar de inmediato. Cualquier agente que la use (por ejemplo Muse) perderá acceso a Cotimax.',
        onConfirmAsync: () async {
          try {
            await ref.read(apiKeysRepositoryProvider).revoke(key.id);
          } catch (error) {
            if (mounted) {
              ToastHelper.showError(
                context,
                buildActionErrorMessage(error, 'No se pudo revocar la llave.'),
              );
            }
            rethrow;
          }
        },
      ),
    );
    if (confirmed == true && mounted) {
      ToastHelper.showSuccess(context, 'API key revocada.');
      _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final mcpUrl = ApiKeysRepository.mcpUrl;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionCard(
          title: 'Conectar con Muse (MCP)',
          titleIcon: Icons.hub_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                trText(
                  'Muse u otro agente compatible con MCP puede crear cotizaciones, clientes, productos, ingresos y gastos directamente, sin navegar la app. Agrega un conector MCP con esta URL y una API key.',
                ),
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 14,
                  height: 1.5,
                ),
              ),
              SizedBox(height: 16),
              _CopyField(
                label: 'URL del servidor MCP',
                value: mcpUrl,
                onCopy: () => _copy(mcpUrl, 'URL copiada.'),
              ),
              SizedBox(height: 10),
              _CopyField(
                label: 'Encabezado de autenticación',
                value: 'Authorization: Bearer <tu API key>',
                onCopy: () => _copy(
                  'Authorization: Bearer ',
                  'Encabezado copiado. Pega tu API key después de "Bearer ".',
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: 16),
        SectionCard(
          title: 'API keys',
          titleIcon: Icons.key_outlined,
          trailing: ElevatedButton.icon(
            onPressed: _create,
            icon: Icon(Icons.add_rounded, size: 18),
            label: Text(trText('Generar API key')),
          ),
          child: FutureBuilder<List<ApiKeyInfo>>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return LoadingStateWidget();
              }
              if (snapshot.hasError) {
                return ErrorStateWidget(
                  message:
                      'No se pudieron cargar las API keys. Verifica que la migración 0052 esté aplicada en Supabase.',
                  details: snapshot.error.toString(),
                  onRetry: _reload,
                );
              }
              final keys = snapshot.data ?? const <ApiKeyInfo>[];
              if (keys.isEmpty) {
                return EmptyStateWidget(
                  title: 'Aún no tienes API keys',
                  subtitle:
                      'Genera una para conectar Muse. Cada llave actúa con tus permisos dentro de esta empresa.',
                );
              }
              return Column(
                children: [
                  for (var i = 0; i < keys.length; i++) ...[
                    if (i > 0) Container(height: 1, color: AppColors.border),
                    _ApiKeyRow(
                      info: keys[i],
                      onRevoke: keys[i].activa ? () => _revoke(keys[i]) : null,
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _CopyField extends StatelessWidget {
  const _CopyField({
    required this.label,
    required this.value,
    required this.onCopy,
  });

  final String label;
  final String value;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    return MusePanel(
      padding: EdgeInsets.fromLTRB(16, 10, 8, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trText(label),
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                SizedBox(height: 4),
                SelectableText(
                  value,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 13,
                    fontFamily: 'monospace',
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: trText('Copiar'),
            onPressed: onCopy,
            icon: Icon(Icons.copy_rounded, size: 18),
          ),
        ],
      ),
    );
  }
}

String _formatDate(DateTime? value) {
  if (value == null) return '—';
  final local = value.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(local.day)}/${two(local.month)}/${local.year} ${two(local.hour)}:${two(local.minute)}';
}

class _ApiKeyRow extends StatelessWidget {
  const _ApiKeyRow({required this.info, this.onRevoke});

  final ApiKeyInfo info;
  final VoidCallback? onRevoke;

  @override
  Widget build(BuildContext context) {
    final (statusLabel, statusColor) = info.revocada
        ? ('Revocada', AppColors.textSecondary)
        : info.expirada
        ? ('Expirada', AppColors.warning)
        : ('Activa', AppColors.success);

    return Padding(
      padding: EdgeInsets.symmetric(vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.muted,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: Icon(
              Icons.key_rounded,
              size: 18,
              color: info.activa ? AppColors.textPrimary : AppColors.textMuted,
            ),
          ),
          SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      info.nombre,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        trText(statusLabel),
                        style: TextStyle(
                          color: statusColor,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 4),
                Text(
                  '${info.prefijo}••••••••  ·  ${trText('Creada')} ${_formatDate(info.createdAt)}'
                  '  ·  ${trText('Último uso')} ${_formatDate(info.ultimoUsoAt)}'
                  '  ·  ${info.usos} ${trText('llamadas')}'
                  '${info.expiraAt != null ? '  ·  ${trText('Expira')} ${_formatDate(info.expiraAt)}' : ''}',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                  ),
                ),
                SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final permiso in info.permisos)
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.muted,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          trText(permiso.label),
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (onRevoke != null)
            TextButton(onPressed: onRevoke, child: Text(trText('Revocar'))),
        ],
      ),
    );
  }
}

class _CreateApiKeyDialog extends ConsumerStatefulWidget {
  const _CreateApiKeyDialog({required this.canUseAdmin});

  final bool canUseAdmin;

  @override
  ConsumerState<_CreateApiKeyDialog> createState() =>
      _CreateApiKeyDialogState();
}

class _CreateApiKeyDialogState extends ConsumerState<_CreateApiKeyDialog> {
  final _nombreController = TextEditingController(text: 'Muse');
  final Set<ApiKeyPermiso> _permisos = {
    ApiKeyPermiso.lectura,
    ApiKeyPermiso.escritura,
  };
  int? _expiraDias;
  bool _saving = false;

  @override
  void dispose() {
    _nombreController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final nombre = _nombreController.text.trim();
    if (nombre.isEmpty) {
      ToastHelper.showWarning(context, 'Escribe un nombre para la llave.');
      return;
    }
    setState(() => _saving = true);
    try {
      final created = await ref
          .read(apiKeysRepositoryProvider)
          .create(
            nombre: nombre,
            permisos: ApiKeyPermiso.values.where(_permisos.contains).toList(),
            expiraDias: _expiraDias,
          );
      if (mounted) Navigator.of(context).pop(created);
    } catch (error) {
      if (mounted) {
        setState(() => _saving = false);
        ToastHelper.showError(
          context,
          buildActionErrorMessage(error, 'No se pudo generar la API key.'),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(trText('Generar API key')),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FormFieldWrapper(
                label: 'Nombre',
                child: TextField(
                  controller: _nombreController,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: trText('Ej. Muse, Zapier, Asistente de ventas'),
                  ),
                ),
              ),
              SizedBox(height: 18),
              Text(
                trText('Permisos'),
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              SizedBox(height: 6),
              for (final permiso in ApiKeyPermiso.values)
                _PermisoTile(
                  permiso: permiso,
                  selected: _permisos.contains(permiso),
                  enabled:
                      permiso != ApiKeyPermiso.lectura &&
                      (permiso != ApiKeyPermiso.administracion ||
                          widget.canUseAdmin),
                  onChanged: (value) => setState(() {
                    value ? _permisos.add(permiso) : _permisos.remove(permiso);
                  }),
                ),
              SizedBox(height: 14),
              FormFieldWrapper(
                label: 'Expiración',
                child: DropdownButtonFormField<int?>(
                  initialValue: _expiraDias,
                  dropdownColor: AppColors.muted,
                  elevation: 0,
                  borderRadius: cotimaxMenuBorderRadius,
                  icon: cotimaxDropdownIcon,
                  style: cotimaxDropdownTextStyle,
                  decoration: cotimaxDropdownDecoration(),
                  items: [
                    DropdownMenuItem(value: null, child: Text(trText('Nunca'))),
                    DropdownMenuItem(value: 30, child: Text(trText('30 días'))),
                    DropdownMenuItem(value: 90, child: Text(trText('90 días'))),
                    DropdownMenuItem(value: 365, child: Text(trText('1 año'))),
                  ],
                  onChanged: (value) => setState(() => _expiraDias = value),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: Text(trText('Cancelar')),
        ),
        ElevatedButton(
          onPressed: _saving ? null : _submit,
          child: _saving
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(trText('Generar')),
        ),
      ],
    );
  }
}

class _PermisoTile extends StatelessWidget {
  const _PermisoTile({
    required this.permiso,
    required this.selected,
    required this.enabled,
    required this.onChanged,
  });

  final ApiKeyPermiso permiso;
  final bool selected;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trText(permiso.label),
                  style: TextStyle(
                    color: enabled || selected
                        ? AppColors.textPrimary
                        : AppColors.textMuted,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  trText(permiso.descripcion),
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: 12),
          CotimaxSwitch(value: selected, onChanged: enabled ? onChanged : null),
        ],
      ),
    );
  }
}

class _ShowApiKeyDialog extends StatelessWidget {
  const _ShowApiKeyDialog({required this.created});

  final CreatedApiKey created;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(trText('Copia tu API key')),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MusePanel(
              tone: MusePanelTone.error,
              child: Text(
                trText(
                  'Por seguridad solo se muestra esta vez. Guárdala en un lugar seguro; si la pierdes, revócala y genera otra.',
                ),
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
            ),
            SizedBox(height: 14),
            _CopyField(
              label: created.info.nombre,
              value: created.apiKey,
              onCopy: () async {
                await Clipboard.setData(ClipboardData(text: created.apiKey));
                if (context.mounted) {
                  ToastHelper.showSuccess(context, 'API key copiada.');
                }
              },
            ),
            SizedBox(height: 10),
            _CopyField(
              label: 'URL del servidor MCP',
              value: ApiKeysRepository.mcpUrl,
              onCopy: () async {
                await Clipboard.setData(
                  ClipboardData(text: ApiKeysRepository.mcpUrl),
                );
                if (context.mounted) {
                  ToastHelper.showSuccess(context, 'URL copiada.');
                }
              },
            ),
          ],
        ),
      ),
      actions: [
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(trText('Ya la guardé')),
        ),
      ],
    );
  }
}
