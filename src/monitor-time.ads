--  Monitor.Time - Millisecond wall-clock and monotonic timestamps
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Interfaces;

package Monitor.Time is

   subtype Timestamp_Ms is Interfaces.Integer_64;

   --  UTC Unix epoch time in milliseconds (standard Ada.Calendar)
   function Now_Ms return Timestamp_Ms;

   --  Monotonic clock in milliseconds (standard Ada.Real_Time) for RTT & scheduling
   function Monotonic_Ms return Interfaces.Integer_64;

   --  Monotonic clock truncated to Unsigned_32 for Ada_Modbus.Master
   function Modbus_Tick_Ms return Interfaces.Unsigned_32;

end Monitor.Time;
