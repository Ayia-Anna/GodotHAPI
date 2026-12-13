HoudiniNode3D
==========

Overview
--------

``HoudiniNode3D`` is the default node you will use to bring an HDA into Godot.
This page focuses on ``HoudiniNode3D`` data exchange, split into Inputs and Outputs.
Its properties and methods are listed in :ref:`the class reference<class_HoudiniNode3D>`,
and what it does with them is :doc:`/api/node3d_modules`.

``HoudiniNode3D`` supports:

- Feeding Path3D, MeshInstance3D, CSGShape3D, and Terrain3D into Houdini
- Generating bespoke geo as MeshInstance3D nodes, including LODs and material assignment
- Instancing meshes via MultiMeshInstance3D nodes
- Generating Terrain3D terrains from heightfields
- Spawning Terrain3D instancer content from points
- Spawning nodes by class name and setting most properties
- Spawning scenes by resource path

Usage
-----

Create a ``HoudiniNode3D`` in your scene, open the GodotHAPI bottom panel, assign an HDA, then recook.
Inputs are converted to Houdini data before cook, and outputs are regenerated after cook based on
attributes described below.

What a Cook Does
----------------

Every recook runs the same sequence, and the timing of each step is printed to the
session log when it finishes:

1. **Instantiate.** The HDA is created in the running session if it is not there yet,
   and the node's transform is sent across. On the first instantiation the parameters
   stashed in the scene are restored, which is how a cooked scene survives a session
   restart.
2. **Inputs.** Each Godot node wired to an input is converted and connected. See
   :doc:`Inputs <inputs/index>`.
3. **Cook.** Houdini does the work.
4. **Outputs.** The ``Outputs`` child is deleted and rebuilt from the cooked geometry.

.. warning::

   ``Outputs`` is destroyed and recreated on every cook. Anything you parent under it
   by hand disappears. Put your own nodes beside the ``HoudiniNode3D``, not inside its
   output.

GodotHAPI only runs the output handlers the cook actually fed: an HDA emitting a mesh does
not pay for the point, curve or terrain paths. Nothing is needed from you for that —
it is derived from the cooked geometry.

Cooking From Code
-----------------

``cook()`` is a coroutine, so a script can drive it:

.. code-block:: gdscript

    @tool
    extends Node3D

    @onready var houdini_node: HoudiniNode3D = $MyHDA

    func regenerate(seed_value: int) -> void:
        var asset_node := houdini_node.houdini_get_asset_node()
        await houdini_node.agent.task(asset_node.set_parm("seed", seed_value))
        await houdini_node.cook()
        # Outputs now exist under houdini_node/Outputs

This is the same entry point the bottom panel's **Recook** button uses. For reading the
result yourself rather than letting the handlers build nodes, see
:doc:`Reading Output in Code </api/geo_output>`.

For a node that does something ``HoudiniNode3D`` does not -- its own attributes, its own output
nodes, several HDAs chained together -- write your own rather than subclassing this one. It is
an ordinary script over the same helper and the same output library; see
:doc:`Writing Your Own Node </api/custom_nodes/index>`.

Inputs
------

The following sections describe what ``HoudiniNode3D`` sends into Houdini when you connect different
Godot node types as HDA inputs.

Supported input types include Path3D, MeshInstance3D, CSGShape3D, and Terrain3D.

.. toctree::
   :maxdepth: 2

   inputs/index

Outputs
-------

The following sections describe output-side attributes read after cook. Choose the output type
that best fits your use case: geometry, instancing, object spawning, or Terrain3D.

.. toctree::
   :maxdepth: 2

   outputs/index

Parameters
----------

The following sections describe how HDA parameter UI is generated in the GodotHAPI bottom panel,
which parameter families are supported, and known limitations.

.. toctree::
   :maxdepth: 2

   parameters/index
