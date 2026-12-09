# -*- coding: utf-8 -*-
"""Génère les dictionnaires de libellés ITV à partir des textes de la norme.

Entrées (JSON, NF EN 13508-2+A1) :
  normsC.json : codes d'observation (description, caractérisations 1/2,
                quantifications 1/2 avec unité)
  norms.json  : champs d'en-tête #B01 à #B04 (et colonnes du bloc #C)

Sorties :
  resources/code_obs_libelles.csv   : codes d'observation (libel_obs)
  resources/code_field_libelles.csv : champs d'en-tête et valeurs codées

Les entrées ajoutées à la main dans la section « Hors norme » de
code_obs_libelles.csv (avec un libellé, à placer en fin de fichier sous la
ligne « # === Hors norme : ... ===») sont conservées.
Toute autre retouche manuelle des CSV est écrasée : la reporter dans les
tables d'ajustement ci-dessous (MAIN_OVERRIDE, UNIT_OVERRIDE...).

Usage :
  python tools/gen_csv.py [--norms-dir resources] [--root .]

SPDX-License-Identifier: MIT
Copyright (c) 2025 NAOMIS
"""
import argparse
import csv
import io
import json
import os
import re
import sys

sys.stdout.reconfigure(encoding='utf-8')

_parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
_parser.add_argument('--root', default=os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                     help="racine du plugin (défaut : dossier parent de tools/)")
_parser.add_argument('--norms-dir', default=None,
                     help="dossier contenant normsC.json et norms.json (défaut : <root>/resources)")
_args = _parser.parse_args()
root = _args.root
norms_dir = _args.norms_dir or os.path.join(root, 'resources')

obs = json.load(open(os.path.join(norms_dir, 'normsC.json'), encoding='utf-8'))
hdr = json.load(open(os.path.join(norms_dir, 'norms.json'), encoding='utf-8'))

old = {}
_obs_csv = os.path.join(root, 'resources', 'code_obs_libelles.csv')
if os.path.exists(_obs_csv):
    _manual = False  # seules les lignes de la section « Hors norme » sont conservées
    for row in csv.reader(open(_obs_csv, encoding='utf-8-sig'), delimiter=';'):
        if row and row[0].startswith('#'):
            if '===' in row[0]:
                _manual = 'Hors norme' in row[0]
            continue
        if _manual and row and len(row) > 1 and row[1].strip():
            old[row[0]] = row

def clean(text, sub=True):
    t = ' '.join(text.split())
    t = re.sub(r"\s+—\s+(voir remarque générale.*|il convient de noter.*|code à spécifier.*)$", "", t)
    t = re.sub(r"\s+et précédée d'un X.*$", "", t)
    t = re.sub(r"\s+\((l'autorité responsable peut|par exemple XA|par exemple, XA).*\)$", "", t)
    t = t.rstrip(' :')
    if sub and len(t) > 1 and t[0].isupper() and t[1].islower():
        t = t[0].lower() + t[1:]
    return t

def code_of(sub):  # "X." = toute valeur commençant par X
    return sub

# Main labels harmonised where the JSON is inconsistent with the rest of the norm
MAIN_OVERRIDE = {
    'BCD': ("Noeud de départ", "normsC.json : « Type du noeud de départ »"),
    'BCE': ("Noeud d'arrivée", "normsC.json : « Référence du noeud d'arrivée »"),
}
# Quantification: unit left empty when the norm gives several possibilities
UNIT_OVERRIDE = {
    ('BAJ', 'Q1'): ('mm', ''),
    ('BAK', 'Q1'): ('', "dépend de la caractérisation 1 : voir lignes BAK-x-Q1"),
    ('BAL', 'Q1'): ('', "dépend de la caractérisation 1 : voir lignes BAL-x-Q1"),
    ('DAK', 'Q1'): ('', "dépend de la caractérisation 1 : voir lignes DAK-x-Q1"),
    ('DAL', 'Q1'): ('', "dépend de la caractérisation 1 : voir lignes DAL-x-Q1"),
}
QUANT_DESC_OVERRIDE = {  # « Dépends de la caractérisation 1 »
    'BAK': "dimension", 'BAL': "dimension", 'DAK': "dimension", 'DAL': "dimension",
}


def _per_char1(code, groups):
    """Lignes XXX-A-Q1 : {(lettres): (libellé, unité)}."""
    return [(f'{code}-{c}-Q1', label, unit, '')
            for letters, (label, unit) in groups.items() for c in letters]


# Quantification 1 selon la caractérisation 1 (norme, textes de BAK/BAL et DAK/DAL)
_LINING = {  # BAK / DAK
    'ADEZ': ("réduction de la section transversale", '%'),
    'F': ("profondeur du renflement externe", 'mm'),
    'I': ("largeur de la paroi manquante ou de la fente", 'mm'),
    'J': ("longueur du trou", 'mm'),
}
_REPAIR = {  # BAL / DAL
    'CEZ': ("réduction de la section transversale", '%'),
    'G': ("largeur de la paroi manquante ou de la fente", 'mm'),
    'ABDF': ("longueur du trou", 'mm'),
}
EXTRA_ROWS = {  # quantification propre à une caractérisation 1
    'BAJ': [('BAJ-C-Q1', 'déviation', 'degrés', 'déviation angulaire : en degrés')],
    'BAK': _per_char1('BAK', _LINING),
    'DAK': _per_char1('DAK', _LINING),
    'BAL': _per_char1('BAL', _REPAIR),
    'DAL': _per_char1('DAL', _REPAIR),
}

# Annexe I : ancien sens de la caractérisation B (EN 13508-2:2003 sans A1)
LEGACY_ROWS = {
    code: [(f'{code}-B@2003', "effluent trouble ou décoloré", '',
            "EN 13508-2:2003 sans A1 (annexe I) : ancien sens de B")]
    for code in ('BDD', 'BDE', 'DDD', 'DDE')
}

SECTIONS = [
    ('AE', "Tronçon — informations relevées en cours d'inspection (AE*)"),
    ('BA', "Tronçon — défauts structurels (BA*)"),
    ('BB', "Tronçon — défauts fonctionnels (BB*)"),
    ('BC', "Tronçon — inventaire (BC*)"),
    ('BD', "Tronçon — autres observations (BD*)"),
    ('CE', "Regard — informations relevées en cours d'inspection (CE*)"),
    ('DA', "Regard — défauts structurels (DA*)"),
    ('DB', "Regard — défauts fonctionnels (DB*)"),
    ('DC', "Regard — inventaire (DC*)"),
    ('DD', "Regard — autres observations (DD*)"),
]

rows = []  # (code, libelle, unite, commentaire) or ('#', text)
def comment(t): rows.append(('#', t))

done = set()
for prefix, title in SECTIONS:
    comment('')
    comment(f'=== {title} ===')
    for code, e in obs.items():
        if not code.startswith(prefix):
            continue
        lab, com = MAIN_OVERRIDE.get(code, (clean(e['description'], sub=False), ''))
        rows.append((code, lab, '', com)); done.add(code)
        for key, pat in (('Caractérisation 1', '{c}-{s}'), ('Caractérisation 2', '{c}-*-{s}')):
            car = e.get(key)
            if not car:
                continue
            for s, txt in car.get('sub_codes', {}).items():
                k = pat.format(c=code, s=s)
                c = "toute valeur commençant par X (codes locaux)" if s == 'X.' else ''
                rows.append((k, clean(txt), '', c)); done.add(k)
        for qkey, q in (('Quantification 1', 'Q1'), ('Quantification', 'Q1'), ('Quantification 2', 'Q2')):
            qd = e.get(qkey)
            if not qd:
                continue
            unit, c = UNIT_OVERRIDE.get((code, q), (qd.get('unit', '').strip(), ''))
            desc = QUANT_DESC_OVERRIDE.get(code) if q == 'Q1' and code in QUANT_DESC_OVERRIDE else clean(qd['description'])
            rows.append((f'{code}-{q}', desc, unit, c)); done.add(f'{code}-{q}')
        for r in EXTRA_ROWS.get(code, []) + LEGACY_ROWS.get(code, []):
            rows.append(r); done.add(r[0])

hdr_codes = {c for t in ('B01','B02','B03','B04') for c in hdr[t]}
leftover = [k for k in old if k not in done and k.split('-')[0] not in hdr_codes]
if leftover:
    comment('')
    comment("=== Hors norme : entrées ajoutées à la main, absentes de la norme ===")
    for k in leftover:
        r = old[k]
        rows.append((k, r[1], r[2] if len(r) > 2 else '', r[3] if len(r) > 3 else ''))

obs_rows = rows
rows = []
seen = set()
for table in ('B01', 'B02', 'B03', 'B04'):
    comment('')
    comment(f'=== #{table} ===')
    for code, e in hdr[table].items():
        if code in seen:
            continue
        seen.add(code)
        rows.append((code, clean(e['def'], sub=False), '', ''))
        for s, txt in e.get('sub_codes', {}).items():
            c = "toute valeur commençant par X (codes locaux)" if s == 'X.' else ''
            rows.append((f'{code}-{s}', clean(txt), '', c))

HEADER = [
    "Dictionnaire des codes d'observation ITV (bloc #C, NF EN 13508-2+A1) utilisé pour renseigner libel_obs.",
    "Source : textes de la norme (resources/normsC.json). Champs d'en-tête : voir code_field_libelles.csv. Fichier modifiable (UTF-8, séparateur ;).",
    "Une ligne par élément de code :",
    "  XXX       = code principal (ex. BAB = Fissure)",
    "  XXX-A     = caractérisation 1 (ex. BAB-C = fissure ouverte)",
    "  XXX-*-A   = caractérisation 2, quelle que soit la caractérisation 1 (ex. BAB-*-A = longitudinale)",
    "  XXX-Q1    = quantification 1 : libellé + unité (colonne unite) ; XXX-Q2 = quantification 2",
    "  XXX-A-Q1  = quantification 1 propre à la caractérisation 1 A (prioritaire sur XXX-Q1)",
    "  XXX-A-B   = libellé complet imposé pour ce code exact (prioritaire sur la composition)",
    "  XXX-X.    = toute caractérisation commençant par X (codes locaux définis par l'autorité responsable)",
    "  XXX-A@2003 = sens de la caractérisation pour une inspection codée selon l'EN 13508-2:2003 sans A1 (annexe I, d'après ABA)",
    "Libellé produit : \"<code principal> : <caractérisation 1>, <caractérisation 2> — <quantification 1> : <valeur> <unité> ; <quantification 2> : ...\"",
    "La partie quantification n'apparaît que si une valeur est renseignée dans l'observation.",
    "Sans ligne XXX-Q2, deux valeurs renseignées forment une plage (8.1.4) : \"<quantification 1> : de <Q1> à <Q2> <unité>\".",
    "Caractérisation 1 « YY » = caractéristique non observable (8.1.3), pour tous les codes.",
    "Caractérisation 1 « Z » = autre par défaut. Caractérisation inconnue : le code exact est ajouté entre parenthèses.",
    "Code principal absent du dictionnaire : libel_obs reste vide (l'étiquette affiche alors le code brut).",
    "Les lignes commençant par # sont ignorées.",
]

NL = chr(10)

def write(path, header, rows):
    out = io.StringIO()
    w = csv.writer(out, delimiter=';', lineterminator=NL)
    w.writerow(['code', 'libelle', 'unite', 'commentaire'])
    for h in header:
        out.write(f'# {h}' + NL)
    for r in rows:
        if r[0] == '#':
            out.write((f'# {r[1]}' if r[1] else '#') + NL)
        else:
            w.writerow(r)
    open(path, 'w', encoding='utf-8', newline='').write(out.getvalue())

FIELD_HEADER = [
    "Dictionnaire des champs d'en-tête ITV (#B01 à #B04, NF EN 13508-2+A1) et de leurs valeurs codées.",
    "Source : textes de la norme (resources/norms.json). Fichier modifiable (UTF-8, séparateur ;).",
    "Une ligne par élément :",
    "  XXX     = libellé du champ (ex. AAK = Sens de l'inspection)",
    "  XXX-A   = libellé de la valeur A du champ (ex. AAK-B = amont, inspection à contre-courant)",
    "  XXX-X.  = toute valeur commençant par X (codes locaux définis par l'autorité responsable)",
    "Utilisé pour les champs libel_sens (AAK) et libel_prec (ADA) de la couche des défauts.",
    "Valeur absente du dictionnaire : le libellé reste vide. La colonne unite n'est pas utilisée ici.",
    "Les lignes commençant par # sont ignorées.",
]
write(_obs_csv, HEADER, obs_rows)
write(os.path.join(root, 'resources', 'code_field_libelles.csv'), FIELD_HEADER, rows)
print(len([r for r in obs_rows if r[0] != '#']), 'observations ;', len([r for r in rows if r[0] != '#']), 'en-têtes ; hors norme :', leftover)
