-- GeoITV : migration du schéma itv de la version 1.1.0 vers la version 1.1.1.
-- SPDX-License-Identifier: MIT
--
-- À exécuter une seule fois sur une base créée avec create_schema_itv.sql de la
-- version 1.1.0, par un rôle propriétaire des objets du schéma itv. Une base
-- neuve se crée directement avec create_schema_itv.sql (1.1.1), sans ce script.
--
-- Le script ne modifie aucune table ni aucune donnée : il remplace la fonction
-- get_defect_positions et les vues v_itv_details et v_itv_physiq_reg, et ajoute
-- les fonctions lateral_raccord_point, lateral_fraction et lateral_point. Il
-- s'exécute dans une transaction : en cas d'erreur, rien n'est modifié.
--
-- Changements :
--   - passages à contre-courant : le nœud d'arrivée (id_reg_sor) est déterminé
--     à partir de AAD/AAF au lieu de toujours prendre AAF ;
--   - inspections latérales (AAH, AAT, AAV) : observations placées sur le
--     branchement, du nœud 3 au point de raccordement sur le collecteur ;
--     le nœud 3 est ajouté aux regards physiques (v_itv_physiq_reg).

BEGIN;

-- Nouvelles fonctions des inspections latérales

-- Inspection latérale : point de raccordement sur le collecteur principal, à
-- p_aah mètres de p_depart (nœud de départ AAB) vers p_autre. p_ligne est le
-- collecteur SIG s'il est connu (son sens de numérisation est indifférent),
-- sinon une ligne droite entre les deux regards est utilisée.
CREATE OR REPLACE FUNCTION itv.lateral_raccord_point(p_ligne public.geometry, p_depart public.geometry, p_autre public.geometry, p_aah numeric) RETURNS public.geometry
    LANGUAGE plpgsql IMMUTABLE
    AS $$
DECLARE
    v_ligne public.geometry;
    v_longueur double precision;
BEGIN
    IF p_depart IS NULL OR p_autre IS NULL OR p_aah IS NULL THEN
        RETURN NULL;
    END IF;

    IF p_ligne IS NOT NULL AND GeometryType(p_ligne) = 'LINESTRING' AND ST_Length(p_ligne) > 0 THEN
        v_ligne := p_ligne;
        IF NOT (ST_Distance(ST_StartPoint(v_ligne), p_depart) < ST_Distance(ST_StartPoint(v_ligne), p_autre)) THEN
            v_ligne := ST_Reverse(v_ligne);
        END IF;
    ELSE
        v_ligne := ST_MakeLine(p_depart, p_autre);
    END IF;

    v_longueur := ST_Length(v_ligne);
    IF v_longueur IS NULL OR v_longueur <= 0 THEN
        RETURN p_depart;
    END IF;

    RETURN ST_LineInterpolatePoint(v_ligne, LEAST(GREATEST(p_aah::double precision, 0), v_longueur) / v_longueur);
END;
$$;

-- Inspection latérale : fraction (0 = nœud 3, 1 = raccordement) du segment
-- nœud 3 -> raccordement où placer une observation. Les métrages sont comptés
-- depuis le centre du nœud de départ ; le métrage de l'extrémité d'arrivée
-- (BCE), s'il est connu, est calé sur cette extrémité (mise à l'échelle) ;
-- sinon le métrage est pris en mètres depuis le départ, plafonné.
-- Même logique que utils/lateral.py:lateral_fraction.
CREATE OR REPLACE FUNCTION itv.lateral_fraction(p_metrage numeric, p_longueur double precision, p_depart_noeud3 boolean, p_m_noeud3 numeric, p_m_raccord numeric) RETURNS double precision
    LANGUAGE plpgsql IMMUTABLE
    AS $$
DECLARE
    v_m_arrivee double precision;
    v_s double precision;
BEGIN
    IF p_metrage IS NULL THEN
        RETURN NULL;
    END IF;

    IF p_depart_noeud3 THEN
        v_m_arrivee := p_m_raccord;
    ELSE
        v_m_arrivee := p_m_noeud3;
    END IF;

    IF v_m_arrivee IS NOT NULL AND v_m_arrivee > 0 THEN
        v_s := p_metrage / v_m_arrivee;
    ELSIF p_longueur > 0 THEN
        v_s := p_metrage / p_longueur;
    ELSE
        v_s := 0;
    END IF;
    v_s := LEAST(GREATEST(v_s, 0), 1);

    IF p_depart_noeud3 THEN
        RETURN v_s;
    END IF;
    RETURN 1 - v_s;
END;
$$;

-- Inspection latérale : position d'une observation sur le segment nœud 3 ->
-- raccordement. Sans nœud 3 localisé, l'observation est placée au raccordement ;
-- sans raccordement localisable (AAH absent), sur le nœud 3.
CREATE OR REPLACE FUNCTION itv.lateral_point(p_noeud3 public.geometry, p_raccord public.geometry, p_metrage numeric, p_depart_noeud3 boolean, p_m_noeud3 numeric, p_m_raccord numeric) RETURNS public.geometry
    LANGUAGE plpgsql IMMUTABLE
    AS $$
DECLARE
    v_longueur double precision;
    v_t double precision;
BEGIN
    IF p_raccord IS NULL THEN
        RETURN p_noeud3;
    END IF;
    IF p_noeud3 IS NULL THEN
        RETURN p_raccord;
    END IF;

    v_longueur := ST_Distance(p_noeud3, p_raccord);
    IF v_longueur IS NULL OR v_longueur <= 0 THEN
        RETURN p_raccord;
    END IF;

    v_t := itv.lateral_fraction(p_metrage, v_longueur, COALESCE(p_depart_noeud3, false), p_m_noeud3, p_m_raccord);
    IF v_t IS NULL THEN
        RETURN NULL;
    END IF;
    RETURN ST_LineInterpolatePoint(ST_MakeLine(p_noeud3, p_raccord), v_t);
END;
$$;

-- Positions des défauts : passages ordinaires et inspections latérales

CREATE OR REPLACE FUNCTION itv.get_defect_positions(inspection_gid_input integer) RETURNS TABLE(inspection_gid integer, id_reg_ent text, id_reg_sor text, id_troncon text, metrage numeric, x double precision, y double precision, n_passage text, sens_ecoul text, type_obs text, fam_obs text, code_obs text, libel_obs text, quan_charg text, rmq_obs text, orientatio text, precipitat text, photo text, video text, video_tps text, date_obs text, code_insee character varying, geom public.geometry)
    LANGUAGE plpgsql
    AS $$
DECLARE
    coll_table text;
    coll_gid_column text;
    reg_table text;
    reg_gid_column text;
    v_shp_reg_id_fieldname text;
    v_shp_coll_id_fieldname text;
    sql_query text;
    srid integer;
    coll_expr text;
    lat_query text;
BEGIN
    -- Récupérer les noms des tables et des champs personnalisés depuis itv.inspection
    SELECT shp_coll_table, shp_reg_table, shp_reg_id_fieldname, shp_coll_id_fieldname
    INTO coll_table, reg_table, v_shp_reg_id_fieldname, v_shp_coll_id_fieldname
    FROM itv.inspection
    WHERE gid = inspection_gid_input;
    
    -- Déterminer la colonne à utiliser pour la table de collecte
    IF coll_table IS NOT NULL AND trim(coll_table) <> '' THEN
        IF v_shp_coll_id_fieldname IS NOT NULL AND trim(v_shp_coll_id_fieldname) <> '' THEN
            coll_gid_column := LOWER(v_shp_coll_id_fieldname);
        ELSE
            SELECT column_name INTO coll_gid_column
            FROM information_schema.columns
            WHERE table_schema = 'itv' AND table_name = coll_table AND column_name IN ('numero', 'ident', 'gid')
            LIMIT 1;
        END IF;
    END IF;

    -- Déterminer la colonne à utiliser pour la table de regard
    IF reg_table IS NOT NULL AND trim(reg_table) <> '' THEN
        IF v_shp_reg_id_fieldname IS NOT NULL AND trim(v_shp_reg_id_fieldname) <> '' THEN
            reg_gid_column := LOWER(v_shp_reg_id_fieldname);
        ELSE
            SELECT column_name INTO reg_gid_column
            FROM information_schema.columns
            WHERE table_schema = 'itv' AND table_name = reg_table AND column_name IN ('numero', 'ident', 'gid')
            LIMIT 1;
        END IF;
    END IF;

    -- Récupérer le SRID des géométries de la table de collecte si présente, sinon des regards
    IF coll_table IS NOT NULL AND trim(coll_table) <> '' THEN
        EXECUTE format('SELECT ST_SRID(geom) FROM itv.%I LIMIT 1', coll_table) INTO srid;
    ELSE
        EXECUTE format('SELECT ST_SRID(geom) FROM itv.%I LIMIT 1', reg_table) INTO srid;
    END IF;

    -- Construire la requête SQL dynamique selon la présence du collecteur
    IF coll_table IS NOT NULL AND trim(coll_table) <> '' THEN
        -- Avec collecteur (comportement actuel)
        sql_query := format('
            WITH inspection_data AS (
                SELECT
                    v_itv_details.inspection_gid,
                    v_itv_details.id_reg_ent::text,
                    v_itv_details.id_reg_sor::text,
                    v_itv_details.id_troncon::text,
                    v_itv_details.metrage::numeric,
                    v_itv_details.n_passage::text,
                    v_itv_details.sens_ecoul::text,
                    v_itv_details.type_obs::text,
                    v_itv_details.fam_obs::text,
                    v_itv_details.code_obs::text,
                    v_itv_details.libel_obs::text,
                    v_itv_details.quan_charg::text,
                    v_itv_details.rmq_obs::text,
                    v_itv_details.orientatio::text,
                    v_itv_details.precipitat::text,
                    v_itv_details.photo::text,
                    v_itv_details.video::text,
                    v_itv_details.video_tps::text,
                    v_itv_details.date_obs::text,
                    ST_LineMerge(reseau.geom) AS troncon_geom,
                    regard_ent.geom AS regard_entrant_geom,
                    regard_sor.geom AS regard_sortant_geom,
                    CAST(%s AS integer) AS srid
                FROM
                    itv.v_itv_details
                JOIN
                    itv.ids_coll ids_reseau ON ids_reseau.id_itv = v_itv_details.id_troncon AND ids_reseau.id_sig IS NOT NULL
                JOIN
                    itv.ids_reg ids_regard_ent ON ids_regard_ent.id_itv = v_itv_details.id_reg_ent AND ids_regard_ent.id_sig IS NOT NULL
                JOIN
                    itv.ids_reg ids_regard_sor ON ids_regard_sor.id_itv = v_itv_details.id_reg_sor AND ids_regard_sor.id_sig IS NOT NULL
                JOIN
                    itv.%I reseau ON reseau.%I::text = ids_reseau.id_sig::text
                JOIN
                    itv.%I regard_ent ON regard_ent.%I::text = ids_regard_ent.id_sig::text
                JOIN
                    itv.%I regard_sor ON regard_sor.%I::text = ids_regard_sor.id_sig::text
                WHERE
                    v_itv_details.inspection_gid = %L
                    AND reseau.geom IS NOT NULL
                    AND regard_ent.geom IS NOT NULL
                    AND regard_sor.geom IS NOT NULL
                    AND fam_obs !~~ ''BCA''::text
                    AND NOT v_itv_details.est_lateral
            ),
            inspection_with_direction AS (
                SELECT
                    *,
                    CASE
                        WHEN srid = 4326 THEN
                            CASE
                                WHEN ST_Distance(
                                    ST_Transform(ST_StartPoint(troncon_geom), 2154),
                                    ST_Transform(regard_entrant_geom, 2154)
                                ) < ST_Distance(
                                    ST_Transform(ST_StartPoint(troncon_geom), 2154),
                                    ST_Transform(regard_sortant_geom, 2154)
                                )
                                THEN ''forward''
                                ELSE ''reverse''
                            END
                        ELSE
                            CASE
                                WHEN ST_Distance(ST_StartPoint(troncon_geom), regard_entrant_geom) < ST_Distance(ST_StartPoint(troncon_geom), regard_sortant_geom)
                                THEN ''forward''
                                ELSE ''reverse''
                            END
                    END AS direction
                FROM
                    inspection_data
            ),
            defect_positions AS (
                SELECT
                    *,
                    CASE
                        WHEN srid = 4326 THEN
                            CASE
                                WHEN direction = ''forward''
                                THEN ST_LineInterpolatePoint(
                                    ST_Transform(troncon_geom, 2154),
                                    LEAST(metrage, ST_Length(ST_Transform(troncon_geom, 2154))) / ST_Length(ST_Transform(troncon_geom, 2154))
                                )::geometry(Point, 2154)
                                ELSE ST_LineInterpolatePoint(
                                    ST_Reverse(ST_Transform(troncon_geom, 2154)),
                                    LEAST(metrage, ST_Length(ST_Transform(troncon_geom, 2154))) / ST_Length(ST_Transform(troncon_geom, 2154))
                                )::geometry(Point, 2154)
                            END
                        ELSE
                            CASE
                                WHEN direction = ''forward''
                                THEN ST_LineInterpolatePoint(
                                    troncon_geom,
                                    LEAST(metrage, ST_Length(troncon_geom)) / ST_Length(troncon_geom)
                                )::geometry(Point, %s)
                                ELSE ST_LineInterpolatePoint(
                                    ST_Reverse(troncon_geom),
                                    LEAST(metrage, ST_Length(troncon_geom)) / ST_Length(troncon_geom)
                                )::geometry(Point, %s)
                            END
                    END AS geom
                FROM
                    inspection_with_direction
            ),
            defect_positions_with_code_insee AS (
                SELECT
                    dp.*,
                    c.insee_com
                FROM
                    defect_positions dp
                LEFT JOIN
                    itv.commune c ON ST_Intersects(dp.geom, c.geom)
            )
            SELECT DISTINCT
                inspection_gid,
                id_reg_ent,
                id_reg_sor,
                id_troncon,
                metrage,
                ST_X(geom) AS x,
                ST_Y(geom) AS y,
                n_passage,
                sens_ecoul,
                type_obs,
                fam_obs,
                code_obs,
                libel_obs,
                quan_charg,
                rmq_obs,
                orientatio,
                precipitat,
                photo,
                video,
                video_tps,
                date_obs,
                insee_com AS code_insee,
                CASE
                    WHEN srid = 4326 THEN ST_Transform(geom, 4326)
                    ELSE geom
                END AS geom
            FROM
                defect_positions_with_code_insee;
        ', srid, coll_table, coll_gid_column, reg_table, reg_gid_column, reg_table, reg_gid_column, inspection_gid_input, srid, srid);
    ELSE
        -- Sans collecteur : interpolation entre les deux regards
        sql_query := format('
            WITH inspection_data AS (
                SELECT
                    v_itv_details.inspection_gid,
                    v_itv_details.id_reg_ent::text,
                    v_itv_details.id_reg_sor::text,
                    NULL::text AS id_troncon,
                    v_itv_details.metrage::numeric,
                    v_itv_details.n_passage::text,
                    v_itv_details.sens_ecoul::text,
                    v_itv_details.type_obs::text,
                    v_itv_details.fam_obs::text,
                    v_itv_details.code_obs::text,
                    v_itv_details.libel_obs::text,
                    v_itv_details.quan_charg::text,
                    v_itv_details.rmq_obs::text,
                    v_itv_details.orientatio::text,
                    v_itv_details.precipitat::text,
                    v_itv_details.photo::text,
                    v_itv_details.video::text,
                    v_itv_details.video_tps::text,
                    v_itv_details.date_obs::text,
                    ST_GeometryN(regard_ent.geom,1) AS regard_entrant_geom,
                    ST_GeometryN(regard_sor.geom,1) AS regard_sortant_geom,
                    CAST(%s AS integer) AS srid
                FROM
                    itv.v_itv_details
                JOIN
                    itv.ids_reg ids_regard_ent ON ids_regard_ent.id_itv = v_itv_details.id_reg_ent AND ids_regard_ent.id_sig IS NOT NULL
                JOIN
                    itv.ids_reg ids_regard_sor ON ids_regard_sor.id_itv = v_itv_details.id_reg_sor AND ids_regard_sor.id_sig IS NOT NULL
                JOIN
                    itv.%I regard_ent ON regard_ent.%I::text = ids_regard_ent.id_sig::text
                JOIN
                    itv.%I regard_sor ON regard_sor.%I::text = ids_regard_sor.id_sig::text
                WHERE
                    v_itv_details.inspection_gid = %L
                    AND regard_ent.geom IS NOT NULL
                    AND regard_sor.geom IS NOT NULL
                    AND fam_obs !~~ ''BCA''::text
                    AND NOT v_itv_details.est_lateral
            ),
            defect_positions AS (
                SELECT
                    *,
                    CASE
                        WHEN srid = 4326 THEN
                            CASE
                                WHEN ST_Length(ST_MakeLine(ST_Transform(regard_entrant_geom, 2154), ST_Transform(regard_sortant_geom, 2154))) > 0 THEN
                                    ST_LineInterpolatePoint(
                                        ST_MakeLine(
                                            ST_Transform(regard_entrant_geom, 2154),
                                            ST_Transform(regard_sortant_geom, 2154)
                                        ),
                                        LEAST(metrage, ST_Length(ST_MakeLine(ST_Transform(regard_entrant_geom, 2154), ST_Transform(regard_sortant_geom, 2154)))) / ST_Length(ST_MakeLine(ST_Transform(regard_entrant_geom, 2154), ST_Transform(regard_sortant_geom, 2154)))
                                    )::geometry(Point, 2154)
                                ELSE
                                    ST_Transform(regard_entrant_geom, 2154)
                            END
                        ELSE
                            CASE
                                WHEN ST_Length(ST_MakeLine(regard_entrant_geom, regard_sortant_geom)) > 0 THEN
                                    ST_LineInterpolatePoint(
                                        ST_MakeLine(regard_entrant_geom, regard_sortant_geom),
                                        LEAST(metrage, ST_Length(ST_MakeLine(regard_entrant_geom, regard_sortant_geom))) / ST_Length(ST_MakeLine(regard_entrant_geom, regard_sortant_geom))
                                    )::geometry(Point, %s)
                                ELSE
                                    regard_entrant_geom
                            END
                    END AS geom
                FROM
                    inspection_data
            ),
            defect_positions_with_code_insee AS (
                SELECT
                    dp.*,
                    c.insee_com
                FROM
                    defect_positions dp
                LEFT JOIN
                    itv.commune c ON ST_Intersects(dp.geom, c.geom)
            )
            SELECT DISTINCT
                inspection_gid,
                id_reg_ent,
                id_reg_sor,
                id_troncon,
                metrage,
                ST_X(geom) AS x,
                ST_Y(geom) AS y,
                n_passage,
                sens_ecoul,
                type_obs,
                fam_obs,
                code_obs,
                libel_obs,
                quan_charg,
                rmq_obs,
                orientatio,
                precipitat,
                photo,
                video,
                video_tps,
                date_obs,
                insee_com AS code_insee,
                CASE
                    WHEN srid = 4326 THEN ST_Transform(geom, 4326)
                    ELSE geom
                END AS geom
            FROM
                defect_positions_with_code_insee;
        ', srid, reg_table, reg_gid_column, reg_table, reg_gid_column, inspection_gid_input, srid);
    END IF;

    -- Exécuter la requête SQL dynamique
    RETURN QUERY EXECUTE sql_query;

    -- Inspections latérales (branchements inspectés comme des passages à part,
    -- annexe C.2 c) à f)) : observations placées sur le segment nœud 3 (AAT)
    -- -> raccordement, à AAH mètres du nœud de départ sur le collecteur
    -- principal. Même logique que DefectGeometryCalculator._lateral_point.
    IF reg_table IS NULL OR trim(reg_table) = '' OR reg_gid_column IS NULL THEN
        RETURN;
    END IF;

    -- Collecteur principal : tronçon SIG d'un passage ordinaire entre les mêmes
    -- nœuds, dans un sens ou l'autre ; à défaut, ligne droite entre les regards.
    IF coll_table IS NOT NULL AND trim(coll_table) <> '' AND coll_gid_column IS NOT NULL THEN
        coll_expr := format($c$(
            SELECT ST_GeometryN(ST_LineMerge(r.geom), 1)
            FROM itv.v_itv_details v2
            JOIN itv.ids_coll ic ON ic.id_itv = v2.id_troncon AND ic.id_sig IS NOT NULL
            JOIN itv.%I r ON r.%I::text = ic.id_sig::text
            WHERE v2.inspection_gid = %L
              AND NOT v2.est_lateral
              AND r.geom IS NOT NULL
              AND ((v2.id_reg_ent::text = s.noeud_depart AND v2.id_reg_sor::text = s.noeud_autre)
                OR (v2.id_reg_ent::text = s.noeud_autre AND v2.id_reg_sor::text = s.noeud_depart))
            LIMIT 1)$c$, coll_table, coll_gid_column, inspection_gid_input);
    ELSE
        coll_expr := 'NULL::geometry';
    END IF;

    lat_query := format($q$
        WITH lat_obs AS (
            SELECT v.*
            FROM itv.v_itv_details v
            WHERE v.inspection_gid = %1$L
              AND v.est_lateral
        ),
        lat_passage AS (
            SELECT
                o.n_passage,
                min(o.id_reg_ent::text) AS noeud_depart,
                min(o.id_reg_sor::text) AS noeud_autre,
                min(o.lat_aah) AS aah,
                min(o.lat_aat::text) AS aat,
                min(o.lat_aav::text) AS aav,
                (array_agg(o.metrage::numeric ORDER BY o.metrage::numeric) FILTER (WHERE o.fam_obs = 'BCD'))[1] AS m_bcd,
                (array_agg(o.quan_charg::text ORDER BY o.metrage::numeric) FILTER (WHERE o.fam_obs = 'BCD'))[1] AS ref_bcd,
                (array_agg(o.metrage::numeric ORDER BY o.metrage::numeric) FILTER (WHERE o.fam_obs = 'BCE'))[1] AS m_bce,
                (array_agg(o.quan_charg::text ORDER BY o.metrage::numeric) FILTER (WHERE o.fam_obs = 'BCE'))[1] AS ref_bce
            FROM lat_obs o
            GROUP BY o.n_passage
        ),
        lat_sens AS (
            -- Départ : AAV, sinon BCD / BCE qui cite le nœud 3, sinon le raccordement
            SELECT
                p.*,
                CASE
                    WHEN p.aav = 'B' THEN true
                    WHEN p.aav = 'A' THEN false
                    WHEN upper(btrim(p.ref_bcd)) = upper(btrim(p.aat)) THEN true
                    WHEN upper(btrim(p.ref_bce)) = upper(btrim(p.aat)) THEN false
                    ELSE false
                END AS depart_noeud3
            FROM lat_passage p
        ),
        lat_geom AS (
            SELECT
                s.*,
                CASE WHEN s.depart_noeud3 THEN s.m_bcd ELSE s.m_bce END AS m_noeud3,
                CASE WHEN s.depart_noeud3 THEN s.m_bce ELSE s.m_bcd END AS m_raccord,
                CASE WHEN %4$s = 4326 THEN ST_Transform(r_dep.g, 2154) ELSE r_dep.g END AS g_depart,
                CASE WHEN %4$s = 4326 THEN ST_Transform(r_aut.g, 2154) ELSE r_aut.g END AS g_autre,
                CASE WHEN %4$s = 4326 THEN ST_Transform(r_n3.g, 2154) ELSE r_n3.g END AS g_noeud3,
                CASE WHEN %4$s = 4326 THEN ST_Transform(r_coll.g, 2154) ELSE r_coll.g END AS g_coll
            FROM lat_sens s
            LEFT JOIN LATERAL (
                SELECT ST_GeometryN(r.geom, 1) AS g
                FROM itv.ids_reg i
                JOIN itv.%2$I r ON r.%3$I::text = i.id_sig::text
                WHERE i.id_itv::text = s.noeud_depart AND i.id_sig IS NOT NULL AND r.geom IS NOT NULL
                ORDER BY (i.inspection_gid = %1$L) DESC NULLS LAST
                LIMIT 1
            ) r_dep ON true
            LEFT JOIN LATERAL (
                SELECT ST_GeometryN(r.geom, 1) AS g
                FROM itv.ids_reg i
                JOIN itv.%2$I r ON r.%3$I::text = i.id_sig::text
                WHERE i.id_itv::text = s.noeud_autre AND i.id_sig IS NOT NULL AND r.geom IS NOT NULL
                ORDER BY (i.inspection_gid = %1$L) DESC NULLS LAST
                LIMIT 1
            ) r_aut ON true
            LEFT JOIN LATERAL (
                SELECT ST_GeometryN(r.geom, 1) AS g
                FROM itv.ids_reg i
                JOIN itv.%2$I r ON r.%3$I::text = i.id_sig::text
                WHERE i.id_itv::text = s.aat AND i.id_sig IS NOT NULL AND r.geom IS NOT NULL
                ORDER BY (i.inspection_gid = %1$L) DESC NULLS LAST
                LIMIT 1
            ) r_n3 ON true
            LEFT JOIN LATERAL (SELECT %5$s AS g) r_coll ON true
        ),
        lat_raccord AS (
            SELECT
                g.*,
                itv.lateral_raccord_point(g.g_coll, g.g_depart, g.g_autre, g.aah) AS g_raccord
            FROM lat_geom g
        ),
        lat_pos AS (
            SELECT
                o.*,
                itv.lateral_point(r.g_noeud3, r.g_raccord, o.metrage::numeric, r.depart_noeud3, r.m_noeud3, r.m_raccord) AS g_work
            FROM lat_obs o
            JOIN lat_raccord r ON r.n_passage = o.n_passage
            WHERE o.fam_obs !~~ 'BCA'
        )
        SELECT DISTINCT
            p.inspection_gid,
            p.id_reg_ent::text,
            p.id_reg_sor::text,
            p.id_troncon::text,
            p.metrage::numeric,
            ST_X(p.g_work) AS x,
            ST_Y(p.g_work) AS y,
            p.n_passage::text,
            p.sens_ecoul::text,
            p.type_obs::text,
            p.fam_obs::text,
            p.code_obs::text,
            p.libel_obs::text,
            p.quan_charg::text,
            p.rmq_obs::text,
            p.orientatio::text,
            p.precipitat::text,
            p.photo::text,
            p.video::text,
            p.video_tps::text,
            p.date_obs::text,
            c.insee_com AS code_insee,
            CASE WHEN %4$s = 4326 THEN ST_Transform(p.g_work, 4326) ELSE p.g_work END AS geom
        FROM lat_pos p
        LEFT JOIN itv.commune c ON ST_Intersects(p.g_work, c.geom)
        WHERE p.g_work IS NOT NULL
    $q$, inspection_gid_input, reg_table, reg_gid_column, COALESCE(srid, 0), coll_expr);

    RETURN QUERY EXECUTE lat_query;
END;
$$;

-- Détails ITV : nœud d'arrivée selon AAD/AAF, colonnes des inspections latérales
-- ajoutées en fin de vue (lat_aah, lat_aat, lat_aav, est_lateral).

CREATE OR REPLACE VIEW itv.v_itv_details AS
 SELECT row_number() OVER () AS gid,
    inspection.gid AS inspection_gid,
    passage.n_passage,
    "B01"."AAK" AS sens_ecoul,
    -- Nœuds (NF EN 13508-2+A1, tableau C.1) : AAB est le nœud de départ, AAD et
    -- AAF les nœuds 1 et 2 sans notion de sens. Le nœud d'arrivée est celui des
    -- deux qui n'est pas AAB (même logique que FileParser._apply_header).
    (COALESCE(NULLIF(("B01"."AAB")::text, ''::text), NULLIF(("B01"."AAD")::text, ''::text)))::character varying(50) AS id_reg_ent,
    (CASE
        WHEN ((NULLIF(("B01"."AAF")::text, ''::text) IS NOT NULL) AND (("B01"."AAF")::text IS DISTINCT FROM COALESCE(NULLIF(("B01"."AAB")::text, ''::text), NULLIF(("B01"."AAD")::text, ''::text)))) THEN ("B01"."AAF")::text
        WHEN ((NULLIF(("B01"."AAD")::text, ''::text) IS NOT NULL) AND (("B01"."AAD")::text IS DISTINCT FROM COALESCE(NULLIF(("B01"."AAB")::text, ''::text), NULLIF(("B01"."AAD")::text, ''::text)))) THEN ("B01"."AAD")::text
        ELSE NULL::text
    END)::character varying(50) AS id_reg_sor,
    "B01"."AAA" AS id_troncon,
    NULL::text AS type_obs,
    "C"."A" AS fam_obs,
    concat("C"."A",
        CASE
            WHEN (("C"."B" IS NOT NULL) AND (("C"."B")::text <> ''::text)) THEN ('-'::text || ("C"."B")::text)
            ELSE ''::text
        END,
        CASE
            WHEN (("C"."C" IS NOT NULL) AND (("C"."C")::text <> ''::text)) THEN ('-'::text || ("C"."C")::text)
            ELSE ''::text
        END) AS code_obs,
    NULL::text AS libel_obs,
    "C"."D" AS quan_charg,
    "C"."F" AS rmq_obs,
    concat(
        CASE
            WHEN (("C"."G" IS NOT NULL) AND (("C"."G")::text <> ''::text)) THEN (lpad(("C"."G")::text, 2, '0'::text) || 'h'::text)
            ELSE ''::text
        END,
        CASE
            WHEN (("C"."H" IS NOT NULL) AND (("C"."H")::text <> ''::text) AND (("C"."G" IS NULL) OR (("C"."G")::text ~~ ''::text))) THEN (lpad(("C"."H")::text, 2, '0'::text) || 'h'::text)
            WHEN (("C"."H" IS NOT NULL) AND (("C"."H")::text <> ''::text) AND ("C"."G" IS NOT NULL) AND (("C"."G")::text <> ''::text)) THEN (('-'::text || lpad(("C"."H")::text, 2, '0'::text)) || 'h'::text)
            ELSE ''::text
        END) AS orientatio,
    "C"."I" AS metrage,
    "B04"."ADA" AS precipitat,
    "C"."M" AS photo,
    "B02"."ABS" AS video,
    "C"."N" AS video_tps,
    "B02"."ABF" AS date_obs,
    -- Inspection latérale (annexe C.2 c) à f)) : id_reg_ent / id_reg_sor sont
    -- alors les nœuds du collecteur principal, AAH la position du raccordement
    -- depuis id_reg_ent (8.1.7), AAT le nœud 3, AAV le point de départ.
    (CASE
        WHEN (btrim(("B01"."AAH")::text) ~ '^-?[0-9]+([.,][0-9]+)?$'::text) THEN (replace(btrim(("B01"."AAH")::text), ','::text, '.'::text))::numeric
        ELSE NULL::numeric
    END) AS lat_aah,
    (NULLIF(("B01"."AAT")::text, ''::text))::character varying(50) AS lat_aat,
    (upper(NULLIF(btrim(("B01"."AAV")::text), ''::text)))::character varying(15) AS lat_aav,
    ((NULLIF(("B01"."AAT")::text, ''::text) IS NOT NULL) OR COALESCE((btrim(("B01"."AAH")::text) ~ '^-?[0-9]+([.,][0-9]+)?$'::text), false)) AS est_lateral
   FROM ((((((itv."B01"
     JOIN itv.passage ON (("B01".passage_gid = passage.gid)))
     JOIN itv.inspection ON ((passage.inspection_gid = inspection.gid)))
     JOIN itv."B02" ON (("B02".passage_gid = passage.gid)))
     JOIN itv."B03" ON (("B03".passage_gid = passage.gid)))
     JOIN itv."B04" ON (("B04".passage_gid = passage.gid)))
     JOIN itv."C" ON (("C".passage_gid = passage.gid)));

-- Regards physiques : ajout du nœud 3 des inspections latérales

CREATE OR REPLACE VIEW itv.v_itv_physiq_reg AS
 WITH union_reg AS (
         SELECT inspection.gid AS inspection_gid,
            ("B01"."AAD")::text AS id_regard,
            NULLIF(("B03"."ACH")::text, 'NaN'::text) AS profondeur,
            NULL::character varying(1) AS forme,
            "B01"."AAJ" AS nom_voie
           FROM (((((itv."B01"
             JOIN itv."B02" ON (("B02".passage_gid = "B01".passage_gid)))
             JOIN itv."B03" ON (("B03".passage_gid = "B01".passage_gid)))
             JOIN itv."B04" ON (("B04".passage_gid = "B01".passage_gid)))
             JOIN itv.passage ON ((passage.gid = "B01".passage_gid)))
             JOIN itv.inspection ON ((inspection.gid = passage.inspection_gid)))
          WHERE (("B01"."AAD" IS NOT NULL) AND (("B01"."AAD")::text <> ''::text))
        UNION ALL
         SELECT inspection.gid AS gid_inspection,
            ("B01"."AAF")::text AS id_regard,
            NULLIF(("B03"."ACI")::text, 'NaN'::text) AS profondeur,
            NULL::character varying(1) AS forme,
            "B01"."AAJ" AS nom_voie
           FROM (((((itv."B01"
             JOIN itv."B02" ON (("B02".passage_gid = "B01".passage_gid)))
             JOIN itv."B03" ON (("B03".passage_gid = "B01".passage_gid)))
             JOIN itv."B04" ON (("B04".passage_gid = "B01".passage_gid)))
             JOIN itv.passage ON ((passage.gid = "B01".passage_gid)))
             JOIN itv.inspection ON ((inspection.gid = passage.inspection_gid)))
          WHERE (("B01"."AAF" IS NOT NULL) AND (("B01"."AAF")::text <> ''::text))
        UNION ALL
         -- Nœud 3 d'une inspection latérale (ex. avaloir), autre extrémité du branchement
         SELECT inspection.gid AS gid_inspection,
            ("B01"."AAT")::text AS id_regard,
            NULL::text AS profondeur,
            NULL::character varying(1) AS forme,
            "B01"."AAJ" AS nom_voie
           FROM ((itv."B01"
             JOIN itv.passage ON ((passage.gid = "B01".passage_gid)))
             JOIN itv.inspection ON ((inspection.gid = passage.inspection_gid)))
          WHERE (("B01"."AAT" IS NOT NULL) AND (("B01"."AAT")::text <> ''::text))
        )
 SELECT row_number() OVER () AS gid,
    union_reg.inspection_gid,
    union_reg.id_regard,
    COALESCE(max(NULLIF(union_reg.profondeur, ''::text)), NULL::text) AS profondeur,
    NULL::text AS dimension,
    union_reg.forme,
    union_reg.nom_voie,
    itv.get_id_sig('ids_reg'::text, (union_reg.id_regard)::character varying, union_reg.inspection_gid) AS id_sig
   FROM union_reg
  GROUP BY union_reg.inspection_gid, union_reg.id_regard, union_reg.forme, union_reg.nom_voie, (itv.get_id_sig('ids_reg'::text, (union_reg.id_regard)::character varying, union_reg.inspection_gid));

COMMIT;
