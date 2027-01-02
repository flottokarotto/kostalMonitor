--  Monitor.Systemd - Dependency-free Linux sd_notify & watchdog support
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

package Monitor.Systemd is

   --  Send a raw sd_notify(3) datagram to $NOTIFY_SOCKET.
   --  Returns False if $NOTIFY_SOCKET is unset or delivery failed.
   function Notify (State : String) return Boolean;

   procedure Notify_Ready;
   procedure Notify_Watchdog;
   procedure Notify_Stopping;
   procedure Notify_Status (Msg : String);

   --  Returns $WATCHDOG_USEC converted to milliseconds (0 if disabled or
   --  if $WATCHDOG_PID does not match the current process ID).
   function Watchdog_Interval_Ms return Natural;

end Monitor.Systemd;
