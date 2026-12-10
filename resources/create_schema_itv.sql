-- GeoITV database schema for PostgreSQL with PostGIS.
-- SPDX-License-Identifier: MIT
-- Run this script on an empty database as a role allowed to create schemas.

CREATE EXTENSION IF NOT EXISTS postgis;
CREATE SCHEMA itv;


CREATE FUNCTION itv.get_all_bcht_lines() RETURNS TABLE(inspection_gid integer, id_reg_ent text, id_reg_sor text, sens_ecoul text, type_obs text, fam_obs text, code_obs text, libel_obs text, orientatio text, geom public.geometry)
    LANGUAGE plpgsql
    AS $$
DECLARE
    inspection_id integer;
BEGIN
    FOR inspection_id IN
        SELECT DISTINCT gid FROM itv.inspection
    LOOP
        RETURN QUERY
        SELECT * FROM itv.get_bcht_lines(inspection_id);
    END LOOP;
END;
$$;


CREATE FUNCTION itv.get_all_bcht_positions() RETURNS TABLE(inspection_gid integer, id_reg_ent text, id_reg_sor text, x double precision, y double precision, sens_ecoul text, type_obs text, fam_obs text, code_obs text, libel_obs text, orientatio text, geom public.geometry)
    LANGUAGE plpgsql
    AS $$
            DECLARE
                inspection_id integer;
            BEGIN
                FOR inspection_id IN
                    SELECT DISTINCT gid
                    FROM itv.inspection
                LOOP
                    RETURN QUERY
                    SELECT * FROM itv.get_bcht_positions(inspection_id);
                END LOOP;
            END;
            
$$;


CREATE FUNCTION itv.get_all_defect_positions() RETURNS TABLE(inspection_gid integer, id_reg_ent text, id_reg_sor text, id_troncon text, metrage numeric, x double precision, y double precision, n_passage text, sens_ecoul text, type_obs text, fam_obs text, code_obs text, libel_obs text, quan_charg text, rmq_obs text, orientatio text, precipitat text, photo text, video text, video_tps text, date_obs text, code_insee character varying, geom public.geometry)
    LANGUAGE plpgsql
    AS $$
            DECLARE
                inspection_id integer;
            BEGIN
                FOR inspection_id IN
                    SELECT DISTINCT gid
                    FROM itv.inspection
                LOOP
                    RETURN QUERY
                    SELECT * FROM itv.get_defect_positions(inspection_id);
                END LOOP;
            END;
            $$;


CREATE FUNCTION itv.get_all_inspection_data() RETURNS TABLE(inspection_gid integer, nature_res character varying, type_eau character varying, date_deb date, date_fin date, entreprise text, longueur numeric, nom_plan text, nom_rapport text, nom_txt text, remarques text, geom public.geometry)
    LANGUAGE plpgsql
    AS $$
            DECLARE
                inspection_id integer;
            BEGIN
                FOR inspection_id IN
                    SELECT DISTINCT gid
                    FROM itv.inspection
                LOOP
                    RETURN QUERY
                    SELECT * FROM itv.get_inspection_data(inspection_id);
                END LOOP;
            END;
            $$;


CREATE FUNCTION itv.get_bcht_lines(inspection_gid_input integer) RETURNS TABLE(inspection_gid integer, id_reg_ent text, id_reg_sor text, sens_ecoul text, type_obs text, fam_obs text, code_obs text, libel_obs text, orientatio text, geom public.geometry)
    LANGUAGE plpgsql
    AS $_$
DECLARE
    coll_table text;
    coll_gid_column text;
    reg_table text;
    reg_gid_column text;
    v_shp_reg_id_fieldname text;
    v_shp_coll_id_fieldname text;
    sql_query text;
BEGIN
    -- Récupérer tables et champs
    SELECT shp_coll_table, shp_reg_table, shp_reg_id_fieldname, shp_coll_id_fieldname
    INTO coll_table, reg_table, v_shp_reg_id_fieldname, v_shp_coll_id_fieldname
    FROM itv.inspection WHERE gid = inspection_gid_input;

    -- Déterminer les colonnes ID
    IF coll_table IS NOT NULL AND trim(coll_table) <> '' THEN
        coll_gid_column := COALESCE(NULLIF(trim(LOWER(v_shp_coll_id_fieldname)), ''), (
            SELECT column_name FROM information_schema.columns
            WHERE table_schema = 'itv' AND table_name = coll_table AND column_name IN ('numero','ident','gid') LIMIT 1
        ));
    END IF;
    IF reg_table IS NOT NULL AND trim(reg_table) <> '' THEN
        reg_gid_column := COALESCE(NULLIF(trim(LOWER(v_shp_reg_id_fieldname)), ''), (
            SELECT column_name FROM information_schema.columns
            WHERE table_schema = 'itv' AND table_name = reg_table AND column_name IN ('numero','ident','gid') LIMIT 1
        ));
    END IF;

    -- Construire la requête selon présence du collecteur
    IF coll_table IS NOT NULL AND coll_gid_column IS NOT NULL THEN
        -- Avec collecteur
        sql_query := format($f$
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
                    ST_Transform(ST_LineMerge(reseau.geom::geometry), 2154) AS troncon_geom,
					ST_Transform(regard_ent.geom::geometry, 2154) AS regard_entrant_geom,
					ST_Transform(regard_sor.geom::geometry, 2154) AS regard_sortant_geom,
                    2154 AS srid
                FROM
                    itv.v_itv_details
                JOIN
                    itv.ids_coll ids_reseau ON ids_reseau.id_itv = v_itv_details.id_troncon
                JOIN
                    itv.ids_reg ids_regard_ent ON ids_regard_ent.id_itv = v_itv_details.id_reg_ent
                JOIN
                    itv.ids_reg ids_regard_sor ON ids_regard_sor.id_itv = v_itv_details.id_reg_sor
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
                    AND fam_obs LIKE 'BCA'::text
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
                                THEN 'forward'
                                ELSE 'reverse'
                            END
                        ELSE
                            CASE
                                WHEN ST_Distance(ST_StartPoint(troncon_geom), regard_entrant_geom) < ST_Distance(ST_StartPoint(troncon_geom), regard_sortant_geom)
                                THEN 'forward'
                                ELSE 'reverse'
                            END
                    END AS direction
                FROM
                    inspection_data
            ),
			bcht_positions AS (
			    SELECT
			        *,
			        (
			            CASE
			                WHEN srid = 4326 THEN
			                    CASE
			                        WHEN direction = 'forward'
			                        THEN ST_LineInterpolatePoint(
			                            ST_Transform(troncon_geom, 2154), 
			                            LEAST(metrage, ST_Length(ST_Transform(troncon_geom, 2154))) 
			                            / ST_Length(ST_Transform(troncon_geom, 2154))
			                        )
			                        ELSE ST_LineInterpolatePoint(
			                            ST_Reverse(ST_Transform(troncon_geom, 2154)), 
			                            LEAST(metrage, ST_Length(ST_Transform(troncon_geom, 2154))) 
			                            / ST_Length(ST_Transform(troncon_geom, 2154))
			                        )
			                    END
			                ELSE
			                    CASE
			                        WHEN direction = 'forward'
			                        THEN ST_LineInterpolatePoint(
			                            troncon_geom, 
			                            LEAST(metrage, ST_Length(troncon_geom)) 
			                            / ST_Length(troncon_geom)
			                        )
			                        ELSE ST_LineInterpolatePoint(
			                            ST_Reverse(troncon_geom), 
			                            LEAST(metrage, ST_Length(troncon_geom)) 
			                            / ST_Length(troncon_geom)
			                        )
			                    END
			            END
			        )::geometry(Point, 2154) AS pt_obs
			    FROM inspection_with_direction
			),
            azimuths AS (
                SELECT *,
                    CASE
                        WHEN srid = 4326 THEN
                            ST_Azimuth(
                                ST_LineInterpolatePoint(ST_Transform(troncon_geom, 2154), 0.49),
                                ST_LineInterpolatePoint(ST_Transform(troncon_geom, 2154), 0.51)
                            )
                        ELSE
                            ST_Azimuth(
                                ST_LineInterpolatePoint(troncon_geom, 0.49),
                                ST_LineInterpolatePoint(troncon_geom, 0.51)
                            )
                    END AS azimuth
                FROM bcht_positions
            ),
			segments AS (
			    SELECT
			        inspection_gid, id_reg_ent, id_reg_sor, sens_ecoul, type_obs, fam_obs,
			        code_obs, libel_obs, orientatio,
			        
			        CASE
			            -- Gauche : 01h à 05h
			            WHEN orientatio IN ('01h','02h','03h','04h','05h') THEN
			                ST_MakeLine(
			                    ST_Project(pt_obs::geometry, 0, azimuth - pi()/2),
			                    ST_Project(pt_obs::geometry, 3, azimuth - pi()/2)
			                )
			
			            -- Droite : 07h à 11h
			            WHEN orientatio IN ('07h','08h','09h','10h','11h') THEN
			                ST_MakeLine(
			                    ST_Project(pt_obs::geometry, 0, azimuth + pi()/2),
			                    ST_Project(pt_obs::geometry, 3, azimuth + pi()/2)
			                )
			
			            -- Bidirectionnel : 00h, 06h, 12h
                        WHEN orientatio IN ('00h','06h','12h') THEN
                            ST_MakeLine(
                                ST_Project(pt_obs::geometry, 3, azimuth - pi()/2),
                                ST_Project(pt_obs::geometry, 3, azimuth + pi()/2)
                            )
			
			            -- Par défaut → segment dans l’axe de l’azimuth
			            ELSE
			                ST_MakeLine(
			                    pt_obs::geometry,
			                    ST_Project(pt_obs::geometry, 3, azimuth)
			                )
			        END::geometry(LineString, 2154) AS geom
			        
			    FROM azimuths
			)
            SELECT * FROM segments WHERE geom IS NOT NULL
        $f$, coll_table, coll_gid_column, reg_table, reg_gid_column, reg_table, reg_gid_column, inspection_gid_input);
    ELSE
        -- Sans collecteur
        sql_query := format($f$
            WITH base AS (
                SELECT 
                    v.inspection_gid,
                    v.id_reg_ent::text, v.id_reg_sor::text,
                    v.metrage::numeric, v.sens_ecoul::text,
                    v.type_obs::text, v.fam_obs::text,
                    v.code_obs::text, v.libel_obs::text,
                    v.orientatio::text,
                    ST_Transform(ST_GeometryN(r1.geom,1),2154) AS geom_ent,
                    ST_Transform(ST_GeometryN(r2.geom,1),2154) AS geom_sor,
                    ST_LineInterpolatePoint(
                        ST_MakeLine(
                            ST_Transform(ST_GeometryN(r1.geom,1),2154),
                            ST_Transform(ST_GeometryN(r2.geom,1),2154)
                        ),
                        LEAST(v.metrage,ST_Length(ST_MakeLine(ST_Transform(ST_GeometryN(r1.geom,1),2154),ST_Transform(ST_GeometryN(r2.geom,1),2154))))
                        /ST_Length(ST_MakeLine(ST_Transform(ST_GeometryN(r1.geom,1),2154),ST_Transform(ST_GeometryN(r2.geom,1),2154)))
                    ) AS pt_obs
                FROM itv.v_itv_details v
                JOIN itv.ids_reg re ON re.id_itv = v.id_reg_ent
                JOIN itv.ids_reg rs ON rs.id_itv = v.id_reg_sor
                JOIN itv.%I r1 ON r1.%I::text = re.id_sig::text
                JOIN itv.%I r2 ON r2.%I::text = rs.id_sig::text
                WHERE v.inspection_gid = %L AND v.fam_obs = 'BCA'
            ),
            avec_dir AS (
                SELECT *,
                    ST_Azimuth(geom_ent, geom_sor) AS azimuth
                FROM base
            ),
			segments AS (
			    SELECT 
			        inspection_gid, id_reg_ent, id_reg_sor,
			        sens_ecoul, type_obs, fam_obs, code_obs, libel_obs, orientatio,
			        
			        CASE
			            -- Gauche : 01h à 05h
			            WHEN orientatio IN ('01h','02h','03h','04h','05h') THEN
			                ST_MakeLine(
			                    ST_Project(pt_obs::geometry, 0, azimuth + pi()/2),
			                    ST_Project(pt_obs::geometry, 3, azimuth + pi()/2)
			                )
			
			            -- Droite : 07h à 11h
			            WHEN orientatio IN ('07h','08h','09h','10h','11h') THEN
			                ST_MakeLine(
			                    ST_Project(pt_obs::geometry, 0, azimuth - pi()/2),
			                    ST_Project(pt_obs::geometry, 3, azimuth - pi()/2)
			                )
			
			            -- Deux côtés : 00h, 06h, 12h
                        WHEN orientatio IN ('00h','06h','12h') THEN
                            ST_MakeLine(
                                ST_Project(pt_obs::geometry, 3, azimuth - pi()/2),
                                ST_Project(pt_obs::geometry, 3, azimuth + pi()/2)
                            )
			
			            -- Sinon → rien
			            ELSE NULL
			        END AS geom
			
			    FROM avec_dir
			)
            SELECT * FROM segments WHERE geom IS NOT NULL
        $f$, reg_table, reg_gid_column, reg_table, reg_gid_column, inspection_gid_input);
    END IF;

    -- Exécution
    RETURN QUERY EXECUTE sql_query;
END;
$_$;


CREATE FUNCTION itv.get_bcht_positions(inspection_gid_input integer) RETURNS TABLE(inspection_gid integer, id_reg_ent text, id_reg_sor text, x double precision, y double precision, sens_ecoul text, type_obs text, fam_obs text, code_obs text, libel_obs text, orientatio text, geom public.geometry)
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
					itv.ids_coll ids_reseau ON ids_reseau.id_itv = v_itv_details.id_troncon
				JOIN
					itv.ids_reg ids_regard_ent ON ids_regard_ent.id_itv = v_itv_details.id_reg_ent
				JOIN
					itv.ids_reg ids_regard_sor ON ids_regard_sor.id_itv = v_itv_details.id_reg_sor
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
                    AND fam_obs LIKE ''BCA''::text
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
            bcht_positions AS (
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
            )
            SELECT DISTINCT
                inspection_gid,
                id_reg_ent,
                id_reg_sor,
                ST_X(geom) AS x, -- Extraction de la coordonnée X
                ST_Y(geom) AS y,  -- Extraction de la coordonnée Y
                sens_ecoul,
                type_obs,
                fam_obs,
                code_obs AS code,
                libel_obs AS libelle,
                orientatio,
				CASE
					WHEN srid = 4326 THEN ST_Transform(geom, 4326)
					ELSE geom
				END AS geom -- Transformation en WGS84 si nécessaire
            FROM
                bcht_positions;
        ', srid, coll_table, coll_gid_column, reg_table, reg_gid_column, reg_table, reg_gid_column, inspection_gid_input, srid, srid);
    ELSE
        -- Sans collecteur : interpolation entre les deux regards
        sql_query := format('
            WITH inspection_data AS (
                SELECT
                    v_itv_details.inspection_gid,
                    v_itv_details.id_reg_ent::text,
                    v_itv_details.id_reg_sor::text,
                    v_itv_details.metrage::numeric,
                    v_itv_details.sens_ecoul::text,
                    v_itv_details.type_obs::text,
                    v_itv_details.fam_obs::text,
                    v_itv_details.code_obs::text,
                    v_itv_details.libel_obs::text,
                    v_itv_details.orientatio::text,
                    ST_GeometryN(regard_ent.geom,1) AS regard_entrant_geom,
                    ST_GeometryN(regard_sor.geom,1) AS regard_sortant_geom,
                    CAST(%s AS integer) AS srid
                FROM
                    itv.v_itv_details
                JOIN
                    itv.ids_reg ids_regard_ent ON ids_regard_ent.id_itv = v_itv_details.id_reg_ent
                JOIN
                    itv.ids_reg ids_regard_sor ON ids_regard_sor.id_itv = v_itv_details.id_reg_sor
                JOIN
                    itv.%I regard_ent ON regard_ent.%I::text = ids_regard_ent.id_sig::text
                JOIN
                    itv.%I regard_sor ON regard_sor.%I::text = ids_regard_sor.id_sig::text
                WHERE
                    v_itv_details.inspection_gid = %L
                    AND regard_ent.geom IS NOT NULL
                    AND regard_sor.geom IS NOT NULL
                    AND fam_obs LIKE ''BCA''::text
            ),
            bcht_positions AS (
                SELECT
                    *,
                    CASE
                        WHEN srid = 4326 THEN
                            ST_LineInterpolatePoint(
                                ST_MakeLine(
                                    ST_Transform(ST_GeometryN(regard_entrant_geom,1), 2154),
                                    ST_Transform(ST_GeometryN(regard_sortant_geom,1), 2154)
                                ),
                                LEAST(metrage, ST_Length(ST_MakeLine(ST_Transform(ST_GeometryN(regard_entrant_geom,1), 2154), ST_Transform(ST_GeometryN(regard_sortant_geom,1), 2154)))) / ST_Length(ST_MakeLine(ST_Transform(ST_GeometryN(regard_entrant_geom,1), 2154), ST_Transform(ST_GeometryN(regard_sortant_geom,1), 2154)))
                            )::geometry(Point, 2154)
                        ELSE
                            ST_LineInterpolatePoint(
                                ST_MakeLine(ST_GeometryN(regard_entrant_geom,1), ST_GeometryN(regard_sortant_geom,1)),
                                LEAST(metrage, ST_Length(ST_MakeLine(ST_GeometryN(regard_entrant_geom,1), ST_GeometryN(regard_sortant_geom,1)))) / ST_Length(ST_MakeLine(ST_GeometryN(regard_entrant_geom,1), ST_GeometryN(regard_sortant_geom,1)))
                            )::geometry(Point, %s)
                    END AS geom
                FROM
                    inspection_data
            )
            SELECT DISTINCT
                inspection_gid,
                id_reg_ent,
                id_reg_sor,
                ST_X(geom) AS x,
                ST_Y(geom) AS y,
                sens_ecoul,
                type_obs,
                fam_obs,
                code_obs AS code,
                libel_obs AS libelle,
                orientatio,
                CASE
                    WHEN srid = 4326 THEN ST_Transform(geom, 4326)
                    ELSE geom
                END AS geom
            FROM
                bcht_positions;
        ', srid, reg_table, reg_gid_column, reg_table, reg_gid_column, inspection_gid_input, srid);
    END IF;

    -- Exécuter la requête SQL dynamique
    RETURN QUERY EXECUTE sql_query;
END;
$$;


CREATE FUNCTION itv.get_defect_positions(inspection_gid_input integer) RETURNS TABLE(inspection_gid integer, id_reg_ent text, id_reg_sor text, id_troncon text, metrage numeric, x double precision, y double precision, n_passage text, sens_ecoul text, type_obs text, fam_obs text, code_obs text, libel_obs text, quan_charg text, rmq_obs text, orientatio text, precipitat text, photo text, video text, video_tps text, date_obs text, code_insee character varying, geom public.geometry)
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


-- Inspection latérale : point de raccordement sur le collecteur principal, à
-- p_aah mètres de p_depart (nœud de départ AAB) vers p_autre. p_ligne est le
-- collecteur SIG s'il est connu (son sens de numérisation est indifférent),
-- sinon une ligne droite entre les deux regards est utilisée.
CREATE FUNCTION itv.lateral_raccord_point(p_ligne public.geometry, p_depart public.geometry, p_autre public.geometry, p_aah numeric) RETURNS public.geometry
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
CREATE FUNCTION itv.lateral_fraction(p_metrage numeric, p_longueur double precision, p_depart_noeud3 boolean, p_m_noeud3 numeric, p_m_raccord numeric) RETURNS double precision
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
CREATE FUNCTION itv.lateral_point(p_noeud3 public.geometry, p_raccord public.geometry, p_metrage numeric, p_depart_noeud3 boolean, p_m_noeud3 numeric, p_m_raccord numeric) RETURNS public.geometry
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


CREATE FUNCTION itv.get_id_sig(table_name text, id_itv character varying, inspection integer) RETURNS text
    LANGUAGE plpgsql
    AS $_$
DECLARE
    id_sig text;
BEGIN
    EXECUTE format('SELECT id_sig FROM itv.%I WHERE id_itv = $1 AND inspection_gid = $2 LIMIT 1', table_name)
    INTO id_sig
    USING id_itv, inspection;

    RETURN id_sig;
END;
$_$;


CREATE FUNCTION itv.get_inspection_data(inspection_gid_input integer) RETURNS TABLE(inspection_gid integer, nature_res character varying, type_eau character varying, date_deb date, date_fin date, entreprise text, longueur numeric, nom_plan text, nom_rapport text, nom_txt text, remarques text, geom public.geometry)
    LANGUAGE plpgsql
    AS $$
DECLARE
    coll_table text;
    reg_table text;
    coll_gid_column text;
    reg_gid_column text;
    v_shp_reg_id_fieldname text;
    v_shp_coll_id_fieldname text;
    geom_coll geometry;
    geom_reg geometry;
    srid integer;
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

    -- Récupérer le SRID des géométries
    IF coll_table IS NOT NULL AND trim(coll_table) <> '' THEN
        EXECUTE format('SELECT ST_SRID(geom) FROM itv.%I LIMIT 1', coll_table) INTO srid;
    ELSE
        EXECUTE format('SELECT ST_SRID(geom) FROM itv.%I LIMIT 1', reg_table) INTO srid;
    END IF;

    -- Calcul des géométries selon la présence du collecteur
    IF coll_table IS NOT NULL AND trim(coll_table) <> '' THEN
        -- Géométrie du collecteur
        EXECUTE format('
            SELECT st_union(geom)
            FROM itv.%I
            WHERE %I::text IN (
                SELECT v_itv_physiq_coll.id_sig
                FROM itv.v_itv_physiq_coll
                WHERE v_itv_physiq_coll.id_troncon::text IN (
                    SELECT v_itv_details.id_troncon
                    FROM itv.v_itv_details
                    WHERE v_itv_details.inspection_gid = %L
                )
            )', coll_table, coll_gid_column, inspection_gid_input) INTO geom_coll;
    ELSE
        geom_coll := NULL;
    END IF;

    -- Géométrie des regards
    EXECUTE format('
        SELECT st_union(geom)
        FROM itv.%I
        WHERE %I::text IN (
            SELECT v_itv_physiq_reg.id_sig
            FROM itv.v_itv_physiq_reg
            WHERE v_itv_physiq_reg.id_regard IN (
                SELECT v_itv_details.id_reg_ent
                FROM itv.v_itv_details
                WHERE v_itv_details.inspection_gid = %L
            ) OR v_itv_physiq_reg.id_regard IN (
                SELECT v_itv_details.id_reg_sor
                FROM itv.v_itv_details
                WHERE v_itv_details.inspection_gid = %L
            )
        )', reg_table, reg_gid_column, inspection_gid_input, inspection_gid_input) INTO geom_reg;

    -- Si geom_reg est un point, buffer pour créer un polygone
    IF ST_GeometryType(geom_reg) = 'ST_Point' THEN
        geom_reg := ST_Buffer(geom_reg, 0.0001);
    END IF;

    -- Calcul du polygone d'inspection selon la présence du collecteur
    IF geom_coll IS NOT NULL THEN
        geom := ST_Envelope(ST_Union(ARRAY[geom_coll, geom_reg]));
    ELSE
        geom := ST_Envelope(geom_reg);
    END IF;

    -- Sélectionner les autres champs et retourner le résultat
    RETURN QUERY EXECUTE format('
        SELECT 
            inspection.gid AS inspection_gid,
            NULL::character varying(2) AS nature_res,
            NULL::character varying(2) AS type_eau,
            (SELECT min("B02_2"."ABF") AS max
            FROM itv."B02" "B02_2",
                itv.passage passage_2
            WHERE passage_2.gid = "B02_2".passage_gid 
            AND passage_2.inspection_gid = inspection.gid) AS date_deb,
            (SELECT max("B02_1"."ABF") AS max
            FROM itv."B02" "B02_1",
                itv.passage passage_1
            WHERE passage_1.gid = "B02_1".passage_gid 
            AND passage_1.inspection_gid = inspection.gid) AS date_fin,
            inspection.entreprise::text,
            sum("B02"."ABQ")::numeric AS longueur,
            inspection.pdf_filename::text AS nom_plan,
            inspection.pdf_filename::text AS nom_rapport,
            inspection.file::text AS nom_txt,
            string_agg("B04"."ADE"::text, ''''::text) AS remarques,
            %L::geometry(Polygon, %s) AS geom
        FROM 
            itv."B01",
            itv."B02",
            itv."B04",
            itv.passage,
            itv.inspection
        WHERE 
            "B01".passage_gid = passage.gid 
            AND "B02".passage_gid = passage.gid 
            AND "B04".passage_gid = passage.gid 
            AND passage.inspection_gid = inspection.gid
            AND inspection.gid = %s

        GROUP BY 
            inspection.gid', geom, srid, inspection_gid_input);
END;
            
$$;


CREATE FUNCTION itv.get_longueur_troncon_sig(id_sig character varying, inspection_gid_input integer) RETURNS double precision
    LANGUAGE plpgsql
    AS $_$
DECLARE
    coll_table text;
    coll_gid_column text;
    v_shp_coll_id_fieldname text;
	v_length double precision;
    v_sql text;
	srid integer;
BEGIN

    -- Récupérer les noms des tables et des champs personnalisés depuis itv.inspection
    SELECT shp_coll_table, shp_coll_id_fieldname
    INTO coll_table, v_shp_coll_id_fieldname
    FROM itv.inspection
    WHERE gid = inspection_gid_input;

    -- Si pas de table collecteur, retourner NULL
    IF coll_table IS NULL OR trim(coll_table) = '' THEN
        RETURN NULL;
    END IF;

    -- Déterminer la colonne à utiliser pour la table de collecte
    IF v_shp_coll_id_fieldname IS NOT NULL AND trim(v_shp_coll_id_fieldname) <> '' THEN
        coll_gid_column := v_shp_coll_id_fieldname;
    ELSE
        SELECT column_name INTO coll_gid_column
        FROM information_schema.columns
        WHERE table_schema = 'itv' AND table_name = coll_table AND column_name IN ('gid')
        LIMIT 1;
    END IF;

    -- Récupérer le SRID de la géométrie de la table de collecte
    EXECUTE format('SELECT ST_SRID(geom) FROM itv.%I WHERE geom IS NOT NULL LIMIT 1', coll_table)
    INTO srid;

    -- Construire la requête SQL dynamique en fonction du SRID
    IF srid = 4326 THEN
        -- Transformer la géométrie en 2154 pour une mesure en mètres
        v_sql := format($f$
            SELECT ST_Length(ST_Transform(geom, 2154)) 
            FROM itv.%I 
            WHERE %I = $1
        $f$, coll_table, coll_gid_column);
    ELSE
        -- SRID déjà métrique : pas besoin de transformer
        v_sql := format($f$
            SELECT ST_Length(geom)
            FROM itv.%I 
            WHERE %I = $1
        $f$, coll_table, coll_gid_column);
    END IF;

    -- Exécuter la requête avec id_sig comme paramètre
    EXECUTE v_sql INTO v_length USING id_sig;

    -- Retourner la longueur
    RETURN ROUND(v_length::numeric, 2);

END;
$_$;


CREATE FUNCTION itv.set_id_sig(inspection_gid_input integer) RETURNS void
    LANGUAGE plpgsql
    AS $_$
DECLARE
    coll_table text;
    reg_table text;
    coll_gid_column text;
    reg_gid_column text;
    v_shp_reg_id_fieldname text;
    v_shp_coll_id_fieldname text;
BEGIN

    -- Récupérer les noms des tables et des champs personnalisés depuis itv.inspection
    SELECT shp_coll_table, shp_reg_table, shp_reg_id_fieldname, shp_coll_id_fieldname
    INTO coll_table, reg_table, v_shp_reg_id_fieldname, v_shp_coll_id_fieldname
    FROM itv.inspection
    WHERE gid = inspection_gid_input;
    
    -- Déterminer la colonne à utiliser pour la table de collecte
															 
    IF v_shp_coll_id_fieldname IS NOT NULL AND trim(v_shp_coll_id_fieldname) <> '' THEN
        coll_gid_column := LOWER(v_shp_coll_id_fieldname);
    ELSE
        SELECT column_name INTO coll_gid_column
        FROM information_schema.columns
        WHERE table_schema = 'itv' AND table_name = coll_table AND column_name IN ('gid')
        LIMIT 1;
			   
    END IF;

    -- Déterminer la colonne à utiliser pour la table de regard
														   
    IF v_shp_reg_id_fieldname IS NOT NULL AND trim(v_shp_reg_id_fieldname) <> '' THEN
        reg_gid_column := LOWER(v_shp_reg_id_fieldname);
    ELSE
        SELECT column_name INTO reg_gid_column
        FROM information_schema.columns
        WHERE table_schema = 'itv' AND table_name = reg_table AND column_name IN ('gid')
        LIMIT 1;
			   
    END IF;

    -- Insérer les données dans la table ids_reg
    EXECUTE format('
        INSERT INTO itv.ids_reg (inspection_gid, id_itv, id_sig)
        SELECT
            $1,
            v_itv_physiq_reg.id_regard,
            (SELECT %I FROM itv.%I WHERE %I::text = v_itv_physiq_reg.id_regard::text LIMIT 1)
        FROM itv.v_itv_physiq_reg
        WHERE inspection_gid = $1
        AND NOT EXISTS (
            SELECT 1 FROM itv.ids_reg r
            WHERE r.inspection_gid = $1 AND r.id_itv = v_itv_physiq_reg.id_regard
        )
    ', reg_gid_column, reg_table, reg_gid_column)
    USING inspection_gid_input;

    -- Insérer les données dans la table ids_coll uniquement si coll_table et coll_gid_column ne sont pas NULL
    IF coll_table IS NOT NULL AND coll_gid_column IS NOT NULL THEN
        EXECUTE format('
            INSERT INTO itv.ids_coll (inspection_gid, id_itv, id_sig)
            SELECT
                $1,
                v_itv_physiq_coll.id_troncon,
                (SELECT %I FROM itv.%I WHERE %I::text = v_itv_physiq_coll.id_troncon::text LIMIT 1)
            FROM itv.v_itv_physiq_coll
            WHERE inspection_gid = $1
            AND NOT EXISTS (
                SELECT 1 FROM itv.ids_coll c
                WHERE c.inspection_gid = $1 AND c.id_itv = v_itv_physiq_coll.id_troncon
            )
        ', coll_gid_column, coll_table, coll_gid_column)
        USING inspection_gid_input;

        -- Insérer les valeurs NULL pour les id_itv sans correspondance dans ids_coll
        EXECUTE format('
            INSERT INTO itv.ids_coll (inspection_gid, id_itv, id_sig)
            SELECT
                $1,
                v_itv_physiq_coll.id_troncon,
                NULL
            FROM itv.v_itv_physiq_coll
            WHERE inspection_gid = $1
            AND NOT EXISTS (
                SELECT 1 FROM itv.ids_coll
                WHERE inspection_gid = $1 AND id_itv = v_itv_physiq_coll.id_troncon
            )
        ')
        USING inspection_gid_input;
    END IF;

    -- Insérer les valeurs NULL pour les id_itv sans correspondance dans ids_reg (toujours exécuté)
    EXECUTE format('
        INSERT INTO itv.ids_reg (inspection_gid, id_itv, id_sig)
        SELECT
            $1,
            v_itv_physiq_reg.id_regard,
            NULL
        FROM itv.v_itv_physiq_reg
        WHERE inspection_gid = $1
        AND NOT EXISTS (
            SELECT 1 FROM itv.ids_reg
            WHERE inspection_gid = $1 AND id_itv = v_itv_physiq_reg.id_regard
        )
    ')
    USING inspection_gid_input;

END;
$_$;


CREATE TABLE itv."B01" (
    gid integer NOT NULL,
    "AAA" character varying(255),
    "AAB" character varying(50),
    "AAC" character varying(50),
    "AAD" character varying(50),
    "AAE" character varying(50),
    "AAF" character varying(50),
    "AAG" character varying(50),
    "AAH" character varying(255),
    "AAI" character varying(50),
    "AAJ" character varying(255),
    "AAK" character varying(15),
    "AAL" character varying(15),
    "AAM" character varying(255),
    "AAN" character varying(255),
    "AAO" character varying(50),
    "AAP" character varying(50),
    "AAQ" character varying(15),
    "AAT" character varying(50),
    "AAU" character varying(50),
    "AAV" character varying(15),
    passage_gid integer
);


COMMENT ON TABLE itv."B01" IS 'Lieu d''inspection';


COMMENT ON COLUMN itv."B01"."AAA" IS 'Référence de tronçon (ID Tronçon)';


COMMENT ON COLUMN itv."B01"."AAB" IS 'Référence du noeud de départ (ID Regard)';


COMMENT ON COLUMN itv."B01"."AAC" IS 'Coordonnées du noeud de départ';


COMMENT ON COLUMN itv."B01"."AAD" IS 'Référence du nœud 1 (ID regard)';


COMMENT ON COLUMN itv."B01"."AAE" IS 'Coordonnées du nœud 1';


COMMENT ON COLUMN itv."B01"."AAF" IS 'Référence du nœud 2 (ID regard)';


COMMENT ON COLUMN itv."B01"."AAG" IS 'Coordonnées du nœud 2';


COMMENT ON COLUMN itv."B01"."AAH" IS 'Emplacement longitudinal du
            point de départ de la canalisation
            latérale';


COMMENT ON COLUMN itv."B01"."AAI" IS 'Emplacement circonférentiel du
            point de départ de la canalisation
            latérale (Position horaire)';


COMMENT ON COLUMN itv."B01"."AAJ" IS 'Emplacement';


COMMENT ON COLUMN itv."B01"."AAK" IS 'Sens de l''écoulement';


COMMENT ON COLUMN itv."B01"."AAL" IS 'Type d''emplacement';


COMMENT ON COLUMN itv."B01"."AAM" IS 'Organisation ou entité responsable';


COMMENT ON COLUMN itv."B01"."AAN" IS 'Commune';


COMMENT ON COLUMN itv."B01"."AAO" IS 'Code de localisation ou numéro de zone (Quartier)';


COMMENT ON COLUMN itv."B01"."AAP" IS 'Nom du réseau d''assainissement';


COMMENT ON COLUMN itv."B01"."AAQ" IS 'Propriété foncière';


COMMENT ON COLUMN itv."B01"."AAT" IS 'Référence du noeud 3 (ID Regard)';


COMMENT ON COLUMN itv."B01"."AAU" IS 'Coordonnées du noeud 3';


COMMENT ON COLUMN itv."B01"."AAV" IS 'Point de départ de l''inspection
            latérale';


CREATE SEQUENCE itv."B01_gid_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE itv."B01_gid_seq" OWNED BY itv."B01".gid;


CREATE TABLE itv."B02" (
    gid integer NOT NULL,
    "ABA" character varying(255),
    "ABB" character varying(15),
    "ABC" character varying(15),
    "ABD" character varying(15),
    "ABE" character varying(15),
    "ABF" date,
    "ABG" character varying(255),
    "ABH" character varying(255),
    "ABI" character varying(255),
    "ABJ" character varying(255),
    "ABK" character varying(255),
    "ABL" character varying(255),
    "ABM" character varying(255),
    "ABN" character varying(255),
    "ABO" character varying(255),
    "ABP" character varying(255),
    "ABQ" double precision,
    "ABR" character varying(255),
    "ABS" character varying(255),
    "ABT" character varying(15),
    passage_gid integer
);


COMMENT ON TABLE itv."B02" IS 'Détails concernant l''inspection';


COMMENT ON COLUMN itv."B02"."ABA" IS 'Norme utilisée';


COMMENT ON COLUMN itv."B02"."ABB" IS 'Système de codage initial';


COMMENT ON COLUMN itv."B02"."ABC" IS 'Point de référence longitudinal';


COMMENT ON COLUMN itv."B02"."ABD" IS 'Non utilisé';


COMMENT ON COLUMN itv."B02"."ABE" IS 'Méthode de l''inspection';


COMMENT ON COLUMN itv."B02"."ABF" IS 'Date de l’inspection';


COMMENT ON COLUMN itv."B02"."ABG" IS 'Heure l''inspection';


COMMENT ON COLUMN itv."B02"."ABH" IS 'Nom de l''inspecteur';


COMMENT ON COLUMN itv."B02"."ABI" IS 'Référence de fonction de l’inspecteur';


COMMENT ON COLUMN itv."B02"."ABJ" IS 'Référence de fonction de l’inspecteur';


COMMENT ON COLUMN itv."B02"."ABK" IS 'Support de stockage des images vidéo';


COMMENT ON COLUMN itv."B02"."ABL" IS 'Format de stockage des photographies';


COMMENT ON COLUMN itv."B02"."ABM" IS 'Système de position sur la bande vidéo';


COMMENT ON COLUMN itv."B02"."ABN" IS 'Référence de photographie';


COMMENT ON COLUMN itv."B02"."ABO" IS 'Référence de vidéo';


COMMENT ON COLUMN itv."B02"."ABP" IS 'Objet de l''inspection';


COMMENT ON COLUMN itv."B02"."ABQ" IS 'Étendue d’inspection prévue';


COMMENT ON COLUMN itv."B02"."ABR" IS 'Format d''images vidéo';


COMMENT ON COLUMN itv."B02"."ABS" IS 'Nom de fichier d''images vidéo';


COMMENT ON COLUMN itv."B02"."ABT" IS 'Étape de l’inspection';


CREATE SEQUENCE itv."B02_gid_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE itv."B02_gid_seq" OWNED BY itv."B02".gid;


CREATE TABLE itv."B03" (
    gid integer NOT NULL,
    "ACA" character varying(15),
    "ACB" double precision,
    "ACC" character varying(255),
    "ACD" character varying(25),
    "ACE" character varying(50),
    "ACF" character varying(50),
    "ACG" double precision,
    "ACH" double precision,
    "ACI" character varying(255),
    "ACJ" character varying(15),
    "ACK" character varying(15),
    "ACL" character varying(15),
    "ACM" character varying(15),
    "ACN" character varying(50),
    passage_gid integer
);


COMMENT ON TABLE itv."B03" IS 'Détails de la canalisation';


COMMENT ON COLUMN itv."B03"."ACA" IS 'Forme (canalisation)';


COMMENT ON COLUMN itv."B03"."ACB" IS 'Hauteur (mm)';


COMMENT ON COLUMN itv."B03"."ACC" IS 'Largeur (mm)';


COMMENT ON COLUMN itv."B03"."ACD" IS 'Matérieu constitutif (structure du collecteur)';


COMMENT ON COLUMN itv."B03"."ACE" IS 'Type de revêtement';


COMMENT ON COLUMN itv."B03"."ACF" IS 'Matériau de revêtement';


COMMENT ON COLUMN itv."B03"."ACG" IS 'Longueur unitaire de conduite';


COMMENT ON COLUMN itv."B03"."ACH" IS 'Profondeur du noeud de départ';


COMMENT ON COLUMN itv."B03"."ACI" IS 'Profondeur du noeud d''arrivé';


COMMENT ON COLUMN itv."B03"."ACJ" IS 'Type de branchement ou de collecteur';


COMMENT ON COLUMN itv."B03"."ACK" IS 'Utilisation du branchement ou du collecteur';


COMMENT ON COLUMN itv."B03"."ACL" IS 'Position stratégique';


COMMENT ON COLUMN itv."B03"."ACM" IS 'Nettoyage préalable';


COMMENT ON COLUMN itv."B03"."ACN" IS 'Année de mise en service';


CREATE SEQUENCE itv."B03_gid_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE itv."B03_gid_seq" OWNED BY itv."B03".gid;


CREATE TABLE itv."B04" (
    gid integer NOT NULL,
    "ADA" character varying(15),
    "ADB" character varying(15),
    "ADC" character varying(15),
    "ADD" character varying(15),
    "ADE" character varying(255),
    passage_gid integer
);


COMMENT ON TABLE itv."B04" IS 'Autres informations';


COMMENT ON COLUMN itv."B04"."ADA" IS 'Précipitations';


COMMENT ON COLUMN itv."B04"."ADB" IS 'Température';


COMMENT ON COLUMN itv."B04"."ADC" IS 'Régulation de débit';


COMMENT ON COLUMN itv."B04"."ADD" IS 'N''est pas utilisé';


COMMENT ON COLUMN itv."B04"."ADE" IS 'Remarques générales';


CREATE SEQUENCE itv."B04_gid_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE itv."B04_gid_seq" OWNED BY itv."B04".gid;


CREATE TABLE itv."C" (
    gid integer NOT NULL,
    "I" double precision,
    "J" character varying(50),
    "A" character varying(50),
    "B" character varying(25),
    "C" character varying(25),
    "D" character varying(100),
    "E" character varying(50),
    "F" character varying(255),
    "G" character varying(50),
    "H" character varying(50),
    "K" character varying(15),
    "L" character varying(150),
    "M" character varying(255),
    "N" character varying(255),
    passage_gid integer
);


COMMENT ON COLUMN itv."C"."I" IS 'Longueur inspectée (m)';


COMMENT ON COLUMN itv."C"."J" IS 'Code de défaut continu
            -- incertain';


COMMENT ON COLUMN itv."C"."A" IS 'Code principal';


COMMENT ON COLUMN itv."C"."B" IS 'Caractérisation 1';


COMMENT ON COLUMN itv."C"."C" IS 'Caractérisation 2';


COMMENT ON COLUMN itv."C"."D" IS 'Quantification 1';


COMMENT ON COLUMN itv."C"."E" IS 'Quantification 2';


COMMENT ON COLUMN itv."C"."F" IS 'Remarque sur l’observation';


COMMENT ON COLUMN itv."C"."G" IS 'Emplacement circonférentiel 1';


COMMENT ON COLUMN itv."C"."H" IS 'Emplacement circonférentiel 2';


COMMENT ON COLUMN itv."C"."K" IS 'Observation au niveau d''un assemblage';


COMMENT ON COLUMN itv."C"."L" IS 'N''est pas utilisé';


COMMENT ON COLUMN itv."C"."M" IS 'Réf. photo';


COMMENT ON COLUMN itv."C"."N" IS 'Réf. vidéo';


CREATE SEQUENCE itv."C_gid_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE itv."C_gid_seq" OWNED BY itv."C".gid;


CREATE TABLE itv.code_obs (
    id integer NOT NULL,
    fam_obs character varying,
    code_obs character varying,
    description character varying,
    caracterisation1 character varying,
    caracterisation1_subcode character varying,
    caracterisation1_subdesc character varying,
    caracterisation2 character varying,
    caracterisation2_subcode character varying,
    caracterisation2_subdesc character varying,
    quantification1 character varying,
    quantification1_unit character varying,
    quantification2 character varying,
    quantification2_unit character varying
);


CREATE SEQUENCE itv.code_obs_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE itv.code_obs_id_seq OWNED BY itv.code_obs.id;


CREATE TABLE itv.commune (
    gid integer NOT NULL,
    id character varying(24),
    nom character varying(50),
    nom_m character varying(50),
    insee_com character varying(5),
    statut character varying(26),
    population numeric(8,0),
    insee_can character varying(5),
    insee_arr character varying(2),
    insee_dep character varying(3),
    insee_reg character varying(2),
    siren_epci character varying(20),
    geom public.geometry(MultiPolygon,2154)
);


CREATE SEQUENCE itv.commune_gid_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE itv.commune_gid_seq OWNED BY itv.commune.gid;


CREATE TABLE itv.ids_coll (
    gid integer NOT NULL,
    inspection_gid integer,
    id_itv character varying(50),
    id_sig character varying(50)
);


CREATE SEQUENCE itv.correspondance_coll_gid_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE itv.correspondance_coll_gid_seq OWNED BY itv.ids_coll.gid;


CREATE TABLE itv.ids_reg (
    gid integer NOT NULL,
    inspection_gid integer,
    id_itv character varying(50),
    id_sig character varying(50)
);


CREATE SEQUENCE itv.correspondance_reg_gid_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE itv.correspondance_reg_gid_seq OWNED BY itv.ids_reg.gid;


CREATE TABLE itv.inspection (
    gid integer NOT NULL,
    file character varying(255),
    "A1" character varying(50),
    "A2" character varying(5),
    "A3" character varying(2),
    "A4" character varying(1),
    "A5" character varying(1),
    "A6" character varying(5),
    shp_reg character varying(255),
    shp_coll character varying(255),
    entreprise character varying(100),
    pdf_filename character varying(255),
    shp_reg_table character varying(255),
    shp_coll_table character varying(255),
    created_by integer,
    shp_reg_id_fieldname character varying(100),
    shp_coll_id_fieldname character varying(100)
);


CREATE SEQUENCE itv.inspection_gid_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE itv.inspection_gid_seq OWNED BY itv.inspection.gid;


CREATE TABLE itv.passage (
    gid integer NOT NULL,
    n_passage integer,
    inspection_gid integer
);


CREATE SEQUENCE itv.passage_gid_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE itv.passage_gid_seq OWNED BY itv.passage.gid;


CREATE VIEW itv.v_inspection AS
 SELECT get_all_inspection_data.inspection_gid,
    get_all_inspection_data.nature_res,
    get_all_inspection_data.type_eau,
    get_all_inspection_data.date_deb,
    get_all_inspection_data.date_fin,
    get_all_inspection_data.entreprise,
    get_all_inspection_data.longueur,
    get_all_inspection_data.nom_plan,
    get_all_inspection_data.nom_rapport,
    get_all_inspection_data.nom_txt,
    get_all_inspection_data.remarques,
    get_all_inspection_data.geom
   FROM itv.get_all_inspection_data() get_all_inspection_data(inspection_gid, nature_res, type_eau, date_deb, date_fin, entreprise, longueur, nom_plan, nom_rapport, nom_txt, remarques, geom);


CREATE VIEW itv.v_itv_details AS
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


CREATE VIEW itv.v_itv_details_bcht AS
 SELECT row_number() OVER () AS id,
     get_all_bcht_positions.inspection_gid,
    NULL::text AS id_bcht,
     get_all_bcht_positions.x,
     get_all_bcht_positions.y,
     get_all_bcht_positions.code_obs AS code,
     get_all_bcht_positions.libel_obs AS libelle,
     get_all_bcht_positions.orientatio,
     get_all_bcht_positions.sens_ecoul AS sens_inspe,
    NULL::text AS type_mat,
    NULL::text AS diametre,
     get_all_bcht_positions.id_reg_ent,
     get_all_bcht_positions.id_reg_sor,
     get_all_bcht_positions.geom
    FROM itv.get_all_bcht_positions() get_all_bcht_positions(inspection_gid, id_reg_ent, id_reg_sor, x, y, sens_ecoul, type_obs, fam_obs, code_obs, libel_obs, orientatio, geom);


CREATE VIEW itv.v_itv_details_bcht_lines AS
 SELECT row_number() OVER () AS id,
    get_all_bcht_lines.inspection_gid,
    NULL::text AS id_bcht,
    NULL::double precision AS x,
    NULL::double precision AS y,
    get_all_bcht_lines.code_obs AS code,
    get_all_bcht_lines.libel_obs AS libelle,
    get_all_bcht_lines.orientatio,
    get_all_bcht_lines.sens_ecoul AS sens_inspe,
    NULL::text AS type_mat,
    NULL::text AS diametre,
    get_all_bcht_lines.id_reg_ent,
    get_all_bcht_lines.id_reg_sor,
    get_all_bcht_lines.geom
   FROM itv.get_all_bcht_lines() get_all_bcht_lines(inspection_gid, id_reg_ent, id_reg_sor, sens_ecoul, type_obs, fam_obs, code_obs, libel_obs, orientatio, geom);


CREATE VIEW itv.v_itv_details_geom AS
 SELECT row_number() OVER () AS gid,
    get_all.inspection_gid,
    get_all.id_reg_ent,
    get_all.id_reg_sor,
    get_all.id_troncon,
    get_all.metrage,
    get_all.x,
    get_all.y,
    get_all.n_passage,
    get_all.sens_ecoul,
    get_all.type_obs,
    get_all.fam_obs,
    get_all.code_obs,
    get_all.libel_obs,
    get_all.quan_charg,
    get_all.rmq_obs,
    get_all.orientatio,
    get_all.precipitat,
    get_all.photo,
    get_all.video,
    get_all.video_tps,
    get_all.date_obs,
    get_all.code_insee,
    get_all.geom,
    code_obs_tbl.description,
    code_obs_tbl.caracterisation1,
    code_obs_tbl.caracterisation1_subcode,
    code_obs_tbl.caracterisation1_subdesc,
    code_obs_tbl.caracterisation2,
    code_obs_tbl.caracterisation2_subcode,
    code_obs_tbl.caracterisation2_subdesc,
    code_obs_tbl.quantification1,
    code_obs_tbl.quantification1_unit,
    code_obs_tbl.quantification2,
    code_obs_tbl.quantification2_unit
   FROM (itv.get_all_defect_positions() get_all(inspection_gid, id_reg_ent, id_reg_sor, id_troncon, metrage, x, y, n_passage, sens_ecoul, type_obs, fam_obs, code_obs, libel_obs, quan_charg, rmq_obs, orientatio, precipitat, photo, video, video_tps, date_obs, code_insee, geom)
     LEFT JOIN itv.code_obs code_obs_tbl ON ((get_all.code_obs = (code_obs_tbl.code_obs)::text)));


CREATE VIEW itv.v_itv_physiq_coll AS
 SELECT row_number() OVER () AS gid,
    inspection.gid AS inspection_gid,
    COALESCE(NULLIF(("B01"."AAA")::text, ''::text), ((("B01"."AAD")::text || '_'::text) || ("B01"."AAF")::text)) AS id_troncon,
    NULL::text AS type_res,
        CASE
            WHEN (("B03"."ACD")::text = 'AP'::text) THEN '01'::text
            WHEN (("B03"."ACD")::text = 'AA'::text) THEN '02'::text
            WHEN (("B03"."ACD")::text = 'AH'::text) THEN '03'::text
            WHEN (("B03"."ACD")::text = 'AG'::text) THEN '04'::text
            WHEN (("B03"."ACD")::text = 'AM'::text) THEN '05'::text
            WHEN (("B03"."ACD")::text = 'AO'::text) THEN '06'::text
            WHEN (("B03"."ACD")::text = 'AN'::text) THEN '07'::text
            WHEN (("B03"."ACD")::text = 'AZ'::text) THEN '08'::text
            WHEN (("B03"."ACD")::text = 'AE'::text) THEN '09'::text
            WHEN (("B03"."ACD")::text = 'AV'::text) THEN '10'::text
            WHEN (("B03"."ACD")::text = 'AX'::text) THEN '11'::text
            WHEN (("B03"."ACD")::text = 'AL'::text) THEN '12'::text
            WHEN (("B03"."ACD")::text = 'AW'::text) THEN '13'::text
            WHEN (("B03"."ACD")::text = 'AK'::text) THEN '14'::text
            WHEN (("B03"."ACD")::text = 'Z'::text) THEN '15'::text
            WHEN (("B03"."ACD")::text = 'AU'::text) THEN '16'::text
            WHEN (("B03"."ACD")::text = 'AR'::text) THEN '17'::text
            ELSE '00'::text
        END AS type_mat,
        CASE
            WHEN (("B03"."ACC" IS NULL) OR (("B03"."ACC")::text = ''::text)) THEN "B03"."ACB"
            ELSE NULL::double precision
        END AS diam_nom,
        CASE
            WHEN (("B03"."ACC" IS NOT NULL) AND (("B03"."ACC")::text <> ''::text)) THEN "B03"."ACB"
            ELSE NULL::double precision
        END AS hauteur,
        CASE
            WHEN (("B03"."ACC" IS NOT NULL) AND (("B03"."ACC")::text <> ''::text)) THEN "B03"."ACC"
            ELSE NULL::character varying
        END AS largeur,
        CASE
            WHEN (("B03"."ACA")::text = 'B'::text) THEN '01'::text
            WHEN (("B03"."ACA")::text = 'A'::text) THEN '02'::text
            WHEN (("B03"."ACA")::text = 'D'::text) THEN '03'::text
            WHEN (("B03"."ACA")::text = ''::text) THEN '04'::text
            WHEN (("B03"."ACA")::text = ''::text) THEN '05'::text
            WHEN (("B03"."ACA")::text = ''::text) THEN '06'::text
            WHEN (("B03"."ACA")::text = 'F'::text) THEN '07'::text
            WHEN (("B03"."ACA")::text = ''::text) THEN '08'::text
            ELSE '00'::text
        END AS forme,
    "B01"."AAJ" AS nom_voie,
    "B02"."ABQ" AS longueur_troncon_itv,
    itv.get_longueur_troncon_sig((itv.get_id_sig('ids_coll'::text, (("B01"."AAA")::text)::character varying, inspection.gid))::character varying, inspection.gid) AS longueur_troncon_sig,
    itv.get_id_sig('ids_coll'::text, (("B01"."AAA")::text)::character varying, inspection.gid) AS id_sig
   FROM (((((itv."B01"
     JOIN itv.passage ON (("B01".passage_gid = passage.gid)))
     JOIN itv.inspection ON ((passage.inspection_gid = inspection.gid)))
     JOIN itv."B02" ON (("B02".passage_gid = passage.gid)))
     JOIN itv."B03" ON (("B03".passage_gid = passage.gid)))
     JOIN itv."B04" ON (("B04".passage_gid = passage.gid)))
  GROUP BY inspection.gid, "B01"."AAA", "B01"."AAD", "B01"."AAF", "B01"."AAJ", "B02"."ABQ", "B03"."ACA", "B03"."ACB", "B03"."ACC", "B03"."ACD", inspection.shp_coll_table;


CREATE VIEW itv.v_itv_physiq_reg AS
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


ALTER TABLE ONLY itv."B01" ALTER COLUMN gid SET DEFAULT nextval('itv."B01_gid_seq"'::regclass);


ALTER TABLE ONLY itv."B02" ALTER COLUMN gid SET DEFAULT nextval('itv."B02_gid_seq"'::regclass);


ALTER TABLE ONLY itv."B03" ALTER COLUMN gid SET DEFAULT nextval('itv."B03_gid_seq"'::regclass);


ALTER TABLE ONLY itv."B04" ALTER COLUMN gid SET DEFAULT nextval('itv."B04_gid_seq"'::regclass);


ALTER TABLE ONLY itv."C" ALTER COLUMN gid SET DEFAULT nextval('itv."C_gid_seq"'::regclass);


ALTER TABLE ONLY itv.code_obs ALTER COLUMN id SET DEFAULT nextval('itv.code_obs_id_seq'::regclass);


ALTER TABLE ONLY itv.commune ALTER COLUMN gid SET DEFAULT nextval('itv.commune_gid_seq'::regclass);


ALTER TABLE ONLY itv.ids_coll ALTER COLUMN gid SET DEFAULT nextval('itv.correspondance_coll_gid_seq'::regclass);


ALTER TABLE ONLY itv.ids_reg ALTER COLUMN gid SET DEFAULT nextval('itv.correspondance_reg_gid_seq'::regclass);


ALTER TABLE ONLY itv.inspection ALTER COLUMN gid SET DEFAULT nextval('itv.inspection_gid_seq'::regclass);


ALTER TABLE ONLY itv.passage ALTER COLUMN gid SET DEFAULT nextval('itv.passage_gid_seq'::regclass);













ALTER TABLE ONLY itv.ids_reg
    ADD CONSTRAINT ids_reg_pkey PRIMARY KEY (gid);


ALTER TABLE ONLY itv."C"
    ADD CONSTRAINT c_pkey PRIMARY KEY (gid);


ALTER TABLE ONLY itv.ids_coll
    ADD CONSTRAINT ids_coll_pkey PRIMARY KEY (gid);


ALTER TABLE ONLY itv.inspection
    ADD CONSTRAINT inspection_pkey PRIMARY KEY (gid);


ALTER TABLE ONLY itv."B04"
    ADD CONSTRAINT b04_pkey PRIMARY KEY (gid);


ALTER TABLE ONLY itv."B02"
    ADD CONSTRAINT b02_pkey PRIMARY KEY (gid);


ALTER TABLE ONLY itv.passage
    ADD CONSTRAINT passage_pkey PRIMARY KEY (gid);


ALTER TABLE ONLY itv."B01"
    ADD CONSTRAINT b01_pkey PRIMARY KEY (gid);


ALTER TABLE ONLY itv."B03"
    ADD CONSTRAINT b03_pkey PRIMARY KEY (gid);


ALTER TABLE ONLY itv.code_obs
    ADD CONSTRAINT code_obs_pkey PRIMARY KEY (id);


ALTER TABLE ONLY itv.commune
    ADD CONSTRAINT commune_pkey PRIMARY KEY (gid);


ALTER TABLE ONLY itv.ids_coll
    ADD CONSTRAINT unique_coll_inspection_gid_id_itv UNIQUE (inspection_gid, id_itv);


CREATE INDEX idx_b01_aad ON itv."B01" USING btree ("AAD");


CREATE INDEX idx_b02_passage_gid ON itv."B02" USING btree (passage_gid);


CREATE INDEX idx_ids_reg_inspection_gid ON itv.ids_reg USING btree (inspection_gid);


CREATE INDEX idx_b01_aaf ON itv."B01" USING btree ("AAF");


CREATE INDEX idx_inspection_gid ON itv.inspection USING btree (gid);


CREATE INDEX idx_b01_passage_gid ON itv."B01" USING btree (passage_gid);


CREATE INDEX idx_ids_coll_inspection_gid ON itv.ids_coll USING btree (inspection_gid);


CREATE INDEX commune_geom_geom_idx ON itv.commune USING gist (geom);


CREATE INDEX idx_passage_inspection_gid ON itv.passage USING btree (inspection_gid);

CREATE INDEX idx_ids_reg_inspection_gid_id_itv
    ON itv.ids_reg USING btree (inspection_gid, id_itv);

CREATE INDEX idx_code_obs_code_obs
    ON itv.code_obs USING btree (code_obs);


CREATE INDEX "idx_B03_passage_gid" ON itv."B03" USING btree (passage_gid);


CREATE INDEX "idx_B04_passage_gid" ON itv."B04" USING btree (passage_gid);


CREATE INDEX "idx_C_passage_gid" ON itv."C" USING btree (passage_gid);


ALTER TABLE ONLY itv.passage
    ADD CONSTRAINT passage_inspection_gid_fkey FOREIGN KEY (inspection_gid) REFERENCES itv.inspection(gid) ON DELETE CASCADE;


ALTER TABLE ONLY itv."B01"
    ADD CONSTRAINT b01_passage_gid_fkey FOREIGN KEY (passage_gid) REFERENCES itv.passage(gid) ON DELETE CASCADE;


ALTER TABLE ONLY itv."C"
    ADD CONSTRAINT c_passage_gid_fkey FOREIGN KEY (passage_gid) REFERENCES itv.passage(gid) ON DELETE CASCADE;


ALTER TABLE ONLY itv."B02"
    ADD CONSTRAINT b02_passage_gid_fkey FOREIGN KEY (passage_gid) REFERENCES itv.passage(gid) ON DELETE CASCADE;


ALTER TABLE ONLY itv.ids_reg
    ADD CONSTRAINT ids_reg_inspection_gid_fkey FOREIGN KEY (inspection_gid) REFERENCES itv.inspection(gid) ON DELETE CASCADE;


ALTER TABLE ONLY itv."B04"
    ADD CONSTRAINT b04_passage_gid_fkey FOREIGN KEY (passage_gid) REFERENCES itv.passage(gid) ON DELETE CASCADE;


ALTER TABLE ONLY itv.ids_coll
    ADD CONSTRAINT ids_coll_inspection_gid_fkey FOREIGN KEY (inspection_gid) REFERENCES itv.inspection(gid) ON DELETE CASCADE;


ALTER TABLE ONLY itv."B03"
    ADD CONSTRAINT b03_passage_gid_fkey FOREIGN KEY (passage_gid) REFERENCES itv.passage(gid) ON DELETE CASCADE;
