from __future__ import annotations
from dataclasses import dataclass, field
from typing import TYPE_CHECKING
from shapely import Point, Geometry

if TYPE_CHECKING:
    from typing import Optional

@dataclass
class TableB:
    """Classe pour stocker les données de la table B (B01, B02, B03, B04)."""
    AAA: Optional[str] = None
    AAB: Optional[str] = None
    AAC: Optional[str] = None
    AAD: Optional[str] = None
    AAE: Optional[str] = None
    AAF: Optional[str] = None
    AAG: Optional[str] = None
    AAH: Optional[str] = None
    AAI: Optional[str] = None
    AAJ: Optional[str] = None
    AAK: Optional[str] = None
    AAL: Optional[str] = None
    AAM: Optional[str] = None
    AAN: Optional[str] = None
    AAO: Optional[str] = None
    AAP: Optional[str] = None
    AAQ: Optional[str] = None
    ABS: Optional[str] = None
    AAT: Optional[str] = None
    AAU: Optional[str] = None
    AAV: Optional[str] = None
    # Champs complementaires utilises par les vues physiques
    # (B02/B03) pour les tables ids enrichies.
    ABF: Optional[str] = None
    ACG: Optional[str] = None
    ADE: Optional[str] = None
    ABQ: Optional[str] = None
    ACA: Optional[str] = None
    ACB: Optional[str] = None
    ACC: Optional[str] = None
    ACD: Optional[str] = None
    ACH: Optional[str] = None
    ACI: Optional[str] = None
    ADA: Optional[str] = None
    ADB: Optional[str] = None
    ADC: Optional[str] = None
    ADD: Optional[str] = None
    ADE: Optional[str] = None

    # Référence vers le Detail parent (optionnel)
    detail: Optional["Detail"] = None
    passage_gid: Optional[int] = None

    def set_data(self, data_enum, value):
        """Définit la valeur d'un champ en utilisant un enum."""
        setattr(self, data_enum.name, value)


@dataclass
class TableC:
    """Classe pour stocker les données de la table C."""
    A: Optional[str] = None
    B: Optional[str] = None
    C: Optional[str] = None
    D: Optional[str] = None
    E: Optional[str] = None
    F: Optional[str] = None
    G: Optional[str] = None
    H: Optional[str] = None
    I: Optional[str] = None
    J: Optional[str] = None
    K: Optional[str] = None
    L: Optional[str] = None
    M: Optional[str] = None
    N: Optional[str] = None

    # Référence vers le Detail parent (optionnel)
    detail: Optional["Detail"] = None
    passage_gid: Optional[int] = None



@dataclass
class IDS:
    """Classe pour stocker les identifiants (regard, tronçon, etc.)."""
    gid: Optional[int] = None
    inspection_gid: Optional[int] = None
    id_itv: Optional[str] = None
    id_sig: Optional[str] = None



@dataclass
class DefautDetecte:
    """Classe pour stocker les défauts détectés."""
    inspection_gid: Optional[int] = None
    id_reg_ent: Optional[int] = None
    id_reg_sor: Optional[int] = None
    id_troncon: Optional[int] = None

    metrage: Optional[float] = None
    x: Optional[float] = None
    y: Optional[float] = None

    code_obs: Optional[str] = None
    libel_obs: Optional[str] = None
    fam_obs: Optional[str] = None
    code_insee: Optional[str] = None

    geometry: Optional[Geometry] = None



@dataclass
class Detail:
    """Classe pour stocker les détails d'une observation ITV."""
    gid: Optional[int] = None
    inspection_gid: Optional[int] = None
    n_passage: Optional[int] = None
    sens_ecoul: Optional[str] = None
    id_reg_ent: Optional[int] = None
    id_reg_sor: Optional[int] = None
    id_troncon: Optional[int] = None
    type_obs: Optional[str] = None
    fam_obs: Optional[str] = None
    code_obs: Optional[str] = None
    libel_obs: Optional[str] = None
    quan_charg: Optional[str] = None
    rmq_obs: Optional[str] = None
    orientatio: Optional[str] = None
    metrage: Optional[float] = None
    precipitat: Optional[str] = None
    photo: Optional[str] = None
    video: Optional[str] = None
    video_tps: Optional[str] = None
    date_obs: Optional[str] = None

    # Inspection latérale (branchement inspecté comme un passage à part,
    # annexe C.2 c) à f)). id_reg_ent / id_reg_sor sont alors le nœud de
    # départ (AAB) et l'autre nœud du collecteur principal.
    lat_aah: Optional[float] = None   # AAH : position du raccordement sur le collecteur, depuis AAB (m)
    lat_aai: Optional[str] = None     # AAI : position horaire du raccordement
    lat_aat: Optional[str] = None     # AAT : nœud 3, autre extrémité du branchement
    lat_aav: Optional[str] = None     # AAV : départ (A = raccordement, B = nœud 3)
    # Déduits à la fin du passage (FileParser._resolve_lateral) :
    lat_depart_noeud3: Optional[bool] = None  # True : l'inspection part du nœud 3
    lat_m_noeud3: Optional[float] = None      # métrage du nœud 3 (BCD / BCE qui le cite)
    lat_m_raccord: Optional[float] = None     # métrage du raccordement (l'autre BCD / BCE)

    geometry: Optional[Geometry] = None

    # Listes pour stocker les données associées
    b_rows: list[TableB] = field(default_factory=list)
    c_rows: list[TableC] = field(default_factory=list)
    defauts: list[DefautDetecte] = field(default_factory=list)

    
    @property
    def est_lateral(self) -> bool:
        """Passage d'inspection latérale : AAT ou AAH est renseigné."""
        return self.lat_aat is not None or self.lat_aah is not None

    def add_defaut(self, defaut: DefautDetecte):
        """Ajoute un défaut à la liste des défauts détectés."""
        if self.inspection_gid is not None:
            defaut.inspection_gid = self.inspection_gid
        if self.id_troncon is not None:
            defaut.id_troncon = self.id_troncon
        if self.id_reg_ent is not None:
            defaut.id_reg_ent = self.id_reg_ent
        if self.id_reg_sor is not None:
            defaut.id_reg_sor = self.id_reg_sor

        if defaut.x is not None and defaut.y is not None:
            defaut.geometry = Point(defaut.x, defaut.y)

        self.defauts.append(defaut)

    
    def add_b_row(self, b_row: TableB):
        """Ajoute une ligne de type B (TableB) à la liste b_rows."""
        self.b_rows.append(b_row)
        b_row.detail = self  # Met à jour la référence vers le Detail parent

    
    def add_c_row(self, c_row: TableC):
        """Ajoute une ligne de type C (TableC) à la liste c_rows."""
        self.c_rows.append(c_row)
        c_row.detail = self  # Met à jour la référence vers le Detail parent