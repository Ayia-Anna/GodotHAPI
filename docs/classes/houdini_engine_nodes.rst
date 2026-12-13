Houdini Engine nodes
====================

One Godot object per node in the Houdini session. Everything a cook does is a method on one of these, and every one of those methods returns a :ref:`HoudiniTask<class_HoudiniTask>`.

.. list-table::
   :widths: 34 66
   :header-rows: 1

   * - Class
     - Description
   * - :ref:`HoudiniAssetNode<class_HoudiniAssetNode>`
     - Represents an instantiated Houdini Digital Asset (HDA) node.
   * - :ref:`HoudiniMergeNode<class_HoudiniMergeNode>`
     - Wrapper around a Houdini Merge SOP node.
   * - :ref:`HoudiniInputNode<class_HoudiniInputNode>`
     - Creates Houdini input geometry from Godot mesh sources.
   * - :ref:`HoudiniCurveInputNode<class_HoudiniCurveInputNode>`
     - Creates Houdini curve input geometry from a ``Path3D``.
   * - :ref:`HoudiniHeightfieldInputNode<class_HoudiniHeightfieldInputNode>`
     - Builds Houdini HeightField input layers from Godot images.

.. toctree::
   :maxdepth: 1
   :hidden:

   class_houdiniassetnode
   class_houdinimergenode
   class_houdiniinputnode
   class_houdinicurveinputnode
   class_houdiniheightfieldinputnode
