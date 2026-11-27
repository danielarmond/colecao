import 'package:colecao/data/banco.dart';
import 'package:colecao/data/repositorio.dart';
import 'package:colecao/domain/tipos.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Trocar a plataforma de um item e duplicar para outra plataforma
/// (ex.: Legends Z-A no Switch e no Switch 2), num banco em memória.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late Repositorio repo;
  late Plataforma nsw;
  late Plataforma ns2;

  /// No Windows, o SQLite nativo (sqlite3.dll) pode não estar disponível
  /// para o `flutter test`; aí estes testes são pulados em vez de falhar.
  String? semSqlite;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repo = Repositorio(db);
    try {
      final plataformas = await repo.observarPlataformas().first;
      nsw = plataformas.firstWhere((p) => p.sigla == 'NSW');
      ns2 = plataformas.firstWhere((p) => p.sigla == 'NS2');
    } on Object catch (e) {
      semSqlite = 'SQLite indisponível neste computador: $e';
    }
  });

  bool pular() {
    if (semSqlite == null) return false;
    markTestSkipped(semSqlite!);
    return true;
  }

  tearDown(() async {
    try {
      await db.close();
    } on Object catch (_) {}
  });

  Future<List<ItemDetalhado>> itens() async => [
        for (final i in await repo.observarItens().first)
          if (i.item.excluidoEm == null) i,
      ];

  test('trocar a plataforma leva valor, coleções e vínculo junto', () async {
    if (pular()) return;
    final colecao = await repo.criarColecao('Pokémon');
    await repo.adicionarItem(
      titulo: 'Pokémon Legends: Z-A',
      plataforma: nsw,
      ano: 2025,
      status: StatusItem.naColecao,
      valorCentavos: 29900,
      colecaoIds: {colecao},
      rawgId: 999001,
      zerado: true,
    );
    final antes = (await itens()).single;

    final depois = await repo.mudarPlataforma(antes, ns2);
    expect(depois.plataforma.id, ns2.id);
    expect(depois.item.id, antes.item.id);

    final lido = (await itens()).single;
    expect(lido.plataforma.sigla, 'NS2');
    expect(lido.item.valorCentavos, 29900);
    expect(lido.item.zerado, isTrue);
    expect(lido.jogo.rawgId, 999001);
    expect(lido.ano, 2025);
    final vinculos = await repo.observarVinculos().first;
    expect(vinculos[lido.item.id], {colecao});
  });

  test('duplicar para outra plataforma e não deixar repetir', () async {
    if (pular()) return;
    await repo.adicionarItem(
      titulo: 'Pokémon Legends: Z-A',
      plataforma: nsw,
      status: StatusItem.naColecao,
      valorCentavos: 29900,
      rawgId: 999001,
    );
    final original = (await itens()).single;

    await repo.duplicarParaPlataforma(
      original,
      plataforma: ns2,
      colecaoIds: const {},
    );
    final lista = await itens();
    expect(lista, hasLength(2));
    final copia = lista.firstWhere((i) => i.plataforma.id == ns2.id);
    expect(copia.jogo.id, original.jogo.id);
    expect(copia.item.status, StatusItem.naColecao);
    expect(copia.item.valorCentavos, isNull);

    // Já existe no Switch 2: trocar o do Switch para lá não pode.
    await expectLater(
      repo.mudarPlataforma(original, ns2),
      throwsA(isA<ItemDuplicadoException>()),
    );
    await expectLater(
      repo.duplicarParaPlataforma(
        original,
        plataforma: ns2,
        colecaoIds: const {},
      ),
      throwsA(isA<ItemDuplicadoException>()),
    );
  });

  test('item excluído na plataforma nova não atrapalha', () async {
    if (pular()) return;
    final excluido = await repo.adicionarItem(
      titulo: 'Kirby Air Riders',
      plataforma: ns2,
      status: StatusItem.naFila,
    );
    await repo.excluirItem(excluido);
    await repo.adicionarItem(
      titulo: 'Kirby Air Riders',
      plataforma: nsw,
      status: StatusItem.naColecao,
      valorCentavos: 35000,
    );
    final item = (await itens()).single;

    await repo.mudarPlataforma(item, ns2);
    final lido = (await itens()).single;
    expect(lido.plataforma.id, ns2.id);
    expect(lido.item.valorCentavos, 35000);

    // Cadastrar de novo no Switch 2 acusa repetido; no Switch, cria.
    await expectLater(
      repo.adicionarItem(
        titulo: 'Kirby Air Riders',
        plataforma: ns2,
        status: StatusItem.naFila,
      ),
      throwsA(isA<ItemDuplicadoException>()),
    );
    await repo.adicionarItem(
      titulo: 'Kirby Air Riders',
      plataforma: nsw,
      status: StatusItem.naFila,
    );
    expect(await itens(), hasLength(2));
  });
}
