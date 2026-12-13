Writing a node
==============

The node GodotHAPI ships, the helper a node of your own holds, and what the two of them pass around. See :doc:`/api/custom_nodes/index`.

.. list-table::
   :widths: 34 66
   :header-rows: 1

   * - Class
     - Description
   * - :ref:`HoudiniNode3D<class_HoudiniNode3D>`
     - Brings a Houdini Digital Asset into a Godot scene.
   * - :ref:`HoudiniAssetAgent<class_HoudiniAssetAgent>`
     - Holds the HDAs one Godot node owns, and does the fiddly parts of driving them.
   * - :ref:`HoudiniOutputContext<class_HoudiniOutputContext>`
     - Everything one output handler is given to work with.
   * - :ref:`HoudiniNodeUtil<class_HoudiniNodeUtil>`
     - Shared plumbing for :ref:`HoudiniNode3D<class_HoudiniNode3D>` and its output handlers.
   * - :ref:`HoudiniInputNodes<class_HoudiniInputNodes>`
     - Turns the Godot nodes wired into a :ref:`HoudiniNode3D<class_HoudiniNode3D>` into GodotHAPI input nodes.
   * - :ref:`HoudiniCookTimings<class_HoudiniCookTimings>`
     - Collects the per-phase timings of a ``cook()`` call.

.. toctree::
   :maxdepth: 1
   :hidden:

   class_houdininode3d
   class_houdiniassetagent
   class_houdinioutputcontext
   class_houdininodeutil
   class_houdiniinputnodes
   class_houdinicooktimings
