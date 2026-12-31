--  Monitor.Metrics - Prometheus text exposition format (0.0.4) renderer
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Monitor.Types;         use Monitor.Types;

package Monitor.Metrics is

   --  Renders live telemetry, poller health, active events, and SQLite stats
   --  in Prometheus text exposition format (version 0.0.4).
   function Render_Prometheus
     (Snap : Live_Snapshot;
      DB   : DB_Stats) return Unbounded_String;

end Monitor.Metrics;
