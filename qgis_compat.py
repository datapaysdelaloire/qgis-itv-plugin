# -*- coding: utf-8 -*-
"""Couche de compatibilité QGIS 3 (Qt5/PyQt5) / QGIS 4 (Qt6/PyQt6).

Centralise les constantes et appels dont la forme diffère selon la version
de QGIS ou de PyQt, afin que le reste du plugin reste identique.

SPDX-License-Identifier: MIT
Copyright (c) 2025 NAOMIS
"""
from qgis.core import Qgis, QgsMapLayerProxyModel, QgsVectorFileWriter, QgsWkbTypes
from qgis.PyQt.QtCore import QVariant

try:  # Qt6 : QAction est dans QtGui
    from qgis.PyQt.QtGui import QAction  # noqa: F401
except ImportError:  # Qt5 : QAction est dans QtWidgets
    from qgis.PyQt.QtWidgets import QAction  # noqa: F401


def _qgis_version_int():
    try:
        return Qgis.versionInt()
    except AttributeError:
        return Qgis.QGIS_VERSION_INT


# --- Types de champs -------------------------------------------------------
# QGIS >= 3.38 attend QMetaType.Type ; QVariant.Type n'existe plus en PyQt6.
if _qgis_version_int() >= 33800:
    from qgis.PyQt.QtCore import QMetaType

    FIELD_INT = QMetaType.Type.Int
    FIELD_DOUBLE = QMetaType.Type.Double
    FIELD_STRING = QMetaType.Type.QString
else:
    FIELD_INT = QVariant.Int
    FIELD_DOUBLE = QVariant.Double
    FIELD_STRING = QVariant.String


# --- Types de géométrie ----------------------------------------------------
if hasattr(Qgis, "GeometryType"):  # QGIS >= 3.30
    GEOM_POINT = Qgis.GeometryType.Point
    GEOM_LINE = Qgis.GeometryType.Line
else:
    GEOM_POINT = QgsWkbTypes.PointGeometry
    GEOM_LINE = QgsWkbTypes.LineGeometry


# --- Filtres de couches ----------------------------------------------------
if hasattr(Qgis, "LayerFilter"):  # QGIS >= 3.34
    LAYER_FILTER_POINT = Qgis.LayerFilter.PointLayer
    LAYER_FILTER_LINE = Qgis.LayerFilter.LineLayer
else:
    LAYER_FILTER_POINT = QgsMapLayerProxyModel.PointLayer
    LAYER_FILTER_LINE = QgsMapLayerProxyModel.LineLayer


# --- Niveaux de messages ---------------------------------------------------
if hasattr(Qgis, "MessageLevel"):
    MSG_INFO = Qgis.MessageLevel.Info
    MSG_WARNING = Qgis.MessageLevel.Warning
else:
    MSG_INFO = Qgis.Info
    MSG_WARNING = Qgis.Warning


# --- Écriture vectorielle --------------------------------------------------
def _enum(owner, scoped_name, member):
    scope = getattr(owner, scoped_name, None)
    if scope is not None and hasattr(scope, member):
        return getattr(scope, member)
    return getattr(owner, member)


WRITER_CREATE_OR_OVERWRITE_LAYER = _enum(
    QgsVectorFileWriter, "ActionOnExistingFile", "CreateOrOverwriteLayer"
)
WRITER_NO_ERROR = _enum(QgsVectorFileWriter, "WriterError", "NoError")


def write_vector_layer(layer, uri, transform_context, options):
    """Écrit une couche et retourne (code_erreur, message_erreur)."""
    if hasattr(QgsVectorFileWriter, "writeAsVectorFormatV3"):  # QGIS >= 3.20
        result = QgsVectorFileWriter.writeAsVectorFormatV3(
            layer, uri, transform_context, options
        )
    else:
        result = QgsVectorFileWriter.writeAsVectorFormatV2(
            layer, uri, transform_context, options
        )
    return result[0], result[1]


# --- Divers ----------------------------------------------------------------
def exec_dialog(dialog):
    """Exécute un dialogue modal (exec_() n'existe plus en PyQt6)."""
    run = getattr(dialog, "exec", None) or getattr(dialog, "exec_")
    return run()
