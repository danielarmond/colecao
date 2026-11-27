import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../livingdex/catalogo.dart';
import '../../livingdex/exportacao_dex.dart';
import '../../providers.dart';
import 'carga_prints_page.dart';
import '../backup_page.dart';
import 'estatisticas_dex_page.dart';
import 'miniatura.dart';
import 'tipo_chip.dart';
import 'validacao_page.dart';
import 'pokemon_dex_page.dart';

/// LivingDex: as caixas do HOME (grade 6 × 5, regular à esquerda e shiny à
/// direita, duas caixas por tela) ou todos em lista na ordem da Pokédex.
/// Abre nas caixas; vindo de um filtro (estatísticas), abre na lista.
class LivingDexPage extends ConsumerStatefulWidget {
  const LivingDexPage({super.key, this.filtroInicial});

  /// Abre a lista já filtrada (ex.: vindo das estatísticas).
  final FiltroDex? filtroInicial;

  @override
  ConsumerState<LivingDexPage> createState() => _LivingDexPageState();
}

class _LivingDexPageState extends ConsumerState<LivingDexPage> {
  late FiltroDex _filtro = widget.filtroInicial ?? const FiltroDex();
  late bool _caixas = widget.filtroInicial == null;
  int _caixaAtual = 0;

  @override
  Widget build(BuildContext context) {
    final catalogo = ref.watch(catalogoDexProvider);
    final tenho = ref.watch(dexTenhoProvider).value ?? const <String>{};
    final ajustes = ref.watch(dexAjustesProvider).value ?? const <int, bool>{};
    final pendencias = ref.watch(dexPendenciasProvider).value?.length ?? 0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('LivingDex'),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Carregar prints do HOME',
            icon: Badge(
              isLabelVisible: pendencias > 0,
              label: Text('$pendencias'),
              child: const Icon(Icons.add_photo_alternate_outlined),
            ),
            onSelected: (op) => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => op == 'validar'
                    ? const ValidacaoPage()
                    : const CargaPrintsPage(),
              ),
            ),
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'carregar',
                child: ListTile(
                  leading: Icon(Icons.add_photo_alternate_outlined),
                  title: Text('Carregar prints'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              PopupMenuItem(
                value: 'validar',
                child: ListTile(
                  leading: const Icon(Icons.pending_actions),
                  title: Text('Aguardando validação ($pendencias)'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
          IconButton(
            tooltip: _caixas ? 'Ver em lista' : 'Ver em caixas',
            icon: Icon(_caixas ? Icons.view_list : Icons.grid_view),
            // A grade volta na caixa em que você estava.
            onPressed: () => setState(() => _caixas = !_caixas),
          ),
          PopupMenuButton<String>(
            onSelected: (op) async {
              switch (op) {
                case 'estatisticas':
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const EstatisticasDexPage(),
                    ),
                  );
                case 'exportar':
                  await _exportar();
                case 'backup':
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const BackupPage()),
                  );
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'estatisticas',
                child: ListTile(
                  leading: Icon(Icons.insights_outlined),
                  title: Text('Estatísticas'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              PopupMenuItem(
                value: 'exportar',
                child: ListTile(
                  leading: Icon(Icons.table_view),
                  title: Text('Exportar planilha (.csv)'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              PopupMenuItem(
                value: 'backup',
                child: ListTile(
                  leading: Icon(Icons.backup_outlined),
                  title: Text('Backup completo'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
        ],
      ),
      body: catalogo.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Erro ao abrir o catálogo: $e')),
        data: (cat) {
          final regular =
              progressoDex(cat, shiny: false, tenho: tenho, ajustes: ajustes);
          final shiny =
              progressoDex(cat, shiny: true, tenho: tenho, ajustes: ajustes);
          return Column(
            children: [
              _Progresso(regular: regular, shiny: shiny),
              Expanded(
                child: _caixas
                    ? _VisaoCaixas(
                        catalogo: cat,
                        tenho: tenho,
                        ajustes: ajustes,
                        inicial: _caixaAtual,
                        onPagina: (i) => setState(() => _caixaAtual = i),
                        onAbrir: _abrir,
                      )
                    : _VisaoLista(
                        catalogo: cat,
                        filtro: _filtro,
                        tenho: tenho,
                        ajustes: ajustes,
                        onFiltro: (f) => setState(() => _filtro = f),
                        onAbrir: _abrir,
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Planilha com a LivingDex inteira (regular e shiny), para abrir no
  /// Sheets/Excel e filtrar o que falta.
  Future<void> _exportar() async {
    final cat = ref.read(catalogoDexProvider).value;
    if (cat == null) return;
    final csv = gerarCsvDex(
      cat,
      tenho: ref.read(dexTenhoProvider).value ?? const <String>{},
      ajustes: ref.read(dexAjustesProvider).value ?? const <int, bool>{},
    );
    // BOM para o Excel reconhecer acentos.
    final bytes = utf8.encode('\uFEFF$csv');
    final carimbo = DateFormat('yyyy-MM-dd_HHmm').format(DateTime.now());
    final destino = await FilePicker.saveFile(
      dialogTitle: 'Exportar LivingDex',
      fileName: 'livingdex_$carimbo.csv',
      bytes: Uint8List.fromList(bytes),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          destino == null ? 'Exportação cancelada.' : 'LivingDex exportada.',
        ),
      ),
    );
  }

  void _abrir(PokemonDex p) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => PokemonDexPage(pokemon: p)),
    );
  }
}

class _Progresso extends StatelessWidget {
  const _Progresso({required this.regular, required this.shiny});

  final ({int tenho, int total}) regular;
  final ({int tenho, int total}) shiny;

  @override
  Widget build(BuildContext context) {
    Widget barra(String rotulo, ({int tenho, int total}) p, IconData icone) {
      final texto = Theme.of(context).textTheme;
      return Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icone, size: 16),
                const SizedBox(width: 4),
                Text(rotulo, style: texto.labelLarge),
                const Spacer(),
                Text('${p.tenho} de ${p.total}', style: texto.labelLarge),
              ],
            ),
            const SizedBox(height: 4),
            LinearProgressIndicator(
              value: p.total == 0 ? 0 : p.tenho / p.total,
              minHeight: 6,
              borderRadius: BorderRadius.circular(3),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        children: [
          barra('Regular', regular, Icons.catching_pokemon),
          const SizedBox(width: 20),
          barra('Shiny', shiny, Icons.auto_awesome),
        ],
      ),
    );
  }
}

// ----------------------------------------------------------------- lista

class _VisaoLista extends ConsumerWidget {
  const _VisaoLista({
    required this.catalogo,
    required this.filtro,
    required this.tenho,
    required this.ajustes,
    required this.onFiltro,
    required this.onAbrir,
  });

  final CatalogoDex catalogo;
  final FiltroDex filtro;
  final Set<String> tenho;
  final Map<int, bool> ajustes;
  final ValueChanged<FiltroDex> onFiltro;
  final ValueChanged<PokemonDex> onAbrir;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lista =
        filtrarDex(catalogo, filtro, tenho: tenho, ajustes: ajustes);
    final shiny = filtro.shiny;
    final cores = Theme.of(context).colorScheme;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Regular')),
                  ButtonSegment(value: true, label: Text('Shiny')),
                ],
                selected: {shiny},
                showSelectedIcon: false,
                onSelectionChanged: (s) =>
                    onFiltro(filtro.copiar(shiny: s.first)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: 'Nome ou número',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                  ),
                  onChanged: (t) => onFiltro(filtro.copiar(busca: t)),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            children: [
              for (final (posse, rotulo) in const [
                (PosseDex.todos, 'Todos'),
                (PosseDex.tenho, 'Tenho'),
                (PosseDex.falta, 'Falta'),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(rotulo),
                    selected: filtro.posse == posse,
                    onSelected: (_) => onFiltro(filtro.copiar(posse: posse)),
                  ),
                ),
              const SizedBox(width: 6),
              _Escolha<String>(
                rotulo: 'Tipo',
                valor: filtro.tipo,
                opcoes: [for (final t in catalogo.tipos) (t, t)],
                icone: (t) => TipoChip(t),
                onChanged: (t) => onFiltro(filtro.copiar(tipo: () => t)),
              ),
              const SizedBox(width: 6),
              _Escolha<int>(
                rotulo: 'Geração',
                valor: filtro.geracao,
                opcoes: [for (final (g, _, _) in geracoes) (g, nomeGeracao(g))],
                onChanged: (g) => onFiltro(filtro.copiar(geracao: () => g)),
              ),
              const SizedBox(width: 6),
              _Escolha<JogoDex>(
                rotulo: filtro.capturavel && filtro.jogo != null
                    ? 'Capturável em'
                    : 'Encontrado em',
                valor: filtro.jogo,
                opcoes: [for (final j in JogoDex.values) (j, j.rotulo)],
                onChanged: (j) => onFiltro(
                  filtro.copiar(jogo: () => j, capturavel: false),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: lista.isEmpty
              ? const Center(child: Text('Nenhum Pokémon neste filtro.'))
              : ListView.builder(
                  itemCount: lista.length,
                  itemExtent: 68,
                  itemBuilder: (context, i) {
                    final p = lista[i];
                    final bloqueado = shiny && shinyBloqueado(p, ajustes);
                    final meu = tenho.contains(chaveDex(p.id, shiny: shiny));
                    return ListTile(
                      onTap: () => onAbrir(p),
                      leading: MiniaturaDex(
                        pokemon: p,
                        shiny: shiny,
                        tenho: meu,
                      ),
                      title: Text(
                        p.nome,
                        style: bloqueado
                            ? TextStyle(color: cores.outline)
                            : null,
                      ),
                      subtitle: bloqueado
                          ? Text('${p.numero} · Shiny não disponível')
                          : Row(
                              children: [
                                Text('${p.numero}  '),
                                Flexible(child: TiposDex(p.tipos)),
                              ],
                            ),
                      trailing: bloqueado
                          ? Icon(Icons.block, color: cores.outline)
                          : IconButton(
                              tooltip: meu ? 'Tenho' : 'Falta',
                              icon: Icon(
                                meu
                                    ? Icons.check_circle
                                    : Icons.radio_button_unchecked,
                                color: meu ? cores.primary : cores.outline,
                              ),
                              onPressed: () => ref
                                  .read(repositorioDexProvider)
                                  .definirTenho(p.id, shiny: shiny, tenho: !meu),
                            ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// Chip que abre uma lista de opções (com "Todos" para limpar).
class _Escolha<T> extends StatelessWidget {
  const _Escolha({
    required this.rotulo,
    required this.valor,
    required this.opcoes,
    required this.onChanged,
    this.icone,
  });

  final String rotulo;
  final T? valor;
  final List<(T, String)> opcoes;
  final ValueChanged<T?> onChanged;

  /// Mostra a opção como um widget (ex.: selo do tipo) no lugar do texto.
  final Widget Function(T)? icone;

  @override
  Widget build(BuildContext context) {
    String? atual;
    for (final (v, r) in opcoes) {
      if (v == valor) atual = r;
    }
    return InputChip(
      label: Text(atual == null ? rotulo : '$rotulo: $atual'),
      selected: valor != null,
      showCheckmark: false,
      avatar: const Icon(Icons.arrow_drop_down),
      onDeleted: valor == null ? null : () => onChanged(null),
      onPressed: () async {
        final escolhido = await showModalBottomSheet<(T?,)>(
          context: context,
          showDragHandle: true,
          builder: (ctx) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  title: const Text('Todos'),
                  onTap: () => Navigator.pop(ctx, (null,)),
                ),
                for (final (v, r) in opcoes)
                  ListTile(
                    title: icone == null
                        ? Text(r)
                        : Align(
                            alignment: Alignment.centerLeft,
                            child: icone!(v),
                          ),
                    selected: v == valor,
                    onTap: () => Navigator.pop(ctx, (v,)),
                  ),
              ],
            ),
          ),
        );
        if (escolhido != null) onChanged(escolhido.$1);
      },
    );
  }
}

// ---------------------------------------------------------------- caixas

/// Caixas em rolagem vertical, duas por tela. As setas pulam de duas em duas
/// e o título abre a lista de caixas.
class _VisaoCaixas extends StatefulWidget {
  const _VisaoCaixas({
    required this.catalogo,
    required this.tenho,
    required this.ajustes,
    required this.inicial,
    required this.onPagina,
    required this.onAbrir,
  });

  final CatalogoDex catalogo;
  final Set<String> tenho;
  final Map<int, bool> ajustes;

  /// Caixa que aparece no topo ao abrir.
  final int inicial;
  final ValueChanged<int> onPagina;
  final ValueChanged<PokemonDex> onAbrir;

  @override
  State<_VisaoCaixas> createState() => _VisaoCaixasState();
}

class _VisaoCaixasState extends State<_VisaoCaixas> {
  final _rolagem = ScrollController();
  late int _atual = widget.inicial;
  double _altura = 0;
  bool _posicionado = false;

  @override
  void initState() {
    super.initState();
    _rolagem.addListener(_aoRolar);
  }

  @override
  void dispose() {
    _rolagem.dispose();
    super.dispose();
  }

  void _aoRolar() {
    if (_altura <= 0) return;
    final total = widget.catalogo.caixas.length;
    final i = (_rolagem.offset / _altura).round().clamp(0, total - 1);
    if (i != _atual) {
      setState(() => _atual = i);
      widget.onPagina(i);
    }
  }

  void _irPara(int i) {
    final total = widget.catalogo.caixas.length;
    final alvo = i.clamp(0, total - 1);
    if (_rolagem.hasClients && _altura > 0) {
      final max = _rolagem.position.maxScrollExtent;
      final destino = alvo * _altura;
      _rolagem.jumpTo(destino > max ? max : destino);
    }
    setState(() => _atual = alvo);
    widget.onPagina(alvo);
  }

  @override
  Widget build(BuildContext context) {
    final caixas = widget.catalogo.caixas;
    final texto = Theme.of(context).textTheme;
    final ultima = (_atual + 1).clamp(0, caixas.length - 1);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Duas caixas antes',
                icon: const Icon(Icons.keyboard_double_arrow_up),
                onPressed: _atual > 0 ? () => _irPara(_atual - 2) : null,
              ),
              Expanded(
                child: TextButton(
                  onPressed: () async {
                    final i = await showModalBottomSheet<int>(
                      context: context,
                      showDragHandle: true,
                      builder: (ctx) => ListView.builder(
                        itemCount: caixas.length,
                        itemBuilder: (_, i) => ListTile(
                          title: Text(caixas[i].nome),
                          trailing: Text('${i + 1}'),
                          selected: i == _atual,
                          onTap: () => Navigator.pop(ctx, i),
                        ),
                      ),
                    );
                    if (i != null) _irPara(i);
                  },
                  child: Text(
                    'Caixas ${_atual + 1}-${ultima + 1} de ${caixas.length}',
                    style: texto.titleMedium,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Duas caixas depois',
                icon: const Icon(Icons.keyboard_double_arrow_down),
                onPressed: _atual < caixas.length - 2
                    ? () => _irPara(_atual + 2)
                    : null,
              ),
            ],
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, limites) {
              // Duas caixas por tela; no mínimo 200 px por caixa.
              final altura = limites.maxHeight / 2 < 200
                  ? 200.0
                  : limites.maxHeight / 2;
              _altura = altura;
              if (!_posicionado) {
                _posicionado = true;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && widget.inicial > 0) _irPara(widget.inicial);
                });
              }
              return ListView.builder(
                controller: _rolagem,
                itemCount: caixas.length,
                itemExtent: altura,
                itemBuilder: (context, c) => _Caixa(
                  caixa: caixas[c],
                  tenho: widget.tenho,
                  ajustes: widget.ajustes,
                  onAbrir: widget.onAbrir,
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Uma caixa: nome e grade 6 × 5 com células que cabem na altura dada.
class _Caixa extends StatelessWidget {
  const _Caixa({
    required this.caixa,
    required this.tenho,
    required this.ajustes,
    required this.onAbrir,
  });

  final CaixaDex caixa;
  final Set<String> tenho;
  final Map<int, bool> ajustes;
  final ValueChanged<PokemonDex> onAbrir;

  static const _espaco = 4.0;

  @override
  Widget build(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(caixa.nome, style: texto.labelLarge),
          const SizedBox(height: 4),
          Expanded(
            child: LayoutBuilder(
              builder: (context, limites) {
                final porLargura = (limites.maxWidth - _espaco * 5) / 6;
                final porAltura = (limites.maxHeight - _espaco * 4) / 5;
                final lado = porLargura < porAltura ? porLargura : porAltura;
                return Center(
                  child: SizedBox(
                    width: lado * 6 + _espaco * 5,
                    height: lado * 5 + _espaco * 4,
                    child: Column(
                      children: [
                        for (var linha = 0; linha < 5; linha++) ...[
                          if (linha > 0) const SizedBox(height: _espaco),
                          Row(
                            children: [
                              for (var col = 0; col < 6; col++) ...[
                                if (col > 0) const SizedBox(width: _espaco),
                                SizedBox(
                                  width: lado,
                                  height: lado,
                                  child: _celula(cores, linha * 6 + col),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _celula(ColorScheme cores, int k) {
    final i = k ~/ 2;
    final shiny = k.isOdd;
    final fundo = BoxDecoration(
      color: shiny
          ? cores.tertiaryContainer.withValues(alpha: 0.35)
          : cores.surfaceContainerHighest,
      shape: BoxShape.circle,
    );
    if (i >= caixa.pokemon.length) {
      return DecoratedBox(decoration: fundo);
    }
    final p = caixa.pokemon[i];
    final bloqueado = shiny && shinyBloqueado(p, ajustes);
    return Tooltip(
      message: '${p.nome}${shiny ? ' (shiny)' : ''}',
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () => onAbrir(p),
        child: DecoratedBox(
          decoration: fundo,
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: bloqueado
                ? Icon(Icons.block, size: 16, color: cores.outlineVariant)
                : MiniaturaDex(
                    pokemon: p,
                    shiny: shiny,
                    tenho: tenho.contains(chaveDex(p.id, shiny: shiny)),
                  ),
          ),
        ),
      ),
    );
  }
}
