MeshInstance3D and CSGShape3D Inputs
=====================================

Both MeshInstance3D and CSGShape3D are sent to Houdini as mesh geometry. CSGShape3D nodes
are automatically converted to mesh format before transmission.

Conversion
----------

MeshInstance3D and CSGShape3D are sent as mesh geometry. CSGShape3D is converted to mesh first.

Common Attributes
-----------------

The following attributes are available on the Houdini side for both input types:

.. list-table::
   :header-rows: 1
   :widths: 32 18 12 38

   * - Attribute Name
     - Attribute Type
     - Owner
     - Description
   * - ``P``
     - Float3
     - Point
     - Point positions
   * - ``Cd``
     - Float3
     - Point
     - Vertex color input. If no source color exists, defaults to white
   * - ``_godot_surface_id``
     - Int
     - Prim
     - Surface index of each primitive (useful for per-surface logic)
   * - ``_godot_surface_material``
     - String
     - Prim
     - Material path for each primitive surface (or empty)
   * - ``_godot_node_path``
     - String
     - Prim
     - Godot scene path of the source node

Example
-------

The metadata arrives as primitive attributes, so an HDA can react to which node it was
handed or which material a face had:

.. code-block:: c

   // Primitive wrangle on the input geometry
   if (s@_godot_surface_material == "res://materials/glass.tres") {
       @group_glass = 1;
   }

   // The Godot node this came from, useful when one input takes several nodes
   s@source = s@_godot_node_path;

Sending it back out is the mirror image: set ``godot_material`` on the output
primitives and GodotHAPI assigns the material to the generated surface. See
:doc:`Geometry Output </node_reference/outputs/geometry_output>`.

MeshInstance3D-Specific Attributes
-----------------------------------

MeshInstance3D inputs include additional attributes:

.. list-table::
   :header-rows: 1
   :widths: 42 15 12 31

   * - Attribute Name
     - Attribute Type
     - Owner
     - Description
   * - ``_godot_resource_path``
     - String
     - Prim
     - Mesh resource path from the source MeshInstance3D
   * - ``_godot_surface_override_material_i``
     - String
     - Prim
     - Per-surface override material path (index i), or empty if unset
