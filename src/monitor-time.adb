--  Monitor.Time - Implementation (portable standard Ada.Calendar / Ada.Real_Time)
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Ada.Calendar;
with Ada.Calendar.Arithmetic;
with Ada.Calendar.Formatting;
with Ada.Real_Time;

package body Monitor.Time is

   use type Interfaces.Integer_64;

   Unix_Epoch : constant Ada.Calendar.Time :=
     Ada.Calendar.Formatting.Time_Of
       (Year      => 1970,
        Month     => 1,
        Day       => 1,
        Time_Zone => 0);

   ------------
   -- Now_Ms --
   ------------

   function Now_Ms return Timestamp_Ms is
      Days  : Ada.Calendar.Arithmetic.Day_Count;
      Secs  : Duration;
      Leaps : Ada.Calendar.Arithmetic.Leap_Seconds_Count;
   begin
      Ada.Calendar.Arithmetic.Difference
        (Left         => Ada.Calendar.Clock,
         Right        => Unix_Epoch,
         Days         => Days,
         Seconds      => Secs,
         Leap_Seconds => Leaps);  --  adalang-analyzer: ignore Dead_Store -- rationale: POSIX epoch ms excludes leap seconds; out parameter required by Ada.Calendar.Arithmetic.Difference
      return Interfaces.Integer_64 (Days) * 86_400_000
           + Interfaces.Integer_64 (Long_Float'Truncation (Long_Float (Secs) * 1_000.0));
   end Now_Ms;

   ------------------
   -- Monotonic_Ms --
   ------------------

   function Monotonic_Ms return Interfaces.Integer_64 is
      Secs : Ada.Real_Time.Seconds_Count;
      Sub  : Ada.Real_Time.Time_Span;
   begin
      Ada.Real_Time.Split (Ada.Real_Time.Clock, Secs, Sub);
      return Interfaces.Integer_64 (Secs) * 1_000
           + Interfaces.Integer_64
               (Long_Float'Truncation
                  (Long_Float (Ada.Real_Time.To_Duration (Sub)) * 1_000.0));
   end Monotonic_Ms;

   --------------------
   -- Modbus_Tick_Ms --
   --------------------

   function Modbus_Tick_Ms return Interfaces.Unsigned_32 is
      use type Interfaces.Unsigned_64;
      M : constant Interfaces.Unsigned_64 :=
        Interfaces.Unsigned_64 (Monotonic_Ms);
   begin
      return Interfaces.Unsigned_32 (M mod (Interfaces.Unsigned_64 (Interfaces.Unsigned_32'Last) + 1));
   end Modbus_Tick_Ms;

end Monitor.Time;
