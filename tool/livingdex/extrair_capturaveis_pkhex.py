#!/usr/bin/env python3
"""Extrai, das tabelas de encontros do PKHeX, quais entradas do catálogo
podem ser CAPTURADAS (ou recebidas sem ser ovo) em cada jogo do Switch.

Fonte: https://github.com/kwsch/PKHeX (GPL-3.0). Basta um clone raso:

    git clone --depth 1 --filter=blob:none --sparse https://github.com/kwsch/PKHeX pkhex
    cd pkhex && git sparse-checkout set PKHeX.Core/Resources/legality/wild \
        PKHeX.Core/Legality/Encounters/Data

Uso (a partir da raiz do projeto):

    python3 -I tool/livingdex/extrair_capturaveis_pkhex.py <pkhex> \
        assets/livingdex/catalogo.json <pokeapi-csv>/pokemon_species.csv \
        tool/livingdex/capturaveis_switch.csv

(pokemon_species.csv vem do PokéAPI e serve para a linha evolutiva.)

Entra:  selvagens (símbolo/escondidos, grama, Grand Underground, Hisui,
        Paldea + DLCs, Lumiose + Hyperspace), raids fixas (ninhos de SwSh,
        Max Lair, Tera Raids de Paldea/Kitakami/Blueberry), estáticos,
        presentes e trocas dentro do jogo.
Também entra: evoluir algo capturável no mesmo jogo (Charizard conta onde
        dá para capturar Charmander ou Charmeleon).
Fica de fora: ovos (presentes em ovo e procriação), eventos distribuídos
        (raids de evento, 7 estrelas, surtos de evento), GO e HOME.

Saída: id,nome,swsh,bdsp,pla,sv,za — cada jogo vale
        S = capturável e o shiny é possível;
        N = capturável, mas todos os encontros são shiny travado;
        vazio = não dá para capturar nesse jogo.
"""
import csv
import json
import re
import struct
import sys
from pathlib import Path

JOGOS = ['swsh', 'bdsp', 'pla', 'sv', 'za']

# Índice de forma do jogo -> região/alternativa do catálogo.
FORMA_REGIONAL = {
    'alola': 1, 'galar': 1, 'hisui': 1, 'paldea': 1,
}
EXCECOES_FORMA = {
    # (dex, nome do catálogo) -> índices de forma do jogo
    (52, 'Galarian Meowth'): [2],
    (80, 'Galarian Slowbro'): [2],
    (555, 'Galarian Darmanitan'): [2, 3],
    (128, 'Paldean Tauros (Combat Breed)'): [1],
    (128, 'Paldean Tauros (Blaze Breed)'): [2],
    (128, 'Paldean Tauros (Aqua Breed)'): [3],
    (550, 'White-Striped Basculin'): [2],
    (413, 'Sandy Wormadam'): [1],
    (413, 'Trash Wormadam'): [2],
    (892, 'Rapid Strike Urshifu'): [1],
    (901, 'Bloodmoon Ursaluna'): [1],
}


def ler(caminho):
    return Path(caminho).read_bytes()


def linker(dados, largura=32):
    """BinLinkerAccessor (32 bits) ou BinLinkerAccessor16."""
    n = struct.unpack_from('<H', dados, 2)[0]
    partes = []
    for i in range(n):
        if largura == 32:
            ini, fim = struct.unpack_from('<II', dados, 4 + i * 4)
        else:
            ini, fim = struct.unpack_from('<HH', dados, 4 + i * 2)
        partes.append(dados[ini:fim])
    return partes


# ---------- leitores binários (espelham PKHeX.Core/Legality/Encounters) ----------

def area8(dados):  # EncounterArea8 (SwSh símbolo/escondidos)
    for area in linker(dados):
        total = area[1]
        ofs, lidos = 2, 0
        while lidos < total:
            qtd = area[ofs + 4]
            ofs += 6
            for _ in range(qtd):
                v = struct.unpack_from('<H', area, ofs)[0]
                yield v & 0x3FF, v >> 11, True
                ofs += 2
                lidos += 1


def area8b(dados):  # EncounterArea8b (BDSP, inclusive Grand Underground)
    for area in linker(dados):
        corpo = area[4:]
        for i in range(len(corpo) // 4):
            v = struct.unpack_from('<H', corpo, i * 4)[0]
            yield v & 0x3FF, v >> 11, True


def area8a(dados):  # EncounterArea8a (Legends: Arceus)
    for area in linker(dados):
        nloc = area[0]
        alin = nloc + 1
        alin += alin & 1
        area = area[alin:]
        qtd = area[1]
        slots = area[2:]
        for i in range(qtd):
            e = slots[i * 8:(i + 1) * 8]
            yield struct.unpack_from('<H', e)[0], e[2], True


def area9(dados):  # EncounterArea9 (SV)
    for area in linker(dados):
        corpo = area[4:]
        for i in range(len(corpo) // 8):
            e = corpo[i * 8:(i + 1) * 8]
            yield struct.unpack_from('<H', e)[0], e[2], True


def area9a(dados):  # EncounterArea9a (Z-A)
    for area in linker(dados, 16):
        corpo = area[4:]
        for i in range(len(corpo) // 8):
            e = corpo[i * 8:(i + 1) * 8]
            yield struct.unpack_from('<H', e)[0], e[2], e[7] != 1  # 1 = Shiny.Never


def fixos(dados, tamanho, shiny=None):
    for i in range(len(dados) // tamanho):
        e = dados[i * tamanho:(i + 1) * tamanho]
        pode = True if shiny is None else shiny(e)
        yield struct.unpack_from('<H', e)[0], e[2], pode


# ---------- estáticos, presentes e trocas (código C#) ----------

RE_ARRAY = re.compile(r'static readonly (\w+)\[\] (\w+)\s*=')
RE_NEW = re.compile(r'^\s*new\s*\(([^)]*)\)')


def estaticos(arquivo, arrays):
    atual = None
    for linha in Path(arquivo).read_text(encoding='utf-8').splitlines():
        m = RE_ARRAY.search(linha)
        if m:
            atual = (m.group(1), m.group(2))
            continue
        if atual is None or atual[1] not in arrays:
            continue
        m = RE_NEW.match(linha)
        if not m:
            continue
        codigo = linha.split('//')[0]
        if 'EggLocation' in codigo:
            continue  # presente em ovo
        args = [a.strip() for a in m.group(1).split(',')]
        troca = atual[0].startswith('EncounterTrade')
        ms = re.search(r'\bSpecies\s*=\s*(\d+)', codigo)
        if ms:
            especie = int(ms.group(1))
            mf = re.search(r'\bForm\s*=\s*(\d+)', codigo)
            forma = int(mf.group(1)) if mf else 0
        elif troca and atual[0] == 'EncounterTrade9a':
            especie, forma = int(args[2]), int(args[3])
        elif troca:
            especie, forma = int(args[3]), 0
            mf = re.search(r'\bForm\s*=\s*(\d+)', codigo)
            if mf:
                forma = int(mf.group(1))
        else:
            especie, forma = int(args[0]), int(args[1])
        travado = troca or re.search(r'\bShiny\s*=\s*(Shiny\.)?Never\b', codigo)
        yield especie, forma, not travado


def coletar(pk):
    w = Path(pk) / 'PKHeX.Core/Resources/legality/wild'
    d = Path(pk) / 'PKHeX.Core/Legality/Encounters/Data'
    g8, g9 = w / 'Gen8', w / 'Gen9'
    fontes = {j: [] for j in JOGOS}

    for v in ('sw', 'sh'):
        fontes['swsh'] += list(area8(ler(g8 / f'encounter_{v}_symbol.pkl')))
        fontes['swsh'] += list(area8(ler(g8 / f'encounter_{v}_hidden.pkl')))
        fontes['swsh'] += list(fixos(ler(g8 / f'encounter_{v}_nest.pkl'), 10))
    fontes['swsh'] += list(fixos(ler(g8 / 'encounter_swsh_underground.pkl'), 14))
    fontes['swsh'] += list(estaticos(d / 'Gen8/Encounters8.cs',
                                     {'StaticSWSH', 'StaticSW', 'StaticSH',
                                      'TradeSWSH', 'TradeSW', 'TradeSH'}))

    for v in ('bd', 'sp', 'bd_underground', 'sp_underground'):
        fontes['bdsp'] += list(area8b(ler(g8 / f'encounter_{v}.pkl')))
    fontes['bdsp'] += list(estaticos(d / 'Gen8/Encounters8b.cs',
                                     {'Encounter_BDSP', 'StaticBD', 'StaticSP',
                                      'TradeGift_BDSP'}))

    fontes['pla'] += list(area8a(ler(g8 / 'encounter_la.pkl')))
    fontes['pla'] += list(estaticos(d / 'Gen8/Encounters8a.cs', {'StaticLA'}))

    fontes['sv'] += list(area9(ler(g9 / 'encounter_wild_paldea.pkl')))
    tera = lambda e: e[6] != 1  # 1 = Shiny.Never
    for v in ('paldea', 'kitakami', 'blueberry'):
        fontes['sv'] += list(fixos(ler(g9 / f'encounter_gem_{v}.pkl'), 0x18, tera))
    fontes['sv'] += list(fixos(ler(g9 / 'encounter_fixed_paldea.pkl'), 0x14))
    fontes['sv'] += list(estaticos(d / 'Gen9/Encounters9.cs',
                                   {'Encounter_SV', 'StaticSL', 'StaticVL',
                                    'TradeGift_SV'}))

    fontes['za'] += list(area9a(ler(g9 / 'encounter_za.pkl')))
    fontes['za'] += list(area9a(ler(g9 / 'encounter_hyperspace_za.pkl')))
    fontes['za'] += list(estaticos(d / 'Gen9/Encounters9a.cs',
                                   {'Gifts', 'Static', 'Trades'}))
    return fontes


def mapa_formas(catalogo):
    """(dex, forma do jogo) -> id do catálogo; dex sozinho -> id nacional."""
    nacional, formas = {}, {}
    for p in catalogo:
        if not p['regiao'] and not p['alternativa']:
            nacional[p['dex']] = p['id']
            continue
        idx = EXCECOES_FORMA.get((p['dex'], p['nome']))
        if idx is None:
            idx = [FORMA_REGIONAL[p['regiao']]]
        for f in idx:
            formas[(p['dex'], f)] = p['id']
    return nacional, formas


# Evoluções que partem de uma forma regional (o PokéAPI só tem a espécie).
PAI_FORMA = {
    862: (264, 'galar'), 863: (52, 'galar'), 864: (222, 'galar'),
    865: (83, 'galar'), 866: (122, 'galar'), 867: (562, 'galar'),
    902: (550, 'hisui'), 903: (215, 'hisui'), 904: (211, 'hisui'),
    980: (194, 'paldea'),
}
# Jogo em que a forma regional surge por evolução da forma comum.
JOGO_DA_REGIAO = {'galar': 'swsh', 'hisui': 'pla', 'paldea': 'sv'}


def pais(catalogo, especies_csv):
    """id do catálogo -> [(id do pai, jogos em que a evolução vale ou None)]."""
    de = {}
    with open(especies_csv, encoding='utf-8') as f:
        for r in csv.DictReader(f):
            if r['evolves_from_species_id']:
                de[int(r['id'])] = int(r['evolves_from_species_id'])
    nacional = {p['dex']: p for p in catalogo if not p['regiao'] and not p['alternativa']}
    regional = {(p['dex'], p['regiao']): p for p in catalogo if p['regiao']}
    res = {}
    for p in catalogo:
        pai = de.get(p['dex'])
        if p['alternativa']:
            # Wormadam (capa do Burmy) e Urshifu (torre escolhida pelo Kubfu)
            if pai in nacional:
                res[p['id']] = [(nacional[pai]['id'], None)]
            continue
        if pai is None:
            continue
        lista = []
        if p['regiao']:
            irmao = regional.get((pai, p['regiao']))
            if irmao:
                lista.append((irmao['id'], None))
            elif p['regiao'] in JOGO_DA_REGIAO and pai in nacional:
                lista.append((nacional[pai]['id'], {JOGO_DA_REGIAO[p['regiao']]}))
        elif p['dex'] in PAI_FORMA:
            dex, reg = PAI_FORMA[p['dex']]
            lista.append((regional[(dex, reg)]['id'], None))
        elif pai in nacional:
            # Onde a forma comum evolui para a regional, não vale para a comum.
            bloq = {JOGO_DA_REGIAO[r] for (d, r) in regional
                    if d == p['dex'] and r in JOGO_DA_REGIAO and (pai, r) not in regional}
            lista.append((nacional[pai]['id'], set(JOGOS) - bloq))
        res[p['id']] = lista
    return res


def main():
    if len(sys.argv) != 5:
        sys.exit(__doc__)
    pk, cat_json, especies_csv, saida = sys.argv[1:]
    catalogo = json.loads(Path(cat_json).read_text(encoding='utf-8'))['pokemon']
    nacional, formas = mapa_formas(catalogo)
    fontes = coletar(pk)

    res = {p['id']: {} for p in catalogo}
    sem_par = set()
    for jogo, lista in fontes.items():
        for especie, forma, shiny in lista:
            if especie == 0:
                continue
            pid = formas.get((especie, forma)) or nacional.get(especie)
            if pid is None:
                sem_par.add(especie)
                continue
            atual = res[pid].get(jogo)
            res[pid][jogo] = 'S' if (shiny or atual == 'S') else 'N'

    # Evoluções: repete até estabilizar (cadeias de 3 estágios).
    evo = pais(catalogo, especies_csv)
    mudou = True
    while mudou:
        mudou = False
        for pid, lista in evo.items():
            for pai, jogos in lista:
                for j, v in res[pai].items():
                    if jogos is not None and j not in jogos:
                        continue
                    atual = res[pid].get(j)
                    novo = 'S' if (v == 'S' or atual == 'S') else 'N'
                    if atual != novo:
                        res[pid][j] = novo
                        mudou = True

    with open(saida, 'w', newline='', encoding='utf-8') as f:
        w = csv.writer(f)
        w.writerow(['id', 'nome'] + JOGOS)
        for p in catalogo:
            w.writerow([p['id'], p['nome']] + [res[p['id']].get(j, '') for j in JOGOS])

    for j in JOGOS:
        n = sum(1 for r in res.values() if j in r)
        s = sum(1 for r in res.values() if r.get(j) == 'S')
        print(f'{j}: {n} capturáveis ({s} com shiny possível)')
    if sem_par:
        print('espécies fora do catálogo (ignoradas):', sorted(sem_par)[:20])


if __name__ == '__main__':
    main()
