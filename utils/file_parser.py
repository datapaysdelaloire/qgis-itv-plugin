import codecs
import os
from typing import Optional, Dict, List, Any
from ..geo_itv_data import TableB, TableC, Detail, DefautDetecte
from .code_labels import code_obs_label, norm_version


# Champs d'en-tête (annexe C). Le bloc #Bnn qui les porte est sans importance :
# la norme numérote seulement les enregistrements (B.2.3).
B_FIELD_TRONCON = "AAA"
B_FIELD_NOEUD_DEPART = "AAB"   # nœud où commence l'inspection
B_FIELD_NOEUD_1 = "AAD"        # nœuds 1 et 2 : sans notion d'amont / aval,
B_FIELD_NOEUD_2 = "AAF"        # le sens est donné par AAK
B_FIELD_SENS_ECOUL = "AAK"     # A : inspection vers l'aval, B : vers l'amont
# Inspection latérale : AAB / AAD / AAF décrivent alors le collecteur principal.
B_FIELD_LAT_LONGI = "AAH"      # emplacement longitudinal du raccordement, depuis AAB (m)
B_FIELD_LAT_HORAIRE = "AAI"    # emplacement circonférentiel du raccordement
B_FIELD_NOEUD_3 = "AAT"        # nœud 3 : autre extrémité du branchement
B_FIELD_LAT_DEPART = "AAV"     # A : départ au raccordement, B : départ au nœud 3
B_FIELD_DATE = "ABF"
B_FIELD_VIDEO = "ABS"
B_FIELD_PRECIPITAT = "ADA"
C_CODE_NOEUD_DEPART = "BCD"    # quantification 1 = référence du nœud
C_CODE_NOEUD_ARRIVEE = "BCE"
DEFAULT_DECIMAL_SEPARATOR = "."
DEFAULT_QUOTE_CHAR = '"'
DEFAULT_CHARSET = "ISO-8859-1"
C_FIELD_METRAGE = "I"
C_FIELD_CODE_OBS = "A"
C_FIELD_CODE_OBS_B = "B"
C_FIELD_CODE_OBS_C = "C"
C_FIELD_ORIENTATION_G = "G"
C_FIELD_ORIENTATION_H = "H"
C_FIELD_QUAN_CHARG = "D"
C_FIELD_QUANT_2 = "E"
# Norme utilisée (tronçon / regard) : sens des caractérisations (annexe I)
B_FIELDS_STANDARD = ("ABA", "CBA")
C_FIELD_RMQ_OBS = "F"
C_FIELD_PHOTO = "M"
C_FIELD_VIDEO_TPS = "N"


class FileParser:
    """
    Classe pour parser les fichiers TXT au format NF EN 13508-2+A1.
    Retourne les métadonnées, les passages et les détails des observations.
    """

    def __init__(self):
        pass

    def _clean_text(self, raw_value: Optional[str]) -> Optional[str]:
        """
        Nettoie une valeur texte (trim + retrait des guillemets),
        retourne None si vide.
        """
        if raw_value is None:
            return None
        value = str(raw_value).strip().strip('"')
        return value if value else None

    def _build_code_obs(self, c_row: TableC) -> Optional[str]:
        """
        Reproduit la logique SQL de v_itv_details :
        code_obs = A[-B][-C]
        """
        a = self._clean_text(getattr(c_row, C_FIELD_CODE_OBS, None))
        b = self._clean_text(getattr(c_row, C_FIELD_CODE_OBS_B, None))
        c = self._clean_text(getattr(c_row, C_FIELD_CODE_OBS_C, None))

        if not a:
            return None

        parts = [a]
        if b:
            parts.append(b)
        if c:
            parts.append(c)
        return "-".join(parts)

    def _build_label_code(self, c_row: TableC) -> Optional[str]:
        """
        Code passé au dictionnaire des libellés : A-B-C en conservant la
        position de la caractérisation 2 quand la caractérisation 1 est vide
        (ex. A=BAI, B vide, C=D -> "BAI--D", alors que code_obs vaut "BAI-D").
        """
        a = self._clean_text(getattr(c_row, C_FIELD_CODE_OBS, None))
        b = self._clean_text(getattr(c_row, C_FIELD_CODE_OBS_B, None))
        c = self._clean_text(getattr(c_row, C_FIELD_CODE_OBS_C, None))
        if not a:
            return None
        if c:
            return f"{a}-{b or ''}-{c}"
        return f"{a}-{b}" if b else a

    def _build_orientation(self, c_row: TableC) -> Optional[str]:
        """
        Reproduit la logique SQL de v_itv_details :
        orientatio = Gh, Hh ou Gh-Hh.
        """
        g = self._clean_text(getattr(c_row, C_FIELD_ORIENTATION_G, None))
        h = self._clean_text(getattr(c_row, C_FIELD_ORIENTATION_H, None))

        def fmt_hour(value: Optional[str]) -> Optional[str]:
            if not value:
                return None
            text = str(value).strip()
            if not text:
                return None
            try:
                return f"{int(text):02d}h"
            except (TypeError, ValueError):
                return None

        g_fmt = fmt_hour(g)
        h_fmt = fmt_hour(h)

        if g_fmt and h_fmt:
            return f"{g_fmt}-{h_fmt}"
        if g_fmt:
            return g_fmt
        if h_fmt:
            return h_fmt
        return None

    def parse(self, file_path: str) -> Dict[str, Any]:
        """
        Parse le fichier TXT et retourne un dictionnaire contenant :
        - metadata: Dictionnaire des métadonnées (charset, language, delimiter, etc.)
        - passages: Liste des passages (ancien format)
        - details: Liste des objets Detail (nouveau format)
        """
        content = self.get_file_content(file_path)
        lines = content.split("\n")

        metadata = self.parse_metadata(lines)
        if not metadata.get("delimiter"):
            raise ValueError("Métadonnée #A3 (séparateur) absente ou invalide.")

        final_data: List[Dict[str, Any]] = [{"n_passage": 1, "tables": {}}]
        details: List[Detail] = [Detail(n_passage=1)]
        current_detail = details[0]
        # Version de la norme de l'inspection courante (champ ABA/CBA, quel que
        # soit le bloc #B où il figure), utilisée pour les libellés.
        label_version: Optional[str] = None
        header: Dict[str, str] = {}  # champs d'en-tête du passage, tous blocs #B confondus

        index = 1
        current_table_name: Optional[str] = None
        current_columns: List[str] = []

        blank = "".join(ch for ch in " \t\r\n" if ch != metadata["delimiter"])
        for line in lines:
            line = line.strip(blank)
            if not line:
                continue

            if line.startswith("#Z"):
                current_table_name = None
                index += 1

                final_data.append({"n_passage": index, "tables": {}})

                current_detail = Detail(n_passage=index)
                details.append(current_detail)
                label_version = None
                header = {}
                continue

            if line.startswith("#B") or line.startswith("#C"):
                table_name, separator, column_string = line.partition("=")
                if not separator:
                    raise ValueError(f"En-tête de table invalide : {line}")
                current_table_name = table_name
                current_columns = [
                    col.strip()
                    for col in column_string.split(metadata["delimiter"])
                ]

                if table_name not in final_data[index - 1]["tables"]:
                    final_data[index - 1]["tables"][table_name] = {
                        "columns": current_columns,
                        "rows": [],
                    }
                continue

            if current_table_name:
                values = self.parse_line(
                    line,
                    metadata["delimiter"],
                    metadata["quoteChar"]
                )

                final_data[index - 1]["tables"][current_table_name]["rows"].append(values)

                if current_table_name.startswith("#B"):
                    b_row = TableB()
                    for column, value in zip(current_columns, values):
                        if hasattr(b_row, column):
                            setattr(b_row, column, value)
                    current_detail.add_b_row(b_row)
                    for column, value in zip(current_columns, values):
                        text = self._clean_text(value)
                        if text and column not in header:
                            header[column] = text
                        if column in B_FIELDS_STANDARD and text:
                            label_version = norm_version(text)
                    self._apply_header(current_detail, header, metadata["decimalSeparator"])

                elif current_table_name == "#C":
                    c_row = TableC()
                    for column, value in zip(current_columns, values):
                        if hasattr(c_row, column):
                            setattr(c_row, column, value)
                    current_detail.add_c_row(c_row)

                    code_obs = getattr(c_row, C_FIELD_CODE_OBS, None)
                    if code_obs:
                        fam_obs = self._clean_text(code_obs)
                        code_obs = self._build_code_obs(c_row)
                        orientatio = self._build_orientation(c_row)

                        metrage = self._parse_metrage(
                            getattr(c_row, C_FIELD_METRAGE, None),
                            metadata["decimalSeparator"],
                        )

                        current_detail.code_obs = code_obs
                        current_detail.metrage = metrage
                        current_detail.fam_obs = fam_obs
                        current_detail.orientatio = orientatio
                        current_detail.quan_charg = self._clean_text(
                            getattr(c_row, C_FIELD_QUAN_CHARG, None)
                        )
                        current_detail.libel_obs = code_obs_label(
                            self._build_label_code(c_row),
                            quant1=current_detail.quan_charg,
                            quant2=self._clean_text(
                                getattr(c_row, C_FIELD_QUANT_2, None)
                            ),
                            version=label_version,
                        )
                        current_detail.rmq_obs = self._clean_text(
                            getattr(c_row, C_FIELD_RMQ_OBS, None)
                        )
                        current_detail.photo = self._clean_text(
                            getattr(c_row, C_FIELD_PHOTO, None)
                        )
                        current_detail.video_tps = self._clean_text(
                            getattr(c_row, C_FIELD_VIDEO_TPS, None)
                        )

                        self._apply_node_observation(current_detail, fam_obs)

                        defaut = DefautDetecte(
                            code_obs=code_obs,
                            metrage=metrage,
                            fam_obs=fam_obs,
                        )
                        defaut.libel_obs = current_detail.libel_obs
                        defaut.orientatio = orientatio
                        defaut.sens_ecoul = current_detail.sens_ecoul
                        defaut.quan_charg = current_detail.quan_charg
                        defaut.rmq_obs = current_detail.rmq_obs
                        defaut.precipitat = current_detail.precipitat
                        defaut.photo = current_detail.photo
                        defaut.video = current_detail.video
                        defaut.video_tps = current_detail.video_tps
                        defaut.date_obs = current_detail.date_obs
                        current_detail.add_defaut(defaut)

        # Un #Z final (séparateur après la dernière inspection) ne crée pas de
        # passage vide.
        while len(details) > 1 and not details[-1].b_rows and not details[-1].c_rows:
            details.pop()
            final_data.pop()

        # Nœuds connus seulement en fin de passage (observation BCE) : reportés
        # sur les défauts déjà créés.
        for detail in details:
            for defaut in getattr(detail, "defauts", []):
                if defaut.id_reg_ent is None:
                    defaut.id_reg_ent = detail.id_reg_ent
                if defaut.id_reg_sor is None:
                    defaut.id_reg_sor = detail.id_reg_sor
            if detail.est_lateral:
                self._resolve_lateral(detail)

        return {
            "metadata": metadata,
            "passages": final_data,
            "details": details,
        }

    def _apply_header(
        self,
        detail: Detail,
        header: Dict[str, str],
        decimal_separator: str = DEFAULT_DECIMAL_SEPARATOR,
    ) -> None:
        """
        Renseigne le détail à partir des champs d'en-tête du passage.

        Nœuds (tableau C.1) : AAB est le nœud de départ de l'inspection, AAD et
        AAF les nœuds 1 et 2, sans notion d'amont ou d'aval. Le nœud d'arrivée
        est celui des deux qui n'est pas le nœud de départ.
        """
        start = self._clean_id(header.get(B_FIELD_NOEUD_DEPART))
        node1 = self._clean_id(header.get(B_FIELD_NOEUD_1))
        node2 = self._clean_id(header.get(B_FIELD_NOEUD_2))
        if start is None:
            start = node1
        end = next((node for node in (node2, node1) if node and node != start), None)

        detail.id_reg_ent = start
        detail.id_reg_sor = end
        detail.id_troncon = self._clean_id(header.get(B_FIELD_TRONCON))
        detail.sens_ecoul = header.get(B_FIELD_SENS_ECOUL)
        detail.date_obs = header.get(B_FIELD_DATE)
        detail.video = header.get(B_FIELD_VIDEO)
        detail.precipitat = header.get(B_FIELD_PRECIPITAT)

        # Inspection latérale (annexe C.2 c) à f)) : le collecteur principal est
        # décrit comme un tronçon ordinaire ; AAH s'y mesure depuis le nœud de
        # départ AAB, comme tout emplacement longitudinal (8.1.7).
        detail.lat_aah = self._parse_metrage(header.get(B_FIELD_LAT_LONGI), decimal_separator)
        detail.lat_aai = self._clean_text(header.get(B_FIELD_LAT_HORAIRE))
        detail.lat_aat = self._clean_id(header.get(B_FIELD_NOEUD_3))
        lat_aav = self._clean_text(header.get(B_FIELD_LAT_DEPART))
        detail.lat_aav = lat_aav.upper() if lat_aav else None

    def _resolve_lateral(self, detail: Detail) -> None:
        """
        Inspection latérale : détermine d'où part l'inspection (nœud 3 ou
        raccordement au collecteur) et les métrages des deux extrémités du
        branchement, lus sur les observations BCD (nœud de départ) et BCE
        (nœud d'arrivée).

        Sens, par ordre de priorité :
          1. AAV (A : raccordement, B : nœud 3) ;
          2. BCD ou BCE dont la quantification 1 est le nœud 3 (AAT) ;
          3. par défaut, départ au raccordement (AAV-A).
        AAB ne sert pas ici : il désigne le nœud de départ du collecteur
        principal, origine de AAH.
        """
        def same_node(a: Optional[str], b: Optional[str]) -> bool:
            return a is not None and b is not None and a.strip().upper() == b.strip().upper()

        bcd = next((d for d in detail.defauts if d.fam_obs == C_CODE_NOEUD_DEPART), None)
        bce = next((d for d in detail.defauts if d.fam_obs == C_CODE_NOEUD_ARRIVEE), None)
        bcd_ref = self._clean_id(getattr(bcd, "quan_charg", None))
        bce_ref = self._clean_id(getattr(bce, "quan_charg", None))

        if detail.lat_aav in ("A", "B"):
            depart_noeud3 = detail.lat_aav == "B"
        elif same_node(bcd_ref, detail.lat_aat):
            depart_noeud3 = True
        elif same_node(bce_ref, detail.lat_aat):
            depart_noeud3 = False
        else:
            depart_noeud3 = False

        m_depart = bcd.metrage if bcd is not None else None
        m_arrivee = bce.metrage if bce is not None else None
        detail.lat_depart_noeud3 = depart_noeud3
        if depart_noeud3:
            detail.lat_m_noeud3, detail.lat_m_raccord = m_depart, m_arrivee
        else:
            detail.lat_m_noeud3, detail.lat_m_raccord = m_arrivee, m_depart

    def _apply_node_observation(self, detail: Detail, fam_obs: Optional[str]) -> None:
        """
        Méthode a) de 7.1 (tronçon identifié sans nœuds 1/2) : les observations
        BCD / BCE donnent la référence des nœuds de départ / d'arrivée en
        quantification 1.
        """
        reference = self._clean_id(detail.quan_charg)
        if not reference:
            return
        if fam_obs == C_CODE_NOEUD_DEPART and detail.id_reg_ent is None:
            detail.id_reg_ent = reference
        elif fam_obs == C_CODE_NOEUD_ARRIVEE and detail.id_reg_sor is None \
                and reference != detail.id_reg_ent:
            detail.id_reg_sor = reference

    def parse_line(self, line: str, delimiter: str, quote_char: str) -> List[str]:
        """
        Parse une ligne CSV en tenant compte des délimiteurs et des guillemets.
        Retourne une liste de valeurs.
        """
        line = line.strip("".join(ch for ch in " \t\r\n" if ch != delimiter))
        result: List[str] = []
        current = ""
        in_quotes = False

        for char in line:
            if char == quote_char:
                in_quotes = not in_quotes
            elif char == delimiter and not in_quotes:
                result.append(current.strip())
                current = ""
            else:
                current += char

        result.append(current.strip())
        return result

    def _clean_id(self, raw_value: Optional[str]) -> Optional[str]:
        """
        Nettoie un identifiant (regard/tronçon) extrait du TXT : retire les
        guillemets éventuels. Retourne None si la valeur est vide.
        """
        if raw_value is None:
            return None
        value = raw_value.strip().strip('"')
        return value if value else None

    def _parse_metrage(self, raw_value: Optional[str], decimal_separator: str) -> Optional[float]:
        """
        Convertit le champ métrage (#C, colonne I) en float, en tenant compte
        du séparateur décimal déclaré dans les métadonnées (#A4).
        Retourne None si la valeur est vide ou non convertible.
        """
        if raw_value is None:
            return None
        value = raw_value.strip().strip('"')
        if not value:
            return None
        if decimal_separator and decimal_separator != ".":
            value = value.replace(decimal_separator, ".")
        try:
            return float(value)
        except ValueError:
            return None

    def get_file_content(self, file_path: str) -> str:
        """
        Lit le fichier avec le jeu de caractères déclaré en #A1 (B.2.1,
        ex. « ISO-8859-1:1998 »), ISO-8859-1 par défaut.
        """
        with open(file_path, "rb") as file:
            raw = file.read()
        if raw.startswith(codecs.BOM_UTF8):
            return raw.decode("utf-8-sig")
        encoding = self._declared_charset(raw) or DEFAULT_CHARSET
        try:
            return raw.decode(encoding)
        except (LookupError, UnicodeDecodeError):
            return raw.decode(DEFAULT_CHARSET)

    @staticmethod
    def _declared_charset(raw: bytes) -> Optional[str]:
        """Nom de codec tiré de la ligne #A1, sans l'année de la norme ISO."""
        for line in raw[:4096].decode("ascii", errors="ignore").splitlines():
            key, separator, value = line.strip().partition("=")
            if separator and key.strip() == "#A1":
                name = value.strip().split(":")[0].strip()
                try:
                    return codecs.lookup(name).name if name else None
                except LookupError:
                    return None
        return None

    def parse_metadata(self, metadata_lines: List[str]) -> Dict[str, str]:
        """
        Parse les lignes de métadonnées (#A1, #A2, etc.).
        Retourne un dictionnaire avec les métadonnées.
        """
        metadata: Dict[str, str] = {}

        for line in metadata_lines:
            if not line.strip():
                continue

            key, separator, value = line.partition("=")
            if not separator:
                continue
            key = key.strip()

            if key == "#A1":
                metadata["charset"] = value.strip()
            elif key == "#A2":
                metadata["language"] = value.strip()
            elif key == "#A3":
                value = value.rstrip("\r\n")
                # un séparateur tabulation ou espace ne doit pas être effacé
                metadata["delimiter"] = value.strip() or value[:1]
            elif key == "#A4":
                metadata["decimalSeparator"] = value.strip()
            elif key == "#A5":
                metadata["quoteChar"] = value.strip()
            elif key == "#A6":
                metadata["version"] = value.strip()

        # #A4 et #A5 peuvent être absents (B.2.1) : valeurs par défaut.
        if not metadata.get("decimalSeparator"):
            metadata["decimalSeparator"] = DEFAULT_DECIMAL_SEPARATOR
        if not metadata.get("quoteChar"):
            metadata["quoteChar"] = DEFAULT_QUOTE_CHAR
        return metadata
