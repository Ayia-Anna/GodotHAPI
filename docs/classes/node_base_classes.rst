Node base classes
=================

Shared by the nodes above. None can be instantiated; they are here because the methods a node inherits are documented on the class that declares them.

.. list-table::
   :widths: 34 66
   :header-rows: 1

   * - Class
     - Description
   * - :ref:`HoudiniBaseNode<class_HoudiniBaseNode>`
     - Virtual base class for all GodotHAPI node wrappers.
   * - :ref:`HoudiniTrackableNode<class_HoudiniTrackableNode>`
     - Abstract base interface for GodotHAPI nodes tracked by session manager.
   * - :ref:`HoudiniTransformableNode<class_HoudiniTransformableNode>`
     - Base node type with transform synchronization support.
   * - :ref:`HoudiniTransformableNamedNode<class_HoudiniTransformableNamedNode>`
     - Virtual transformable base that stores an internal node name.
   * - :ref:`HoudiniInputReceiverNode<class_HoudiniInputReceiverNode>`
     - Base node type that can receive node inputs.
   * - :ref:`HoudiniTransformableInputReceiverNode<class_HoudiniTransformableInputReceiverNode>`
     - Input receiver base that also supports transform updates.
   * - :ref:`HoudiniBaseInputNode<class_HoudiniBaseInputNode>`
     - Base class for nodes that send source data from Godot to Houdini.

.. toctree::
   :maxdepth: 1
   :hidden:

   class_houdinibasenode
   class_houdinitrackablenode
   class_houdinitransformablenode
   class_houdinitransformablenamednode
   class_houdiniinputreceivernode
   class_houdinitransformableinputreceivernode
   class_houdinibaseinputnode
