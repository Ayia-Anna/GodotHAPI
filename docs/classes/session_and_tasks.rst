Session, tasks and logging
==========================

The session itself, the queue every Houdini call goes through, and where messages come out. See :doc:`/api/task_pattern` and :doc:`/api/logging`.

.. list-table::
   :widths: 34 66
   :header-rows: 1

   * - Class
     - Description
   * - :ref:`HoudiniEngine<class_HoudiniEngine>`
     - Singleton entry point for GodotHAPI session management, task scheduling, and HDA discovery.
   * - :ref:`HoudiniTask<class_HoudiniTask>`
     - Represents an asynchronous task submitted to the GodotHAPI task scheduler.
   * - :ref:`HoudiniLog<class_HoudiniLog>`
     - GodotHAPI's logger, shared by the C++ side and GDScript.

.. toctree::
   :maxdepth: 1
   :hidden:

   class_houdiniengine
   class_houdinitask
   class_houdinilog
