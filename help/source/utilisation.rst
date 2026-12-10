Utilisation
===========

1. Ouvrez GeoITV depuis le menu Extensions de QGIS.
2. Sélectionnez le fichier TXT d'inspection conforme à NF EN 13508-2+A1.
3. Sélectionnez la couche des regards et son champ identifiant. La couche collecteur est facultative.
4. Ajoutez, si nécessaire, les fichiers CSV de correspondance entre les identifiants ITV et SIG.
5. Lancez le traitement.

Le mode standard FullPython ajoute au projet les couches mémoire suivantes :

- ``itv_inspection`` : emprise de l'inspection ;
- ``itv_details`` : défauts géolocalisés ;
- ``itv_details_bcht`` : points de branchement BCA ;
- ``itv_details_bcht_lines`` : orientations des branchements ;
- ``itv_ids_reg`` et ``itv_ids_coll`` : tables de correspondance ITV/SIG.

Les erreurs sont signalées en rouge, les avertissements métier en orange et une exécution complète en vert.

Le mode DB legacy est disponible dans Extensions > GeoITV > Configuration. Il importe les données dans PostgreSQL/PostGIS et charge les vues SQL associées.

Fonctionnalités
---------------

Lecture des fichiers ITV
~~~~~~~~~~~~~~~~~~~~~~~~

- Lecture des fichiers TXT NF EN 13508-2+A1 selon l'annexe B de la norme : jeu de caractères déclaré (``#A1``), séparateurs de champ et décimal, caractère de citation (``#A3`` à ``#A5``), colonnes des en-têtes dans un ordre quelconque.
- Identification des nœuds par AAD/AAF ou, à défaut, par les observations BCD/BCE (nœuds de départ et d'arrivée).
- Libellés lisibles des codes d'observation, du sens d'inspection et des précipitations (voir ci-dessous).

Géolocalisation
~~~~~~~~~~~~~~~

- **Défauts** placés au métrage depuis le regard de départ, le long du collecteur SIG lorsqu'il est fourni, sinon en ligne droite entre les deux regards. Le métrage est plafonné à la longueur du tronçon.
- **Inspections dans les deux sens** : chaque passage est placé depuis son propre nœud de départ (AAB), qu'il suive le sens de l'écoulement ou qu'il remonte à contre-courant. Une inspection interrompue (BDC) puis reprise depuis l'autre regard est donc correctement reconstituée sur le même tronçon.
- **Branchements BCA** : point au métrage du raccordement et flèche d'orientation selon la position horaire.
- **Inspections latérales** (branchement inspecté comme un passage distinct, champs AAH, AAT et AAV) : les observations sont placées sur le branchement, du nœud 3 (AAT) au point de raccordement situé à AAH mètres du nœud de départ sur le collecteur. Les métrages sont comptés depuis le centre du nœud de départ et mis à l'échelle de la longueur SIG du branchement ; le sens est lu dans AAV, à défaut dans BCD/BCE.
- **Emprise** de l'inspection.

Données SIG et contrôles
~~~~~~~~~~~~~~~~~~~~~~~~

- Jointure avec les couches SIG de regards et, facultativement, de collecteurs, que leurs identifiants soient textuels ou numériques.
- Import de fichiers CSV de correspondance entre identifiants ITV et SIG.
- Signalement des correspondances SIG absentes et des écarts de longueur de tronçon supérieurs à 2 m entre l'ITV et le SIG.
- Styles QGIS fournis pour les couches de résultats.

Libellés des codes d'observation
--------------------------------

En mode FullPython, le champ ``libel_obs`` des défauts (et ``libelle`` des branchements) est renseigné à partir du code d'observation, par exemple ``BCA-A-A`` devient « Branchement : culotte, ouvert ». Les étiquettes affichent ce libellé, ou le code brut lorsque le code principal est inconnu. Si une caractérisation n'est pas connue, le code exact est ajouté entre parenthèses, par exemple « Niveau d'eau (BDD-E) ».

Le dictionnaire est le fichier ``resources/code_obs_libelles.csv`` du plugin (UTF-8, séparateur ``;``), modifiable sans toucher au code. Les lignes au libellé vide sont des caractérisations rencontrées dans des fichiers réels, restant à renseigner d'après la norme.
