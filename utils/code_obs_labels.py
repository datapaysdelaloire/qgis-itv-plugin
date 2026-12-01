# -*- coding: utf-8 -*-
"""Libellés des codes d'observation ITV (NF EN 13508-2+A1).

Le dictionnaire est lu dans resources/code_obs_libelles.csv, modifiable sans
toucher au code. Un code se présente sous la forme XXX, XXX-A ou XXX-A-B :
code principal, puis caractérisations 1 et 2.

SPDX-License-Identifier: MIT
Copyright (c) 2025 NAOMIS
"""
from __future__ import annotations

import csv
import os
from functools import lru_cache
from typing import Dict, Optional

DICTIONARY_PATH = os.path.join(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
    "resources",
    "code_obs_libelles.csv",
)


@lru_cache(maxsize=None)
def load_dictionary(path: str = DICTIONARY_PATH) -> Dict[str, str]:
    """Charge le dictionnaire {élément de code: libellé}."""
    entries: Dict[str, str] = {}
    try:
        with open(path, encoding="utf-8-sig", newline="") as handle:
            for row in csv.reader(handle, delimiter=";"):
                if not row or not row[0].strip() or row[0].lstrip().startswith("#"):
                    continue
                code = row[0].strip().upper()
                if code == "CODE":  # ligne d'en-tête
                    continue
                label = row[1].strip() if len(row) > 1 else ""
                if label:
                    entries[code] = label
    except OSError:
        return {}
    return entries


def code_obs_label(code_obs: Optional[str], dictionary: Optional[Dict[str, str]] = None) -> Optional[str]:
    """
    Retourne le libellé lisible d'un code d'observation, ou None si le code
    principal est inconnu (l'appelant affiche alors le code brut).

    Exemples : "BCA-A-A" -> "Branchement : culotte, ouvert"
               "BDB"     -> "Remarque générale"
    """
    if not code_obs:
        return None
    entries = load_dictionary() if dictionary is None else dictionary
    parts = [part.strip().upper() for part in str(code_obs).strip().split("-")]
    if not parts or not parts[0]:
        return None

    full_code = "-".join(parts)
    if len(parts) >= 3 and full_code in entries:  # libellé complet imposé
        return entries[full_code]

    main = entries.get(parts[0])
    if not main:
        return None

    details = []
    incomplete = False
    if len(parts) > 1 and parts[1]:
        char1 = entries.get(f"{parts[0]}-{parts[1]}") or ("autre" if parts[1] == "Z" else None)
        if char1:
            details.append(char1)
        else:
            incomplete = True
    if len(parts) > 2 and parts[2]:
        char2 = entries.get(f"{parts[0]}-*-{parts[2]}")
        if char2:
            details.append(char2)
        else:
            incomplete = True
    if any(parts[3:]):
        incomplete = True

    label = f"{main} : {', '.join(details)}" if details else main
    # Caractérisation absente du dictionnaire : le code exact est ajouté
    # pour ne perdre aucune information.
    return f"{label} ({full_code})" if incomplete else label
