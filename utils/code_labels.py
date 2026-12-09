# -*- coding: utf-8 -*-
"""Libellés des codes ITV (NF EN 13508-2+A1).

Deux dictionnaires, de même syntaxe, modifiables sans toucher au code :
- resources/code_obs_libelles.csv : codes d'observation (bloc #C) ;
- resources/code_field_libelles.csv : champs d'en-tête (#B01 à #B04) et
  leurs valeurs codées (ex. AAK-A = en aval, sens de l'inspection).

Codes d'observation : un code se présente sous la forme XXX, XXX-A ou XXX-A-B :
code principal, puis caractérisations 1 et 2. Les quantifications 1 et 2
(colonnes D et E du bloc #C) sont déclarées par les lignes XXX-Q1 / XXX-Q2
(libellé + unité) et ajoutées au libellé quand une valeur est renseignée.

SPDX-License-Identifier: MIT
Copyright (c) 2025 NAOMIS
"""
from __future__ import annotations

import csv
import os
from functools import lru_cache
from typing import Dict, Optional, Tuple

RESOURCES_DIR = os.path.join(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
    "resources",
)
DICTIONARY_PATH = os.path.join(RESOURCES_DIR, "code_obs_libelles.csv")
FIELD_DICTIONARY_PATH = os.path.join(RESOURCES_DIR, "code_field_libelles.csv")

# Champs d'en-tête dont la valeur codée est traduite
FIELD_SENS_ECOUL = "AAK"  # #B01 : sens de l'inspection (champ sens_ecoul)
FIELD_PRECIPITAT = "ADA"  # #B04 : précipitations

# {élément de code: (libellé, unité)} ; l'unité ne sert qu'aux lignes Qn.
Dictionary = Dict[str, Tuple[str, str]]

LOCAL_CODE_PREFIX = "X"  # caractérisation locale définie par l'autorité responsable
LOCAL_CODE_KEY = "X."


@lru_cache(maxsize=None)
def load_dictionary(path: str = DICTIONARY_PATH) -> Dictionary:
    """Charge le dictionnaire {élément de code: (libellé, unité)}."""
    entries: Dictionary = {}
    try:
        with open(path, encoding="utf-8-sig", newline="") as handle:
            for row in csv.reader(handle, delimiter=";"):
                if not row or not row[0].strip() or row[0].lstrip().startswith("#"):
                    continue
                code = row[0].strip().upper()
                if code == "CODE":  # ligne d'en-tête
                    continue
                label = row[1].strip() if len(row) > 1 else ""
                unit = row[2].strip() if len(row) > 2 else ""
                if label:
                    entries[code] = (label, unit)
    except OSError:
        return {}
    return entries


def _label(entries: Dictionary, key: str) -> Optional[str]:
    entry = entries.get(key)
    return entry[0] if entry else None


def _characterisation(entries: Dictionary, prefix: str, value: str) -> Optional[str]:
    """Libellé d'une caractérisation (prefix = "XXX" ou "XXX-*")."""
    label = _label(entries, f"{prefix}-{value}")
    if label:
        return label
    if value.startswith(LOCAL_CODE_PREFIX) and len(value) > 1:
        local = _label(entries, f"{prefix}-{LOCAL_CODE_KEY}")
        if local:
            return f"{local} ({value})"
    return None


def code_field_label(
    field: str,
    value,
    dictionary: Optional[Dictionary] = None,
) -> Optional[str]:
    """
    Retourne le libellé de la valeur codée d'un champ d'en-tête, ou None si
    la valeur est vide ou absente du dictionnaire.

    Exemples : ("AAK", "A") -> "en aval"
               ("ADA", "B") -> "pluie"
    """
    text = _clean_value(value)
    if not text or not field:
        return None
    entries = load_dictionary(FIELD_DICTIONARY_PATH) if dictionary is None else dictionary
    return _characterisation(entries, str(field).strip().upper(), text.upper())


def _clean_value(value) -> Optional[str]:
    if value is None:
        return None
    text = str(value).strip().strip('"').strip()
    return text or None


def _quantification(entries: Dictionary, main: str, char1: Optional[str],
                    index: int, value) -> Optional[str]:
    """Texte « <libellé> : <valeur> <unité> » d'une quantification renseignée."""
    text = _clean_value(value)
    if not text:
        return None
    entry = (entries.get(f"{main}-{char1}-Q{index}") if char1 else None) \
        or entries.get(f"{main}-Q{index}")
    if not entry:
        return f"quantification {index} : {text}"
    label, unit = entry
    return f"{label} : {text} {unit}" if unit else f"{label} : {text}"


def code_obs_label(
    code_obs: Optional[str],
    dictionary: Optional[Dictionary] = None,
    *,
    quant1=None,
    quant2=None,
) -> Optional[str]:
    """
    Retourne le libellé lisible d'un code d'observation, ou None si le code
    principal est inconnu (l'appelant affiche alors le code brut).

    Exemples : "BCA-A-A"           -> "Raccordement : culotte, raccordement ouvert"
               "BAB-C-A", quant1=2 -> "Fissure : fissure ouverte, longitudinale
                                       — largeur de la fissure : 2 mm"
               "BDB"               -> "Remarque générale"
    """
    if not code_obs:
        return None
    entries = load_dictionary() if dictionary is None else dictionary
    parts = [part.strip().upper() for part in str(code_obs).strip().split("-")]
    if not parts or not parts[0]:
        return None

    main_code = parts[0]
    full_code = "-".join(parts)
    char1 = parts[1] if len(parts) > 1 and parts[1] else None
    char2 = parts[2] if len(parts) > 2 and parts[2] else None

    main = _label(entries, main_code)
    if not main:
        return None

    imposed = _label(entries, full_code) if len(parts) >= 3 else None
    incomplete = False
    if imposed:  # libellé complet imposé
        label = imposed
    else:
        details = []
        if char1:
            text = _characterisation(entries, main_code, char1) \
                or ("autre" if char1 == "Z" else None)
            if text:
                details.append(text)
            else:
                incomplete = True
        if char2:
            text = _characterisation(entries, f"{main_code}-*", char2)
            if text:
                details.append(text)
            else:
                incomplete = True
        if any(parts[3:]):
            incomplete = True
        label = f"{main} : {', '.join(details)}" if details else main

    # Caractérisation absente du dictionnaire : le code exact est ajouté
    # pour ne perdre aucune information.
    if incomplete:
        label = f"{label} ({'-'.join(part for part in parts if part)})"

    quantities = [
        text
        for text in (
            _quantification(entries, main_code, char1, 1, quant1),
            _quantification(entries, main_code, char1, 2, quant2),
        )
        if text
    ]
    if quantities:
        label = f"{label} — {' ; '.join(quantities)}"
    return label
