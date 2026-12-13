Getting Started
===============

License Requirements
--------------------

You need a Houdini FX, Core, Indie, or commercial Houdini Engine license to use this integration.

Houdini Indie requires Houdini **22.0.510** or later. GodotHAPI identifies itself to Houdini Engine as a
Godot client by setting ``HAPI_CLIENT_NAME=godot``, which is what lets Houdini Engine accept an
Indie license. Earlier builds ignore it and still require a commercial license.

This applies to sessions GodotHAPI starts itself. If you connect to a Houdini Engine server that was
already running, start that server with ``HAPI_CLIENT_NAME=godot`` in its environment as well.

Houdini & Godot Versions
------------------------

- **Houdini 22.0+** (verified on **Houdini 22.0.466 / HAPI 9.0**; compatible with 22.0.429+).
- **Godot 4.8+** (verified on **4.8.1-rc**; GDExtension ``compatibility_minimum`` is ``4.4``).
- **Platforms**: Windows ``x86_64`` and Linux ``x86_64`` (*macOS is not supported*).

No Houdini license is required to compile the GDExtension. At runtime, ``libHAPIL`` is loaded
dynamically only when a session starts, so your Godot project opens normally even on machines
without Houdini installed.

Installation
------------

1. Copy ``demo/addons/godot_hapi`` into ``<your-project>/addons/godot_hapi``.
2. Open **Project -> Project Settings -> Plugins** and enable **GodotHAPI**.
3. Set ``godot_hapi/houdini_installation_path`` in **Project Settings** (under the **General** tab)
   to your Houdini 22.0 installation directory:

   - **Windows:** ``C:/Program Files/Side Effects Software/Houdini 22.0.466``
   - **Linux:** ``/opt/hfs22.0`` (the symlink to the installed build)

   Leaving the setting empty is fine too: GodotHAPI falls back to ``$HFS``, and then to the
   stock install path for your platform.

.. image:: /_static/images/editor_overview.png
   :alt: GodotHAPI running inside the Godot 4.8+ Editor
   :align: center

Your First Cook
---------------

Nothing happens until a Houdini Engine session is running (unless **Auto Start Session** is enabled
in the **HDA** tab).

1. Open the **GodotHAPI** panel at the bottom of the editor and go to the **Session** tab.
2. Pick a connection type (**Named Pipe** is the default) and press **Start Session**.
3. The status line turns green (for example, *Connected (Owned)* or *Connected (SessionSync)*).
   The color-coded log console beneath it shows initialization and per-cook timing breakdowns.

.. image:: /_static/images/session_tab.png
   :alt: GodotHAPI Session Tab showing Connected status and cook timing summary
   :align: center

Then bring in an HDA:

4. Add a **HoudiniNode3D** to your scene.
5. Select it and press **Select HDA** in the Inspector, set ``hda_file_path`` to an ``.hda`` /
   ``.otl`` / Expanded HDA directory, or set ``asset_name`` directly (for example ``Sop/my_tool``).
6. Press **Recook** in the Inspector quick bar or in the **HDA** bottom panel tab.

The HDA's parameters appear in the **HDA** tab, and its output appears in the scene tree
under a child node called ``Outputs``.

If nothing appears, check the **Session** log and ensure your HDA outputs renderable geometry or
carries the expected ``godot_*`` attributes listed in :doc:`/node_reference/outputs/index`.

Session Types & Shared Memory
-----------------------------

GodotHAPI supports all three HAPI Thrift session transports:

.. list-table::
   :widths: 22 28 50
   :header-rows: 1

   * - Type
     - Connection Data
     - When to use it
   * - **Named Pipe** *(Default)*
     - Pipe name (e.g. ``hapi``)
     - Daily local HDA iteration (fast, zero firewall prompts). Connects to an existing server
       including Houdini Session Sync, or starts a server if needed.
   * - **Shared Memory** (``SESSION_IN_PROCESS``)
     - Buffer name (e.g. ``hapi``)
     - High-poly meshes, dense point clouds, and 32-bit float COPs textures. Transfers geometry
       buffers through RAM instead of pipe serialization.
   * - **TCP Port**
     - Port number (e.g. ``9090``)
     - Remote/LAN Houdini Engine servers or custom ports.

For **Shared Memory**, configure buffer size and mode in **Project Settings** or directly in the
**Session** tab:

- ``godot_hapi/session/shared_memory_buffer_size_mb`` (default ``500`` MB, range ``16..8192``)
- ``godot_hapi/session/shared_memory_ring_buffer`` (``true`` = cyclic Ring Buffer for streaming;
  ``false`` = Fixed Buffer)

A session outlives a single cook, so cooking several HDAs reuses it. Stopping the session resets
every node's Houdini state; the next cook re-instantiates from the parameters stashed in the scene.

SessionSync & HIP Debugging
---------------------------

From the **Session** tab or **Project -> Tools -> GodotHAPI**:

- **Launch Session Sync**: Launches Houdini GUI with ``-hess=pipe:`` / ``port:`` / ``shared:``,
  polls until ready, attaches Godot automatically, and enables live SessionSync.
- **Save HIP...** / **Load HIP...**: Snapshots the live Houdini Engine session (including all
  uploaded Godot inputs and HDA parameters) to ``.hip`` / ``.hiplc`` / ``.hipnc`` for inspection,
  or loads a ``.hip`` scene into the active session.
- **Open in Houdini**: Saves a temporary ``.hip`` and launches Houdini GUI immediately so you can
  debug why an HDA cooked unexpectedly.
- **Use Houdini Time** / **Sync Viewport**: Synchronizes timeline evaluation and 3D viewport
  cameras between Godot and Houdini.

Coordinate Systems
------------------

Unlike Unity (Left-Handed Y-Up) and Unreal (Left-Handed Z-Up in centimeters), **Godot 4 and
Houdini share the exact same right-handed Y-up meter world space**:

.. list-table::
   :widths: 22 24 24 30
   :header-rows: 1

   * - Property
     - Houdini
     - Godot 4
     - Conversion Required
   * - **Handedness**
     - Right-Handed
     - Right-Handed
     - **None**
   * - **Up Axis**
     - ``+Y``
     - ``+Y``
     - **None**
   * - **Scale Units**
     - Meters (``1 unit = 1m``)
     - Meters (``1 unit = 1m``)
     - **None (1:1)**
   * - **UV Origin**
     - Bottom-Left ``(0, 0)``
     - Top-Left ``(0, 0)``
     - **V-axis flipped (``1.0 - v``)** in C++
   * - **Bitangent (``tangentv``)**
     - Houdini handedness
     - Godot MikkTSpace
     - **Inverted automatically** in C++

Positions, rotations, quaternions (``orient``), transforms, and cameras match 1:1 with zero
handedness inversion.

Troubleshooting
---------------

The **Session** tab's log is the first place to look. It shows everything GodotHAPI does,
filtered by level and subsystem, and **Save log...** writes it to a file worth attaching
to a bug report. See :doc:`Logging </api/logging>` for what the levels mean and how to
turn on file logging.

Common issues:

- *Session fails to start* — verify ``godot_hapi/houdini_installation_path`` or ``$HFS`` points to
  your Houdini 22.0 root directory. Use **Project -> Tools -> GodotHAPI -> Session Diagnostics**
  to inspect the resolved path and active license tier.
- *Shared Memory hangs or fails to reconnect* — check for an orphaned ``HARS`` process in Task
  Manager / ``ps`` and ensure ``shared_memory_buffer_size_mb`` fits within available RAM.
- *Cook succeeds but nothing appears* — the HDA cooked, but no output was emitted or marked with
  ``godot_*`` attributes. See :doc:`/node_reference/outputs/index`.
