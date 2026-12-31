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

   --  Attach accumulated pre-PT1 raw extrema from the current decimation window
   --  onto Sample (for permanent rollups) and reset the window accumulator.
   procedure Attach_And_Reset_Window
     (F      : in out Inverter_PT1;
      Sample : in out Inverter_Sample);

   procedure Attach_And_Reset_Window
     (F      : in out KSEM_PT1;
      Sample : in out KSEM_Sample);

private

   type Inverter_PT1 is record
      Initialized   : Boolean := False;
      Last_M        : Interfaces.Integer_64 := 0;
      State         : Inverter_Sample;
      Win_Has       : Boolean := False;
      Win_Peak_PV_W : Float   := 0.0;
      Win_Peak_AC_W : Float   := 0.0;
      Win_Has_V     : Boolean := False;
      Win_V_Min_V   : Float   := 0.0;
      Win_V_Max_V   : Float   := 0.0;
      Win_Has_F     : Boolean := False;
      Win_F_Min_Hz  : Float   := 0.0;
      Win_F_Max_Hz  : Float   := 0.0;
   end record;

   type KSEM_PT1 is record
      Initialized    : Boolean := False;
      Last_M         : Interfaces.Integer_64 := 0;
      State          : KSEM_Sample;
      Win_Has        : Boolean := False;
      Win_Max_Grid_W : Float   := 0.0;
      Win_Min_Grid_W : Float   := 0.0;
      Win_Has_V      : Boolean := False;
      Win_V_Min_V    : Float   := 0.0;
      Win_V_Max_V    : Float   := 0.0;
      Win_Has_F      : Boolean := False;
      Win_F_Min_Hz   : Float   := 0.0;
      Win_F_Max_Hz   : Float   := 0.0;
   end record;

end Monitor.Filter;
