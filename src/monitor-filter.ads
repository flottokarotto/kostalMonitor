--  Monitor.Filter - Exact ZOH-discretized PT1 low-pass filter building blocks
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Interfaces;
with Monitor.Types; use Monitor.Types;

package Monitor.Filter is

   --  Reusable scalar ZOH-PT1 low-pass filter for a single analog channel.
   type PT1_Channel is tagged private;

   procedure Reset (Self : in out PT1_Channel);
   function Is_Initialized (Self : PT1_Channel) return Boolean;
   function Value (Self : PT1_Channel) return Float;

   --  Exact ZOH smoothing factor alpha = 1 - exp(-Dt_Ms / Tau_Ms) in [0, 1].
   function Compute_Alpha
     (Dt_Ms  : Interfaces.Integer_64;
      Tau_Ms : Positive) return Long_Float;

   --  Standalone single-channel update (Tau_Ms = 0 bypasses directly to Raw).
   procedure Update
     (Self   : in out PT1_Channel;
      Raw    : Float;
      Dt_Ms  : Interfaces.Integer_64;
      Tau_Ms : Natural;
      Output : out Float);

   --  Fast path using a precomputed Alpha in [0, 1] shared across channels.
   procedure Step
     (Self   : in out PT1_Channel;
      Raw    : Float;
      Alpha  : Long_Float;
      Output : out Float);

   --  Composite device filters built from PT1_Channel and Window_Range blocks.
   type Inverter_PT1 is tagged private;
   type KSEM_PT1 is tagged private;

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

   type PT1_Channel is tagged record
      Initialized : Boolean    := False;
      State       : Long_Float := 0.0;
   end record;

   type Window_Range is tagged record
      Has_Value : Boolean := False;
      Min_Val   : Float   := 0.0;
      Max_Val   : Float   := 0.0;
   end record;

   type Phase_PT1 is tagged record
      Power_W   : PT1_Channel;
      Voltage_V : PT1_Channel;
      Current_A : PT1_Channel;
      VA        : PT1_Channel;
      VAR       : PT1_Channel;
      PF        : PT1_Channel;
   end record;

   type MPPT_PT1 is tagged record
      String_ID : Natural := 0;
      Voltage_V : PT1_Channel;
      Current_A : PT1_Channel;
      Power_W   : PT1_Channel;
   end record;

   type MPPT_PT1_Array is array (1 .. Max_MPPT_Strings) of MPPT_PT1;

   type Inverter_PT1 is tagged record
      Initialized     : Boolean := False;
      Last_M          : Interfaces.Integer_64 := 0;
      AC_Power_W      : PT1_Channel;
      AC_Voltage_L1_V : PT1_Channel;
      AC_Voltage_L2_V : PT1_Channel;
      AC_Voltage_L3_V : PT1_Channel;
      AC_Current_A    : PT1_Channel;
      AC_Current_L1_A : PT1_Channel;
      AC_Current_L2_A : PT1_Channel;
      AC_Current_L3_A : PT1_Channel;
      AC_Frequency_Hz : PT1_Channel;
      AC_VA           : PT1_Channel;
      AC_VAR          : PT1_Channel;
      AC_PF           : PT1_Channel;
      DC_Power_W      : PT1_Channel;
      DC_Voltage_V    : PT1_Channel;
      DC_Current_A    : PT1_Channel;
      Cabinet_Temp_C  : PT1_Channel;
      Heatsink_Temp_C : PT1_Channel;
      Bat_SOC_Pct     : PT1_Channel;
      Bat_Power_W     : PT1_Channel;
      Bat_Voltage_V   : PT1_Channel;
      Bat_Current_A   : PT1_Channel;
      Bat_SOH_Pct     : PT1_Channel;
      Bat_Cell_V_Min  : PT1_Channel;
      Bat_Cell_V_Max  : PT1_Channel;
      Bat_Cell_V_Avg  : PT1_Channel;
      MPPT            : MPPT_PT1_Array;
      Win_PV          : Window_Range;
      Win_AC          : Window_Range;
      Win_V           : Window_Range;
      Win_F           : Window_Range;
   end record;

   type KSEM_PT1 is tagged record
      Initialized     : Boolean := False;
      Last_M          : Interfaces.Integer_64 := 0;
      Total_Power_W   : PT1_Channel;
      Voltage_LN_V    : PT1_Channel;
      Voltage_LL_V    : PT1_Channel;
      Total_Current_A : PT1_Channel;
      Frequency_Hz    : PT1_Channel;
      Total_VA        : PT1_Channel;
      Total_VAR       : PT1_Channel;
      Total_PF        : PT1_Channel;
      L1              : Phase_PT1;
      L2              : Phase_PT1;
      L3              : Phase_PT1;
      Win_Grid        : Window_Range;
      Win_V           : Window_Range;
      Win_F           : Window_Range;
   end record;

end Monitor.Filter;
