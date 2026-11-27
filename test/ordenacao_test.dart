import 'package:colecao/domain/ordenacao.dart';
import 'package:colecao/domain/tipos.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  ChaveOrdem item(
    String titulo, {
    int? ano,
    int? valor,
    DateTime? chegada,
    int plataforma = 10,
    StatusItem status = StatusItem.naColecao,
    double? nota,
    DateTime? criado,
  }) =>
      (
        titulo: titulo,
        ano: ano,
        valorCentavos: valor,
        dataChegada: chegada,
        plataformaOrdem: plataforma,
        status: status,
        notaComunidade: nota,
        criadoEm: criado ?? DateTime.utc(2026),
      );

  final zelda = item('Zelda', ano: 1986, valor: 15000, plataforma: 20,
      chegada: DateTime(2026, 3, 1), nota: 4.5, criado: DateTime.utc(2026, 1));
  final mario = item('Super Mario Bros.', ano: 1985, valor: 5000,
      plataforma: 20, status: StatusItem.naFila, criado: DateTime.utc(2026, 3));
  final kirby = item('Kirby', plataforma: 300, status: StatusItem.aguardando,
      nota: 0, chegada: DateTime(2026, 1, 1), criado: DateTime.utc(2026, 2));
  final padrao = [kirby, zelda, mario];

  List<String> ordenar(CriterioOrdem c, {bool? crescente}) => [
        for (final i in ordenarItens(
          padrao,
          OrdemItens(c, crescente: crescente ?? c.crescentePadrao),
          (i) => i,
        ))
          i.titulo,
      ];

  test('padrão mantém a ordem (e inverte no sentido contrário)', () {
    expect(ordenar(CriterioOrdem.padrao), ['Kirby', 'Zelda', 'Super Mario Bros.']);
    expect(ordenar(CriterioOrdem.padrao, crescente: false),
        ['Super Mario Bros.', 'Zelda', 'Kirby']);
  });

  test('sem o dado fica no fim nos dois sentidos', () {
    expect(ordenar(CriterioOrdem.lancamento, crescente: true),
        ['Super Mario Bros.', 'Zelda', 'Kirby']);
    expect(ordenar(CriterioOrdem.lancamento, crescente: false),
        ['Zelda', 'Super Mario Bros.', 'Kirby']);
    expect(ordenar(CriterioOrdem.valor), ['Zelda', 'Super Mario Bros.', 'Kirby']);
    expect(ordenar(CriterioOrdem.valor, crescente: true),
        ['Super Mario Bros.', 'Zelda', 'Kirby']);
    expect(ordenar(CriterioOrdem.chegada), ['Zelda', 'Kirby', 'Super Mario Bros.']);
    // Nota 0 = sem votos, conta como sem nota.
    expect(ordenar(CriterioOrdem.notaComunidade).first, 'Zelda');
  });

  test('nome, status, plataforma e recentes', () {
    expect(ordenar(CriterioOrdem.nome), ['Kirby', 'Super Mario Bros.', 'Zelda']);
    expect(ordenar(CriterioOrdem.status), ['Zelda', 'Kirby', 'Super Mario Bros.']);
    // Plataformas mais novas primeiro; dentro dela, pelo ano.
    expect(ordenar(CriterioOrdem.plataforma),
        ['Kirby', 'Zelda', 'Super Mario Bros.']);
    expect(ordenar(CriterioOrdem.plataforma, crescente: true),
        ['Super Mario Bros.', 'Zelda', 'Kirby']);
    expect(ordenar(CriterioOrdem.recentes),
        ['Super Mario Bros.', 'Kirby', 'Zelda']);
  });

  test('preferência salva como texto', () {
    const o = OrdemItens(CriterioOrdem.valor, crescente: false);
    expect(o.texto, 'valor:desc');
    expect(OrdemItens.deTexto('valor:desc'), o);
    expect(OrdemItens.deTexto(null), OrdemItens.padrao);
    expect(OrdemItens.deTexto('coisa:asc'), OrdemItens.padrao);
    expect(OrdemItens.de(CriterioOrdem.nome).crescente, isTrue);
    expect(o.invertida().crescente, isTrue);
  });
}
