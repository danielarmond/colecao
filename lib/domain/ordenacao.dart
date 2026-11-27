import 'regras.dart';
import 'tipos.dart';

/// "Ordenar por" da lista da Mídia Física.
enum CriterioOrdem {
  padrao('Padrão', true),
  lancamento('Lançamento', false),
  nome('Nome', true),
  valor('Valor pago', false),
  chegada('Data de chegada', false),
  plataforma('Plataforma', false),
  status('Status', true),
  notaComunidade('Nota da comunidade', false),
  recentes('Adicionado recentemente', false);

  const CriterioOrdem(this.rotulo, this.crescentePadrao);

  final String rotulo;

  /// Sentido ao escolher o critério (ex.: valor do mais caro ao mais barato).
  final bool crescentePadrao;
}

/// Critério e sentido. Guardado nas preferências como "valor:desc".
class OrdemItens {
  const OrdemItens(this.criterio, {required this.crescente});

  static const padrao = OrdemItens(CriterioOrdem.padrao, crescente: true);

  final CriterioOrdem criterio;
  final bool crescente;

  /// Ao trocar de critério, começa no sentido natural dele.
  factory OrdemItens.de(CriterioOrdem c) =>
      OrdemItens(c, crescente: c.crescentePadrao);

  OrdemItens invertida() => OrdemItens(criterio, crescente: !crescente);

  String get texto => '${criterio.name}:${crescente ? 'asc' : 'desc'}';

  static OrdemItens deTexto(String? t) {
    if (t == null) return padrao;
    final partes = t.split(':');
    for (final c in CriterioOrdem.values) {
      if (c.name == partes.first) {
        return OrdemItens(
          c,
          crescente: partes.length < 2 ? c.crescentePadrao : partes[1] != 'desc',
        );
      }
    }
    return padrao;
  }

  @override
  bool operator ==(Object other) =>
      other is OrdemItens &&
      other.criterio == criterio &&
      other.crescente == crescente;

  @override
  int get hashCode => Object.hash(criterio, crescente);
}

/// O que a ordenação precisa de cada item.
typedef ChaveOrdem = ({
  String titulo,
  int? ano,
  int? valorCentavos,
  DateTime? dataChegada,

  /// Ordem cronológica da plataforma (Plataformas.ordem).
  int plataformaOrdem,
  StatusItem status,
  double? notaComunidade,
  DateTime criadoEm,
});

const _ordemStatus = [
  StatusItem.naColecao,
  StatusItem.aguardando,
  StatusItem.naFila,
  StatusItem.ignorado,
];

/// Ordena [itens] (que já chegam na ordem padrão). Quem não tem o dado do
/// critério (sem ano, sem valor, sem nota…) fica sempre no fim, nos dois
/// sentidos. Empates: nome, depois a ordem padrão.
List<T> ordenarItens<T>(
  List<T> itens,
  OrdemItens ordem,
  ChaveOrdem Function(T) chave,
) {
  if (ordem.criterio == CriterioOrdem.padrao) {
    return ordem.crescente ? List.of(itens) : itens.reversed.toList();
  }
  final chaves = [for (final i in itens) chave(i)];
  final nomes = [for (final c in chaves) normalizarTitulo(c.titulo)];
  final indices = List.generate(itens.length, (i) => i);
  final sinal = ordem.crescente ? 1 : -1;

  // Valor principal do critério; null = sem o dado.
  Comparable? principal(int i) {
    final c = chaves[i];
    return switch (ordem.criterio) {
      CriterioOrdem.lancamento => c.ano,
      CriterioOrdem.nome => nomes[i],
      CriterioOrdem.valor => c.valorCentavos,
      CriterioOrdem.chegada => c.dataChegada,
      CriterioOrdem.plataforma => c.plataformaOrdem,
      CriterioOrdem.status => _ordemStatus.indexOf(c.status),
      CriterioOrdem.notaComunidade =>
        (c.notaComunidade ?? 0) > 0 ? c.notaComunidade : null,
      CriterioOrdem.recentes => c.criadoEm,
      CriterioOrdem.padrao => null,
    } as Comparable?;
  }

  final valores = [for (final i in indices) principal(i)];

  indices.sort((a, b) {
    final va = valores[a], vb = valores[b];
    if (va == null || vb == null) {
      if (va != null) return -1;
      if (vb != null) return 1;
    } else {
      final r = va.compareTo(vb);
      if (r != 0) return r * sinal;
    }
    // Plataforma: dentro dela, por ano (mesmo sentido), sem ano no fim.
    if (ordem.criterio == CriterioOrdem.plataforma) {
      final aa = chaves[a].ano, ab = chaves[b].ano;
      if (aa != ab) {
        if (aa == null) return 1;
        if (ab == null) return -1;
        return aa.compareTo(ab) * sinal;
      }
    }
    final n = nomes[a].compareTo(nomes[b]);
    if (n != 0) return n;
    return a.compareTo(b);
  });
  return [for (final i in indices) itens[i]];
}
