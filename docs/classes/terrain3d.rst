Terrain3D
=========

Heightfields in both directions, for projects using the optional Terrain3D addon. None of it refers to Terrain3D's types directly, so GodotHAPI runs without the addon installed.

.. list-table::
   :widths: 34 66
   :header-rows: 1

   * - Class
     - Description
   * - :ref:`HoudiniTerrain3DInput<class_HoudiniTerrain3DInput>`
     - Reads an existing Terrain3D node into heightfield layers Houdini can consume.
   * - :ref:`HoudiniTerrain3DOutput<class_HoudiniTerrain3DOutput>`
     - Builds a Terrain3D node from the heightfield layers of a cooked HDA.
   * - :ref:`HoudiniTerrain3DInstancer<class_HoudiniTerrain3DInstancer>`
     - Scatters scenes onto an existing Terrain3D through its instancer.
   * - :ref:`HoudiniTerrain3DUtil<class_HoudiniTerrain3DUtil>`
     - Helpers shared by the Terrain3D input, output and instancer paths.

.. toctree::
   :maxdepth: 1
   :hidden:

   class_houdiniterrain3dinput
   class_houdiniterrain3doutput
   class_houdiniterrain3dinstancer
   class_houdiniterrain3dutil
