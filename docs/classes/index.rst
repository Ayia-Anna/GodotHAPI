GodotHAPI Class Reference
=========================

Every class GodotHAPI registers. The C++ pages come from the class reference XML in
``demo/addons/godot_hapi/doc_classes``; the GDScript pages are generated from the scripts'
own ``##`` comments, so a class page and the editor's built-in help say the same thing.

Houdini Engine nodes
--------------------

One Godot object per node in the Houdini session. Everything a cook does is a method on one of these, and every one of those methods returns a :ref:`HoudiniTask<class_HoudiniTask>`.

- :ref:`HoudiniAssetNode<class_HoudiniAssetNode>`
- :ref:`HoudiniMergeNode<class_HoudiniMergeNode>`
- :ref:`HoudiniInputNode<class_HoudiniInputNode>`
- :ref:`HoudiniCurveInputNode<class_HoudiniCurveInputNode>`
- :ref:`HoudiniHeightfieldInputNode<class_HoudiniHeightfieldInputNode>`

Node base classes
-----------------

Shared by the nodes above. None can be instantiated; they are here because the methods a node inherits are documented on the class that declares them.

- :ref:`HoudiniBaseNode<class_HoudiniBaseNode>`
- :ref:`HoudiniTrackableNode<class_HoudiniTrackableNode>`
- :ref:`HoudiniTransformableNode<class_HoudiniTransformableNode>`
- :ref:`HoudiniTransformableNamedNode<class_HoudiniTransformableNamedNode>`
- :ref:`HoudiniInputReceiverNode<class_HoudiniInputReceiverNode>`
- :ref:`HoudiniTransformableInputReceiverNode<class_HoudiniTransformableInputReceiverNode>`
- :ref:`HoudiniBaseInputNode<class_HoudiniBaseInputNode>`

Session, tasks and logging
--------------------------

The session itself, the queue every Houdini call goes through, and where messages come out. See :doc:`/api/task_pattern` and :doc:`/api/logging`.

- :ref:`HoudiniEngine<class_HoudiniEngine>`
- :ref:`HoudiniTask<class_HoudiniTask>`
- :ref:`HoudiniLog<class_HoudiniLog>`

Reading a cook's output
-----------------------

Points and surfaces as they sit in C++, filtered and split without being copied into Godot until asked for. See :doc:`/api/geo_output`.

- :ref:`HoudiniPointOutput<class_HoudiniPointOutput>`
- :ref:`HoudiniPointSelection<class_HoudiniPointSelection>`
- :ref:`HoudiniSurfaceOutput<class_HoudiniSurfaceOutput>`
- :ref:`HoudiniSurfaceSelection<class_HoudiniSurfaceSelection>`

Writing a node
--------------

The node GodotHAPI ships, the helper a node of your own holds, and what the two of them pass around. See :doc:`/api/custom_nodes/index`.

- :ref:`HoudiniNode3D<class_HoudiniNode3D>`
- :ref:`HoudiniAssetAgent<class_HoudiniAssetAgent>`
- :ref:`HoudiniOutputContext<class_HoudiniOutputContext>`
- :ref:`HoudiniNodeUtil<class_HoudiniNodeUtil>`
- :ref:`HoudiniInputNodes<class_HoudiniInputNodes>`
- :ref:`HoudiniCookTimings<class_HoudiniCookTimings>`

Output handlers
---------------

What turns a cook's geometry into Godot nodes, one class per output type, plus the pieces they share. See :doc:`/api/node3d_modules`.

- :ref:`HoudiniMeshOutput<class_HoudiniMeshOutput>`
- :ref:`HoudiniMultiMeshOutput<class_HoudiniMultiMeshOutput>`
- :ref:`HoudiniObjectOutput<class_HoudiniObjectOutput>`
- :ref:`HoudiniCurveOutput<class_HoudiniCurveOutput>`
- :ref:`HoudiniCurveBuilder<class_HoudiniCurveBuilder>`
- :ref:`HoudiniPointUtil<class_HoudiniPointUtil>`
- :ref:`HoudiniPropertyUtil<class_HoudiniPropertyUtil>`

Terrain3D
---------

Heightfields in both directions, for projects using the optional Terrain3D addon. None of it refers to Terrain3D's types directly, so GodotHAPI runs without the addon installed.

- :ref:`HoudiniTerrain3DInput<class_HoudiniTerrain3DInput>`
- :ref:`HoudiniTerrain3DOutput<class_HoudiniTerrain3DOutput>`
- :ref:`HoudiniTerrain3DInstancer<class_HoudiniTerrain3DInstancer>`
- :ref:`HoudiniTerrain3DUtil<class_HoudiniTerrain3DUtil>`

Resources
---------

What GodotHAPI saves to disk.

- :ref:`HDAResource<class_HDAResource>`
- :ref:`HoudiniHDAPreset<class_HoudiniHDAPreset>`
- :ref:`HoudiniFetchPointsConfig<class_HoudiniFetchPointsConfig>`
- :ref:`HoudiniFetchSurfacesConfig<class_HoudiniFetchSurfacesConfig>`

.. toctree::
   :maxdepth: 2
   :hidden:

   houdini_engine_nodes
   node_base_classes
   session_and_tasks
   reading_output
   writing_a_node
   output_handlers
   terrain3d
   resources
