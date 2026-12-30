--  Monitor.Filter - Exact ZOH-discretized PT1 anti-aliasing low-pass filters
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Interfaces;
with Monitor.Types; use Monitor.Types;

package Monitor.Filter is

   type Inverter_PT1 is private;
   type KSEM_PT1 is private;

   procedure Reset (F : in out Inverter_PT1);
   procedure Reset (F : in out KSEM_PT1);

   --  Apply exact Zero-Order-Hold PT1 step using monotonic timestamp Now_M (ms)
   --  and time constant Tau_Ms (0 = bypass).
   --  Cumulative energy counters and discrete status fields always pass through raw.
   procedure Update
     (F        : in out Inverter_PT1;
      Raw      : Inverter_Sample;
      Now_M    : Interfaces.Integer_64;
      Tau_Ms   : Natural;
      Filtered : out Inverter_Sample);

   procedure Update
     (F        : in out KSEM_PT1;
      Raw      : KSEM_Sample;
      Now_M    : Interfaces.Integer_64;
      Tau_Ms   : Natural;
      Filtered : out KSEM_Sample);

private

   type Inverter_PT1 is record
      Initialized : Boolean := False;
      Last_M      : Interfaces.Integer_64 := 0;
      State       : Inverter_Sample;
   end record;

   type KSEM_PT1 is record
      Initialized : Boolean := False;
      Last_M      : Interfaces.Integer_64 := 0;
      State       : KSEM_Sample;
   end record;

end Monitor.Filter;
