--  Monitor.Signals - Async-signal-safe POSIX SIGINT/SIGTERM handler
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

package Monitor.Signals is

   procedure Install;
   function Shutdown_Requested return Boolean;

end Monitor.Signals;
