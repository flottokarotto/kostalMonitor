--  Monitor.Time - Implementation (POSIX clock_gettime)
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Interfaces.C;

package body Monitor.Time is

   use type Interfaces.C.int;
   use type Interfaces.Integer_64;

   CLOCK_REALTIME  : constant Interfaces.C.int := 0;
   CLOCK_MONOTONIC : constant Interfaces.C.int := 1;

   type Timespec is record
      Tv_Sec  : Interfaces.C.long := 0;
      Tv_Nsec : Interfaces.C.long := 0;
   end record
     with Convention => C;

   function C_Clock_Gettime
     (Clk_Id : Interfaces.C.int;
      Tp     : access Timespec) return Interfaces.C.int
     with Import,
          Convention    => C,
          External_Name => "clock_gettime";

   function Read_Clock_Ms (Clk_Id : Interfaces.C.int) return Interfaces.Integer_64 is
      Ts : aliased Timespec;
      Rc : constant Interfaces.C.int := C_Clock_Gettime (Clk_Id, Ts'Access);
   begin
      if Rc /= 0 then
         return 0;
      end if;
      return Interfaces.Integer_64 (Ts.Tv_Sec) * 1_000
           + Interfaces.Integer_64 (Ts.Tv_Nsec) / 1_000_000;
   end Read_Clock_Ms;

   ------------
   -- Now_Ms --
   ------------

   function Now_Ms return Timestamp_Ms is
   begin
      return Read_Clock_Ms (CLOCK_REALTIME);
   end Now_Ms;

   ------------------
   -- Monotonic_Ms --
   ------------------

   function Monotonic_Ms return Interfaces.Integer_64 is
   begin
      return Read_Clock_Ms (CLOCK_MONOTONIC);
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
