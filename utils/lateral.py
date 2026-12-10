"""
Placement des observations d'une inspection latérale (branchement inspecté
comme un passage à part, NF EN 13508-2+A1 : champs AAH, AAI, AAT, AAV).

Le branchement est représenté par le segment nœud 3 (AAT) -> raccordement P,
P étant à AAH mètres du nœud de départ (AAB) sur le collecteur principal
(AAH est un emplacement longitudinal, mesuré depuis le nœud de départ :
8.1.7 et annexe C.2 c)). Ce module ne
fait que le calcul de la fraction le long de ce segment : il ne dépend pas
de QGIS.
"""
from typing import Optional


def lateral_fraction(
    metrage: float,
    longueur: float,
    depart_noeud3: bool,
    m_noeud3: Optional[float] = None,
    m_raccord: Optional[float] = None,
) -> Optional[float]:
    """
    Fraction (0 = nœud 3, 1 = raccordement) du segment nœud 3 -> raccordement
    où placer une observation au métrage `metrage`.

    Les métrages sont comptés depuis le centre du nœud de départ (métrage 0),
    comme pour les collecteurs : la balise BCD reste donc à sa distance du
    centre. Si le métrage de l'extrémité d'arrivée est connu (BCE), il est
    calé sur cette extrémité et les métrages sont mis à l'échelle
    longueur dessinée / métrage BCE (la longueur inspectée diffère souvent de
    la longueur dessinée). Sinon, le métrage est pris en mètres depuis le
    départ, plafonné à la longueur du segment. Les observations hors de
    l'intervalle sont ramenées sur l'extrémité la plus proche.
    """
    if metrage is None:
        return None

    m_arrivee = m_raccord if depart_noeud3 else m_noeud3

    if m_arrivee is not None and m_arrivee > 0:
        s = metrage / m_arrivee
    elif longueur and longueur > 0:
        s = metrage / longueur
    else:
        s = 0.0
    s = min(max(s, 0.0), 1.0)

    return s if depart_noeud3 else 1.0 - s
