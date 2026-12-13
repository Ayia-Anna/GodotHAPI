Geometry Output
===============

By default, mesh output is created on the Godot side as ``MeshInstance3D`` nodes. This output
type is used for creating custom mesh geometry with properties like LODs, materials, and
collision shapes.

Mesh Creation & Vertex-Seam Splitting
--------------------------------------

GodotHAPI transfers ``P``, ``N``, ``uv``, ``uv2``, ``Cd``, ``tangentu``, and ``tangentv`` directly
into Godot's contiguous ``Packed*Array`` buffers with zero per-vertex ``Variant`` boxing.

Both **Point** and **Vertex** attribute owners are supported:

- When Houdini writes ``HAPI_ATTROWNER_VERTEX`` attributes (such as hard-edge normals, UV/UV2
  islands, per-corner vertex colors, or tangents), C++ ``fetch_surfaces`` automatically performs
  deduplicated per-vertex seam splitting while welding identical corners.
- Meshes without vertex attributes stay on the zero-overhead point fast path.

Point Attributes
----------------

Common vertex data is specified via point attributes:

.. list-table::
   :header-rows: 1
   :widths: 27 15 15 43

   * - Attribute Name
     - Attribute Type
     - Attribute Owner
     - Description
   * - ``N``
     - Vector
     - Point
     - Mesh normals
   * - ``Cd``
     - Vector
     - Point
     - Vertex colors
   * - ``uv``
     - Vector
     - Point
     - First UV channel
   * - ``uv2``
     - Vector
     - Point
     - Second UV channel
   * - ``tangentu``
     - Vector
     - Point
     - Tangent U. If missing, Godot can generate tangents
   * - ``tangentv``
     - Vector
     - Point
     - Tangent V. If missing, Godot can generate tangents

Primitive Attributes
--------------------

Mesh output is controlled by primitive attributes:

.. list-table::
   :header-rows: 1
   :widths: 27 15 15 43

   * - Attribute Name
     - Attribute Type
     - Attribute Owner
     - Description
   * - ``godot_lod``
     - Float
     - Prim
     - LOD switch distance value in range 0–1. Most detailed mesh should be 0
   * - ``godot_mesh_instance``
     - String
     - Prim
     - Output node path/name under HoudiniNode3D/Outputs. One HDA can create multiple meshes, split by this path attribute
   * - ``godot_material``
     - String
     - Prim
     - Material resource path assigned
   * - ``godot_storage_mode``
     - Int
     - Prim
     - 0 = MeshInstance3D in scene, 1 = save as resource only, 2 = save as resource and spawn MeshInstance3D
   * - ``godot_resource_save_path``
     - String
     - Prim
     - Mesh resource save path when ``godot_storage_mode`` > 0
   * - ``godot_col_type``
     - Int
     - Prim
     - Collision type: 0 = no collision, 1 = multiple convex shapes, 2 = single convex shape, 3 = trimesh collision
   * - ``godot_col_decomp_settings``
     - Dictionary
     - Prim
     - Convex decomposition settings used when ``godot_col_type`` = 1. See below for accepted keys.

Example
-------

A wrangle over primitives, marking the output as one mesh with a material and a
trimesh collider:

.. code-block:: c

   // Primitive wrangle on the geometry you want to output
   s@godot_mesh_instance = "Building";              // one MeshInstance3D named Building
   s@godot_material = "res://materials/brick.tres"; // one surface per material value
   i@godot_col_type = 3;                            // 3 = trimesh collision

That produces ``HoudiniNode3D/Outputs/Building`` with the brick material applied and a
collision shape generated from the mesh. Splitting the same geometry across two
``godot_material`` values gives one mesh with two surfaces; two ``godot_mesh_instance``
values give two nodes.

Splitting Output into Multiple Meshes
--------------------------------------

You can split one output into multiple meshes by assigning different
``godot_mesh_instance`` paths across primitives. This is useful for organizing outputs
or applying different materials and settings per mesh.

Convex Decomposition Settings
------------------------------

The ``godot_col_decomp_settings`` dictionary accepts the following keys when generating 
multiple convex collision shapes:

- ``convex_hull_approximation`` (bool)
- ``convex_hull_downsampling`` (int)
- ``max_concavity`` (float)
- ``max_convex_hulls`` (int)
- ``max_num_vertices_per_convex_hull`` (int)
- ``min_volume_per_convex_hull`` (float)
- ``mode`` (int)
- ``normalize_mesh`` (bool)
- ``plane_downsampling`` (int)
- ``project_hull_vertices`` (bool)
- ``resolution`` (int)
- ``resolution_axes_clipping_bias`` (float)
- ``symmetry_planes_clipping_bias`` (float)

For detailed information about these settings, see the `Godot MeshConvexDecompositionSettings documentation <https://docs.godotengine.org/en/stable/classes/class_meshconvexdecompositionsettings.html>`_.


Render Optimization Attributes (HoudiniMeshOptimizer)
-----------------------------------------------------

Drive Godot 4's native rendering optimizations directly from Houdini attributes:

.. list-table::
   :header-rows: 1
   :widths: 32 14 54

   * - Attribute
     - Type
     - Effect
   * - ``godot_auto_lod``
     - Int
     - ``1`` = Generates hardware Mesh LODs via ``ImporterMesh.generate_lods()``
   * - ``godot_lod_merge_angle`` / ``godot_lod_split_angle``
     - Float
     - Auto LOD normal merge/split angle thresholds in degrees (defaults ``60.0`` / ``25.0``)
   * - ``godot_generate_uv2`` / ``godot_uv2_texel_size``
     - Int / Float
     - ``1`` = Runs ``ArrayMesh.lightmap_unwrap()`` and sets ``GI_MODE_STATIC``
   * - ``godot_generate_occluder``
     - Int
     - ``1`` = Builds an ``ArrayOccluder3D`` + ``OccluderInstance3D`` child
   * - ``godot_visibility_range_begin`` / ``end``
     - Float
     - Sets ``GeometryInstance3D.visibility_range_begin`` / ``visibility_range_end``

Collisions, Triggers & Occluder Groups (HoudiniCollisionBuilder)
-----------------------------------------------------------------

In addition to ``godot_col_type`` (``0``–``8``), GodotHAPI recognizes standard Houdini primitive groups:

- ``collision_geo`` / ``collision_geo_trimesh`` -> ``StaticBody3D`` + ``ConcavePolygonShape3D`` (hidden mesh)
- ``collision_geo_convex`` -> ``StaticBody3D`` + ``ConvexPolygonShape3D`` (hidden mesh)
- ``collision_geo_simple_box`` / ``_sphere`` / ``_capsule`` -> ``BoxShape3D`` / ``SphereShape3D`` / ``CapsuleShape3D``
- ``rendered_collision_geo*`` -> Keeps the visual ``MeshInstance3D`` visible alongside the collider
- ``trigger`` / ``collision_geo_trigger*`` (or ``i@godot_col_trigger = 1``) -> ``Area3D`` trigger volume
- ``occluder_geo*`` / ``rendered_occluder_geo*`` -> ``OccluderInstance3D``

Sockets & Node Post-Processing
------------------------------

- **Sockets (``HoudiniSocketOutput``)**: Points with ``s@mesh_socket_name`` (or
  ``s@godot_mesh_socket`` / ``i@godot_is_socket = 1``) spawn oriented ``Marker3D`` nodes under ``Outputs/``.
- **Post-Processing (``HoudiniOutputPostProcessor``)**: Applies ``s@godot_groups``,
  ``i@godot_collision_layer``, ``i@godot_collision_mask``, ``s@godot_script``, and
  ``s@godot_attr_store`` / ``godot_meta_*`` (``Node.set_meta()``).
- **Data Tables (``HoudiniDataOutput``)**: Tag attributes with ``s@godot_data_table`` (and optional
  ``s@godot_data_export_path`` for ``.tres`` / ``.json`` / ``.csv``) to export ``HoudiniDataTable``
  resources and generate typed GDScript ``Resource`` classes via ``generate_typed_resource_script()``.
