// lib/features/search/presentation/widgets/filter_dropdown.dart

import 'package:flutter/material.dart';
import 'package:tabuapp/features/search/data/services/ibge_service.dart';

/// Widget de dropdown para filtros de localização (estado, cidade, bairro).
///
/// Responsabilidade: Exibir e capturar seleção de filtros em cascata.
/// Carrega estados e cidades via [IbgeService] e notifica via [onApply].
/// Completamente desacoplado do BLoC — comunica via [onApply].
class FilterDropdown extends StatefulWidget {
  /// Serviço IBGE para buscar estados e cidades.
  final IbgeService ibgeService;

  /// Lista de bairros disponíveis para a cidade selecionada (opcional).
  final List<String>? bairros;

  /// Estado atualmente selecionado (para sincronizar com o BLoC).
  final String? selectedEstado;

  /// Cidade atualmente selecionada.
  final String? selectedCidade;

  /// Bairro atualmente selecionado.
  final String? selectedBairro;

  /// Callback ao aplicar os filtros selecionados.
  final void Function({
    String? estadoSigla,
    String? cidadeNome,
    String? bairro,
  }) onApply;

  const FilterDropdown({
    super.key,
    required this.ibgeService,
    required this.onApply,
    this.bairros,
    this.selectedEstado,
    this.selectedCidade,
    this.selectedBairro,
  });

  @override
  State<FilterDropdown> createState() => _FilterDropdownState();
}

class _FilterDropdownState extends State<FilterDropdown> {
  // ── Seleções ────────────────────────────────────────────────────────────

  String? _estadoSigla;
  String? _cidadeNome;
  String? _bairro;

  // ── Dados carregados da API IBGE ─────────────────────────────────────────

  List<EstadoIbge> _estados = [];
  List<CidadeIbge> _cidades = [];

  // ── Estado de carregamento/erro ──────────────────────────────────────────

  bool _loadingEstados = false;
  bool _loadingCidades = false;
  String? _errorEstados;
  String? _errorCidades;

  // ── Lifecycle ────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _estadoSigla = widget.selectedEstado;
    _cidadeNome = widget.selectedCidade;
    _bairro = widget.selectedBairro;

    _loadEstados();

    if (_estadoSigla != null) {
      _loadCidades(_estadoSigla!);
    }
  }

  @override
  void didUpdateWidget(FilterDropdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedEstado != oldWidget.selectedEstado) {
      _estadoSigla = widget.selectedEstado;
    }
    if (widget.selectedCidade != oldWidget.selectedCidade) {
      _cidadeNome = widget.selectedCidade;
    }
    if (widget.selectedBairro != oldWidget.selectedBairro) {
      _bairro = widget.selectedBairro;
    }
  }

  // ── Carregamento ─────────────────────────────────────────────────────────

  Future<void> _loadEstados() async {
    if (!mounted) return;
    setState(() {
      _loadingEstados = true;
      _errorEstados = null;
    });

    try {
      final estados = await widget.ibgeService.fetchEstados();
      if (!mounted) return;
      setState(() => _estados = estados);
    } on IbgeServiceException catch (e) {
      if (!mounted) return;
      setState(() => _errorEstados = 'Erro ao carregar estados: ${e.message}');
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorEstados = 'Erro ao carregar estados.');
    } finally {
      if (mounted) setState(() => _loadingEstados = false);
    }
  }

  Future<void> _loadCidades(String uf) async {
    if (!mounted) return;
    setState(() {
      _loadingCidades = true;
      _errorCidades = null;
      _cidades = [];
    });

    try {
      final cidades = await widget.ibgeService.fetchCidades(uf);
      if (!mounted) return;
      setState(() => _cidades = cidades);
    } on IbgeServiceException catch (e) {
      if (!mounted) return;
      setState(() => _errorCidades = 'Erro ao carregar cidades: ${e.message}');
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorCidades = 'Erro ao carregar cidades.');
    } finally {
      if (mounted) setState(() => _loadingCidades = false);
    }
  }

  // ── Build ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // ── Dropdown Estado ──────────────────────────────────────────────
        if (_loadingEstados)
          _LoadingField(label: 'Estado')
        else if (_errorEstados != null)
          _ErrorField(
            label: 'Estado',
            message: _errorEstados!,
            onRetry: _loadEstados,
          )
        else
          _buildEstadoDropdown(),

        const SizedBox(height: 8),

        // ── Dropdown Cidade ──────────────────────────────────────────────
        if (_estadoSigla != null && _loadingCidades)
          _LoadingField(label: 'Cidade')
        else if (_errorCidades != null)
          _ErrorField(
            label: 'Cidade',
            message: _errorCidades!,
            onRetry: () => _loadCidades(_estadoSigla!),
          )
        else
          _buildCidadeDropdown(),

        // ── Dropdown Bairro (opcional) ───────────────────────────────────
        if (widget.bairros != null && widget.bairros!.isNotEmpty) ...[
          const SizedBox(height: 8),
          _buildBairroDropdown(),
        ],

        const SizedBox(height: 16),

        // ── Botões ───────────────────────────────────────────────────────
        _buildActionButtons(),
      ],
    );
  }

  Widget _buildEstadoDropdown() {
    return _buildDropdown<EstadoIbge>(
      label: 'Estado',
      value: _estadoSigla != null
          ? _estados.where((e) => e.sigla == _estadoSigla).firstOrNull
          : null,
      items: _estados,
      itemLabel: (e) => '${e.sigla} — ${e.nome}',
      onChanged: (estado) {
        setState(() {
          _estadoSigla = estado?.sigla;
          _cidadeNome = null;
          _bairro = null;
          _cidades = [];
        });
        if (estado != null) {
          _loadCidades(estado.sigla);
        }
      },
    );
  }

  Widget _buildCidadeDropdown() {
    return _buildDropdown<CidadeIbge>(
      label: 'Cidade',
      value: _cidadeNome != null
          ? _cidades.where((c) => c.nome == _cidadeNome).firstOrNull
          : null,
      items: _cidades,
      itemLabel: (c) => c.nome,
      onChanged: _estadoSigla == null
          ? null
          : (cidade) {
              setState(() {
                _cidadeNome = cidade?.nome;
                _bairro = null;
              });
            },
      enabled: _estadoSigla != null && _cidades.isNotEmpty,
    );
  }

  Widget _buildBairroDropdown() {
    return _buildDropdown<String>(
      label: 'Bairro',
      value: _bairro,
      items: widget.bairros!,
      itemLabel: (b) => b,
      onChanged: _cidadeNome == null
          ? null
          : (value) => setState(() => _bairro = value),
      enabled: _cidadeNome != null,
    );
  }

  Widget _buildActionButtons() {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: () {
              setState(() {
                _estadoSigla = null;
                _cidadeNome = null;
                _bairro = null;
                _cidades = [];
              });
              widget.onApply(
                estadoSigla: null,
                cidadeNome: null,
                bairro: null,
              );
            },
            child: const Text('Limpar'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: ElevatedButton(
            onPressed: () => widget.onApply(
              estadoSigla: _estadoSigla,
              cidadeNome: _cidadeNome,
              bairro: _bairro,
            ),
            child: const Text('Aplicar'),
          ),
        ),
      ],
    );
  }

  Widget _buildDropdown<T>({
    required String label,
    required T? value,
    required List<T> items,
    required String Function(T) itemLabel,
    required ValueChanged<T?>? onChanged,
    bool enabled = true,
  }) {
    return DropdownButtonFormField<T>(
      value: value,
      decoration: InputDecoration(
        labelText: label,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        enabled: enabled,
      ),
      items: [
        DropdownMenuItem<T>(
          value: null,
          child: Text(
            'Todos',
            style: TextStyle(color: Colors.grey.shade600),
          ),
        ),
        ...items.map(
          (item) => DropdownMenuItem<T>(
            value: item,
            child: Text(itemLabel(item)),
          ),
        ),
      ],
      onChanged: enabled ? onChanged : null,
    );
  }
}

// ── Widgets auxiliares ───────────────────────────────────────────────────────

class _LoadingField extends StatelessWidget {
  final String label;
  const _LoadingField({required this.label});

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
      child: Row(
        children: [
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 8),
          Text(
            'Carregando...',
            style: TextStyle(color: Colors.grey.shade600, fontSize: 14),
          ),
        ],
      ),
    );
  }
}

class _ErrorField extends StatelessWidget {
  final String label;
  final String message;
  final VoidCallback onRetry;

  const _ErrorField({
    required this.label,
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide:
              BorderSide(color: Theme.of(context).colorScheme.error),
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline,
              size: 16, color: Theme.of(context).colorScheme.error),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontSize: 12,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            onPressed: onRetry,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('Tentar novamente', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }
}