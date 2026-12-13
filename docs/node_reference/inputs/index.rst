Inputs
======

GodotHAPI uses a **priority-ordered pluggable adapter registry** (``HoudiniInputNodes``) to
convert Godot scene nodes wired into HDA input slots (or ``HoudiniNodeSync.push_inputs``) into
Houdini geometry. Multiple Godot nodes wired into the same input slot are automatically merged
via ``HoudiniMergeNode``.

Incremental Input Hashing
-------------------------

Before uploading any scene node, ``HoudiniInputNodes.compute_input_signature()`` hashes the
node's world transform, geometry/curve/cell state, and input ``settings``. If the existing
``HoudiniBaseNode`` is still valid and the signature matches, GodotHAPI skips the redundant
HAPI upload completely. Set ``settings["incremental_hash"] = false`` to force re-upload.

Built-in Input Adapters
-----------------------

.. list-table::
   :header-rows: 1
   :widths: 10 22 20 30 18

   * - Priority
     - Adapter ID
     - Godot Node Type
     - Sent to Houdini As
     - Key ``settings``
   * - **110**
     - ``hda_direct_link``
     - ``HoudiniNode3D``
     - **Direct Houdini node ID link** (zero geometry round-trip)
     - —
   * - **100**
     - ``path_3d``
     - ``Path3D``
     - Native cubic **Bezier Curve** (``in``/``out``/``tilt``/``closed``) or resampled polyline
     - ``native_bezier``
   * - **90**
     - ``mesh_instance_3d``
     - ``MeshInstance3D``
     - Triangulated mesh (``P``, ``N``, ``uv``, ``uv2``, ``Cd``, materials) or Reference point
     - ``keep_world_transform``, ``import_as_reference``
   * - **85**
     - ``multimesh_instance_3d``
     - ``MultiMeshInstance3D``
     - Point cloud (``P``, ``orient``, ``scale``, ``Cd``, ``godot_custom_data``)
     - ``keep_world_transform``
   * - **82**
     - ``grid_map``
     - ``GridMap``
     - **3D Voxel point cloud** (``P``, ``orient``, ``cell_item``, ``cell_coord``, ``item_name``)
     - ``keep_world_transform``
   * - **80**
     - ``csg_shape_3d``
     - ``CSGShape3D`` / ``CSGCombiner3D``
     - Baked boolean mesh for live greyboxing
     - ``keep_world_transform``
   * - **78**
     - ``navigation_region_3d``
     - ``NavigationRegion3D``
     - Walkable ``NavigationMesh`` polygons as Houdini mesh
     - ``keep_world_transform``
   * - **75**
     - ``tile_map_layer``
     - ``TileMapLayer``
     - **2D Tile point cloud** (``P``, ``tile_source_id``, ``tile_alt_id``, ``tile_atlas``)
     - ``plane``, ``tile_scale``
   * - **72**
     - ``polygon_2d``
     - ``Polygon2D``
     - Closed 3D curve on XZ or XY plane
     - ``plane``, ``scale_2d``
   * - **70**
     - ``path_2d``
     - ``Path2D``
     - Native cubic Bezier curve preserving ``Curve2D`` handles
     - ``plane``, ``scale_2d``
   * - **70**
     - ``terrain_3d``
     - ``Terrain3D``
     - Houdini HeightField layers (``height``, control/color masks)
     - Terrain region bounds
   * - **65**
     - ``area_3d_bounding_volume``
     - ``Area3D``
     - Auto-collects overlapping ``MeshInstance3D`` nodes inside world AABB
     - ``import_as_reference``
   * - **50**
     - ``recursive_container``
     - ``Node3D`` container
     - Recursively merges all descendant ``MeshInstance3D`` nodes
     - ``import_as_reference``

Detailed Input Guides
---------------------

.. toctree::
   :maxdepth: 1

   path3d_input
   meshinstance3d_csgshape_input
   terrain3d_input
