Output handlers
===============

What turns a cook's geometry into Godot nodes, one class per output type, plus the pieces they share. See :doc:`/api/node3d_modules`.

.. list-table::
   :widths: 34 66
   :header-rows: 1

   * - Class
     - Description
   * - :ref:`HoudiniMeshOutput<class_HoudiniMeshOutput>`
     - Turns the surfaces of a cooked HDA into ``MeshInstance3D``\ s under ``Outputs/``.
   * - :ref:`HoudiniMultiMeshOutput<class_HoudiniMultiMeshOutput>`
     - Instances an existing mesh resource once per output point through a ``MultiMesh``.
   * - :ref:`HoudiniObjectOutput<class_HoudiniObjectOutput>`
     - Spawns one Godot node per output point.
   * - :ref:`HoudiniCurveOutput<class_HoudiniCurveOutput>`
     - Turns the curves of a cooked HDA into ``Path3D`` nodes under ``Outputs/``.
   * - :ref:`HoudiniCurveBuilder<class_HoudiniCurveBuilder>`
     - Converts the curve dictionaries a curve fetch returns into ``Curve3D``\ s.
   * - :ref:`HoudiniPointUtil<class_HoudiniPointUtil>`
     - Point attribute maths shared by every handler that scatters something.
   * - :ref:`HoudiniPropertyUtil<class_HoudiniPropertyUtil>`
     - Applies the ``houdini_custom_properties`` dictionary an HDA can attach to a spawned object onto the object itself.

.. toctree::
   :maxdepth: 1
   :hidden:

   class_houdinimeshoutput
   class_houdinimultimeshoutput
   class_houdiniobjectoutput
   class_houdinicurveoutput
   class_houdinicurvebuilder
   class_houdinipointutil
   class_houdinipropertyutil
