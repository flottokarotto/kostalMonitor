--  Monitor.Filter - Exact ZOH-discretized PT1 implementation
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Ada.Numerics.Long_Elementary_Functions;

package body Monitor.Filter is

   use type Interfaces.Integer_64;

   function Compute_Alpha
     (Dt_Ms  : Interfaces.Integer_64;
      Tau_Ms : Positive) return Long_Float
   is
      Ratio : Long_Float;
   begin
      if Dt_Ms <= 0 then
         return 0.0;
      end if;
      Ratio := Long_Float (Dt_Ms) / Long_Float (Tau_Ms);
      if Ratio >= 50.0 then
         return 1.0;
      end if;
      return 1.0 - Ada.Numerics.Long_Elementary_Functions.Exp (-Ratio);
   end Compute_Alpha;

   function Step
     (Prev    : Float;
      Raw_Val : Float;
      Alpha   : Long_Float) return Float
   is
   begin
      if not Raw_Val'Valid then
         return Prev;
      end if;
      if not Prev'Valid then
         return Raw_Val;
      end if;
      return Float
        (Long_Float (Prev) + Alpha * (Long_Float (Raw_Val) - Long_Float (Prev)));
   end Step;

   procedure Filter_Phase
     (Prev    : in out Phase_Reading;
      Raw     : Phase_Reading;
      Alpha   : Long_Float)
   is
   begin
      Prev.Power_W   := Step (Prev.Power_W, Raw.Power_W, Alpha);
      Prev.Voltage_V := Step (Prev.Voltage_V, Raw.Voltage_V, Alpha);
      Prev.Current_A := Step (Prev.Current_A, Raw.Current_A, Alpha);
      Prev.VA        := Step (Prev.VA, Raw.VA, Alpha);
      Prev.VAR       := Step (Prev.VAR, Raw.VAR, Alpha);
      Prev.PF        := Step (Prev.PF, Raw.PF, Alpha);
   end Filter_Phase;

   -----------
   -- Reset --
   -----------

   procedure Reset (F : in out Inverter_PT1) is
   begin
      F.Initialized := False;
      F.Last_M      := 0;
      F.State       := (others => <>);
   end Reset;

   procedure Reset (F : in out KSEM_PT1) is
   begin
      F.Initialized := False;
      F.Last_M      := 0;
      F.State       := (others => <>);
   end Reset;

   ------------
   -- Update --
   ------------

   procedure Update
     (F        : in out Inverter_PT1;
      Raw      : Inverter_Sample;
      Now_M    : Interfaces.Integer_64;
      Tau_Ms   : Natural;
      Filtered : out Inverter_Sample)
   is
      Alpha : Long_Float;
   begin
      if Tau_Ms = 0 or else not Raw.Valid then
         F.State       := Raw;
         F.Last_M      := Now_M;
         F.Initialized := Raw.Valid;
         Filtered      := Raw;
         return;
      end if;

      if not F.Initialized then
         F.State       := Raw;
         F.Last_M      := Now_M;
         F.Initialized := True;
         Filtered      := Raw;
         return;
      end if;

      Alpha := Compute_Alpha (Now_M - F.Last_M, Tau_Ms);
      F.Last_M := Now_M;

      --  PT1-filtered analog instantaneous quantities
      F.State.AC_Power_W      := Step (F.State.AC_Power_W, Raw.AC_Power_W, Alpha);
      if Raw.Has_Grid_Metrics and then F.State.Has_Grid_Metrics then
         F.State.AC_Voltage_L1_V := Step (F.State.AC_Voltage_L1_V, Raw.AC_Voltage_L1_V, Alpha);
         F.State.AC_Voltage_L2_V := Step (F.State.AC_Voltage_L2_V, Raw.AC_Voltage_L2_V, Alpha);
         F.State.AC_Voltage_L3_V := Step (F.State.AC_Voltage_L3_V, Raw.AC_Voltage_L3_V, Alpha);
         F.State.AC_Frequency_Hz := Step (F.State.AC_Frequency_Hz, Raw.AC_Frequency_Hz, Alpha);
      else
         F.State.AC_Voltage_L1_V := Raw.AC_Voltage_L1_V;
         F.State.AC_Voltage_L2_V := Raw.AC_Voltage_L2_V;
         F.State.AC_Voltage_L3_V := Raw.AC_Voltage_L3_V;
         F.State.AC_Frequency_Hz := Raw.AC_Frequency_Hz;
      end if;
      F.State.AC_Current_A    := Step (F.State.AC_Current_A, Raw.AC_Current_A, Alpha);
      F.State.AC_Current_L1_A := Step (F.State.AC_Current_L1_A, Raw.AC_Current_L1_A, Alpha);
      F.State.AC_Current_L2_A := Step (F.State.AC_Current_L2_A, Raw.AC_Current_L2_A, Alpha);
      F.State.AC_Current_L3_A := Step (F.State.AC_Current_L3_A, Raw.AC_Current_L3_A, Alpha);
      F.State.AC_VA           := Step (F.State.AC_VA, Raw.AC_VA, Alpha);
      F.State.AC_VAR          := Step (F.State.AC_VAR, Raw.AC_VAR, Alpha);
      F.State.AC_PF           := Step (F.State.AC_PF, Raw.AC_PF, Alpha);
      F.State.DC_Power_W      := Step (F.State.DC_Power_W, Raw.DC_Power_W, Alpha);
      F.State.DC_Voltage_V    := Step (F.State.DC_Voltage_V, Raw.DC_Voltage_V, Alpha);
      F.State.DC_Current_A    := Step (F.State.DC_Current_A, Raw.DC_Current_A, Alpha);
      F.State.Cabinet_Temp_C  := Step (F.State.Cabinet_Temp_C, Raw.Cabinet_Temp_C, Alpha);
      F.State.Heatsink_Temp_C := Step (F.State.Heatsink_Temp_C, Raw.Heatsink_Temp_C, Alpha);

      --  Battery analog fields (cold-start when storage first appears)
      if Raw.Has_Storage and then F.State.Has_Storage then
         F.State.Bat_SOC_Pct    := Step (F.State.Bat_SOC_Pct, Raw.Bat_SOC_Pct, Alpha);
         F.State.Bat_Power_W    := Step (F.State.Bat_Power_W, Raw.Bat_Power_W, Alpha);
         F.State.Bat_Voltage_V  := Step (F.State.Bat_Voltage_V, Raw.Bat_Voltage_V, Alpha);
         F.State.Bat_Current_A  := Step (F.State.Bat_Current_A, Raw.Bat_Current_A, Alpha);
         F.State.Bat_SOH_Pct    := Step (F.State.Bat_SOH_Pct, Raw.Bat_SOH_Pct, Alpha);
         F.State.Bat_Cell_V_Min := Step (F.State.Bat_Cell_V_Min, Raw.Bat_Cell_V_Min, Alpha);
         F.State.Bat_Cell_V_Max := Step (F.State.Bat_Cell_V_Max, Raw.Bat_Cell_V_Max, Alpha);
         F.State.Bat_Cell_V_Avg := Step (F.State.Bat_Cell_V_Avg, Raw.Bat_Cell_V_Avg, Alpha);
      else
         F.State.Bat_SOC_Pct    := Raw.Bat_SOC_Pct;
         F.State.Bat_Power_W    := Raw.Bat_Power_W;
         F.State.Bat_Voltage_V  := Raw.Bat_Voltage_V;
         F.State.Bat_Current_A  := Raw.Bat_Current_A;
         F.State.Bat_SOH_Pct    := Raw.Bat_SOH_Pct;
         F.State.Bat_Cell_V_Min := Raw.Bat_Cell_V_Min;
         F.State.Bat_Cell_V_Max := Raw.Bat_Cell_V_Max;
         F.State.Bat_Cell_V_Avg := Raw.Bat_Cell_V_Avg;
      end if;

      --  MPPT string channels
      for I in 1 .. Max_MPPT_Strings loop
         if Raw.MPPT_Strings (I).Valid
           and then F.State.MPPT_Strings (I).Valid
           and then Raw.MPPT_Strings (I).String_ID = F.State.MPPT_Strings (I).String_ID
         then
            F.State.MPPT_Strings (I).Voltage_V :=
              Step (F.State.MPPT_Strings (I).Voltage_V, Raw.MPPT_Strings (I).Voltage_V, Alpha);
            F.State.MPPT_Strings (I).Current_A :=
              Step (F.State.MPPT_Strings (I).Current_A, Raw.MPPT_Strings (I).Current_A, Alpha);
            F.State.MPPT_Strings (I).Power_W :=
              Step (F.State.MPPT_Strings (I).Power_W, Raw.MPPT_Strings (I).Power_W, Alpha);
            F.State.MPPT_Strings (I).State := Raw.MPPT_Strings (I).State;
         else
            F.State.MPPT_Strings (I) := Raw.MPPT_Strings (I);
         end if;
      end loop;

      --  Raw pass-through fields (never PT1-filtered)
      F.State.Ts_Ms            := Raw.Ts_Ms;
      F.State.AC_Energy_Wh     := Raw.AC_Energy_Wh;
      F.State.Op_State         := Raw.Op_State;
      F.State.Has_Grid_Metrics := Raw.Has_Grid_Metrics;
      F.State.Has_Storage      := Raw.Has_Storage;
      F.State.Bat_Cycles       := Raw.Bat_Cycles;
      F.State.Bat_Status       := Raw.Bat_Status;
      F.State.Bat_Alarm        := Raw.Bat_Alarm;
      F.State.Inv_Events_1     := Raw.Inv_Events_1;
      F.State.Inv_Vendor_Evt_1 := Raw.Inv_Vendor_Evt_1;
      F.State.MPPT_Events      := Raw.MPPT_Events;
      F.State.Bat_Events_1     := Raw.Bat_Events_1;
      F.State.MPPT_Count       := Raw.MPPT_Count;
      F.State.RTT_Ms       := Raw.RTT_Ms;
      F.State.Valid        := Raw.Valid;

      Filtered := F.State;
   end Update;

   procedure Update
     (F        : in out KSEM_PT1;
      Raw      : KSEM_Sample;
      Now_M    : Interfaces.Integer_64;
      Tau_Ms   : Natural;
      Filtered : out KSEM_Sample)
   is
      Alpha : Long_Float;
   begin
      if Tau_Ms = 0 or else not Raw.Valid then
         F.State       := Raw;
         F.Last_M      := Now_M;
         F.Initialized := Raw.Valid;
         Filtered      := Raw;
         return;
      end if;

      if not F.Initialized then
         F.State       := Raw;
         F.Last_M      := Now_M;
         F.Initialized := True;
         Filtered      := Raw;
         return;
      end if;

      Alpha := Compute_Alpha (Now_M - F.Last_M, Tau_Ms);
      F.Last_M := Now_M;

      --  PT1-filtered analog instantaneous quantities
      F.State.Total_Power_W   := Step (F.State.Total_Power_W, Raw.Total_Power_W, Alpha);
      F.State.Voltage_LN_V    := Step (F.State.Voltage_LN_V, Raw.Voltage_LN_V, Alpha);
      F.State.Voltage_LL_V    := Step (F.State.Voltage_LL_V, Raw.Voltage_LL_V, Alpha);
      F.State.Total_Current_A := Step (F.State.Total_Current_A, Raw.Total_Current_A, Alpha);
      F.State.Frequency_Hz    := Step (F.State.Frequency_Hz, Raw.Frequency_Hz, Alpha);
      F.State.Total_VA        := Step (F.State.Total_VA, Raw.Total_VA, Alpha);
      F.State.Total_VAR       := Step (F.State.Total_VAR, Raw.Total_VAR, Alpha);
      F.State.Total_PF        := Step (F.State.Total_PF, Raw.Total_PF, Alpha);
      Filter_Phase (F.State.L1, Raw.L1, Alpha);
      Filter_Phase (F.State.L2, Raw.L2, Alpha);
      Filter_Phase (F.State.L3, Raw.L3, Alpha);

      --  Raw pass-through fields (never PT1-filtered)
      F.State.Ts_Ms        := Raw.Ts_Ms;
      F.State.Total_Exp_Wh := Raw.Total_Exp_Wh;
      F.State.Total_Imp_Wh := Raw.Total_Imp_Wh;
      F.State.Meter_Events := Raw.Meter_Events;
      F.State.RTT_Ms       := Raw.RTT_Ms;
      F.State.Valid        := Raw.Valid;

      Filtered := F.State;
   end Update;

end Monitor.Filter;
