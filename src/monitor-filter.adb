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

   procedure Accumulate_Voltage
     (Has_V : in out Boolean;
      V_Min : in out Float;
      V_Max : in out Float;
      V1, V2, V3 : Float)
   is
      Vs : constant array (1 .. 3) of Float := [V1, V2, V3];
   begin
      for V of Vs loop
         if V'Valid and then V > 50.0 and then V <= 1000.0 then
            if not Has_V then
               V_Min := V;
               V_Max := V;
               Has_V := True;
            else
               if V < V_Min then V_Min := V; end if;
               if V > V_Max then V_Max := V; end if;
            end if;
         end if;
      end loop;
   end Accumulate_Voltage;

   procedure Accumulate_Freq
     (Has_F : in out Boolean;
      F_Min : in out Float;
      F_Max : in out Float;
      Freq  : Float)
   is
   begin
      if Freq'Valid and then Freq > 1.0 and then Freq <= 100.0 then
         if not Has_F then
            F_Min := Freq;
            F_Max := Freq;
            Has_F := True;
         else
            if Freq < F_Min then F_Min := Freq; end if;
            if Freq > F_Max then F_Max := Freq; end if;
         end if;
      end if;
   end Accumulate_Freq;

   procedure Accumulate_Inv_Window (F : in out Inverter_PT1; Raw : Inverter_Sample) is
      PV_W : constant Float := Float'Max (0.0, (if Raw.DC_Power_W'Valid then Raw.DC_Power_W else 0.0));
      AC_W : constant Float := Float'Max (0.0, (if Raw.AC_Power_W'Valid then Raw.AC_Power_W else 0.0));
   begin
      if not Raw.Valid then
         return;
      end if;
      if not F.Win_Has then
         F.Win_Peak_PV_W := PV_W;
         F.Win_Peak_AC_W := AC_W;
         F.Win_Has       := True;
      else
         if PV_W > F.Win_Peak_PV_W then F.Win_Peak_PV_W := PV_W; end if;
         if AC_W > F.Win_Peak_AC_W then F.Win_Peak_AC_W := AC_W; end if;
      end if;
      if Raw.Has_Grid_Metrics then
         Accumulate_Voltage
           (F.Win_Has_V, F.Win_V_Min_V, F.Win_V_Max_V,
            Raw.AC_Voltage_L1_V, Raw.AC_Voltage_L2_V, Raw.AC_Voltage_L3_V);
         Accumulate_Freq (F.Win_Has_F, F.Win_F_Min_Hz, F.Win_F_Max_Hz, Raw.AC_Frequency_Hz);
      end if;
   end Accumulate_Inv_Window;

   procedure Accumulate_KSEM_Window (F : in out KSEM_PT1; Raw : KSEM_Sample) is
      Grid_W : constant Float := (if Raw.Total_Power_W'Valid then Raw.Total_Power_W else 0.0);
   begin
      if not Raw.Valid then
         return;
      end if;
      if not F.Win_Has then
         F.Win_Max_Grid_W := Grid_W;
         F.Win_Min_Grid_W := Grid_W;
         F.Win_Has        := True;
      else
         if Grid_W > F.Win_Max_Grid_W then F.Win_Max_Grid_W := Grid_W; end if;
         if Grid_W < F.Win_Min_Grid_W then F.Win_Min_Grid_W := Grid_W; end if;
      end if;
      Accumulate_Voltage
        (F.Win_Has_V, F.Win_V_Min_V, F.Win_V_Max_V,
         Raw.L1.Voltage_V, Raw.L2.Voltage_V, Raw.L3.Voltage_V);
      Accumulate_Freq (F.Win_Has_F, F.Win_F_Min_Hz, F.Win_F_Max_Hz, Raw.Frequency_Hz);
   end Accumulate_KSEM_Window;

   -----------
   -- Reset --
   -----------

   procedure Reset (F : in out Inverter_PT1) is
   begin
      F.Initialized   := False;
      F.Last_M        := 0;
      F.State         := (others => <>);
      F.Win_Has       := False;
      F.Win_Peak_PV_W := 0.0;
      F.Win_Peak_AC_W := 0.0;
      F.Win_Has_V     := False;
      F.Win_V_Min_V   := 0.0;
      F.Win_V_Max_V   := 0.0;
      F.Win_Has_F     := False;
      F.Win_F_Min_Hz  := 0.0;
      F.Win_F_Max_Hz  := 0.0;
   end Reset;

   procedure Reset (F : in out KSEM_PT1) is
   begin
      F.Initialized    := False;
      F.Last_M         := 0;
      F.State          := (others => <>);
      F.Win_Has        := False;
      F.Win_Max_Grid_W := 0.0;
      F.Win_Min_Grid_W := 0.0;
      F.Win_Has_V      := False;
      F.Win_V_Min_V    := 0.0;
      F.Win_V_Max_V    := 0.0;
      F.Win_Has_F      := False;
      F.Win_F_Min_Hz   := 0.0;
      F.Win_F_Max_Hz   := 0.0;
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
      Accumulate_Inv_Window (F, Raw);

      if Tau_Ms = 0 or else not Raw.Valid then
         F.State                 := Raw;
         F.State.Has_Raw_Extrema := False;
         F.Last_M                := Now_M;
         F.Initialized           := Raw.Valid;
         Filtered                := F.State;
         return;
      end if;

      if not F.Initialized then
         F.State                 := Raw;
         F.State.Has_Raw_Extrema := False;
         F.Last_M                := Now_M;
         F.Initialized           := True;
         Filtered                := F.State;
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
      F.State.Has_Raw_Extrema  := False;
      F.State.RTT_Ms           := Raw.RTT_Ms;
      F.State.Valid            := Raw.Valid;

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
      Accumulate_KSEM_Window (F, Raw);

      if Tau_Ms = 0 or else not Raw.Valid then
         F.State                 := Raw;
         F.State.Has_Raw_Extrema := False;
         F.Last_M                := Now_M;
         F.Initialized           := Raw.Valid;
         Filtered                := F.State;
         return;
      end if;

      if not F.Initialized then
         F.State                 := Raw;
         F.State.Has_Raw_Extrema := False;
         F.Last_M                := Now_M;
         F.Initialized           := True;
         Filtered                := F.State;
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
      F.State.Meter_Events    := Raw.Meter_Events;
      F.State.Has_Raw_Extrema := False;
      F.State.RTT_Ms          := Raw.RTT_Ms;
      F.State.Valid           := Raw.Valid;

      Filtered := F.State;
   end Update;

   -----------------------------
   -- Attach_And_Reset_Window --
   -----------------------------

   procedure Attach_And_Reset_Window
     (F      : in out Inverter_PT1;
      Sample : in out Inverter_Sample)
   is
   begin
      if F.Win_Has then
         Sample.Has_Raw_Extrema := True;
         Sample.Raw_Peak_PV_W   := F.Win_Peak_PV_W;
         Sample.Raw_Peak_AC_W   := F.Win_Peak_AC_W;
         if F.Win_Has_V then
            Sample.Raw_V_Min_V := F.Win_V_Min_V;
            Sample.Raw_V_Max_V := F.Win_V_Max_V;
         else
            Sample.Raw_V_Min_V := 0.0;
            Sample.Raw_V_Max_V := 0.0;
         end if;
         if F.Win_Has_F then
            Sample.Raw_F_Min_Hz := F.Win_F_Min_Hz;
            Sample.Raw_F_Max_Hz := F.Win_F_Max_Hz;
         else
            Sample.Raw_F_Min_Hz := 0.0;
            Sample.Raw_F_Max_Hz := 0.0;
         end if;
      else
         Sample.Has_Raw_Extrema := False;
      end if;
      F.Win_Has       := False;
      F.Win_Peak_PV_W := 0.0;
      F.Win_Peak_AC_W := 0.0;
      F.Win_Has_V     := False;
      F.Win_V_Min_V   := 0.0;
      F.Win_V_Max_V   := 0.0;
      F.Win_Has_F     := False;
      F.Win_F_Min_Hz  := 0.0;
      F.Win_F_Max_Hz  := 0.0;
   end Attach_And_Reset_Window;

   procedure Attach_And_Reset_Window
     (F      : in out KSEM_PT1;
      Sample : in out KSEM_Sample)
   is
   begin
      if F.Win_Has then
         Sample.Has_Raw_Extrema := True;
         Sample.Raw_Max_Grid_W  := F.Win_Max_Grid_W;
         Sample.Raw_Min_Grid_W  := F.Win_Min_Grid_W;
         if F.Win_Has_V then
            Sample.Raw_V_Min_V := F.Win_V_Min_V;
            Sample.Raw_V_Max_V := F.Win_V_Max_V;
         else
            Sample.Raw_V_Min_V := 0.0;
            Sample.Raw_V_Max_V := 0.0;
         end if;
         if F.Win_Has_F then
            Sample.Raw_F_Min_Hz := F.Win_F_Min_Hz;
            Sample.Raw_F_Max_Hz := F.Win_F_Max_Hz;
         else
            Sample.Raw_F_Min_Hz := 0.0;
            Sample.Raw_F_Max_Hz := 0.0;
         end if;
      else
         Sample.Has_Raw_Extrema := False;
      end if;
      F.Win_Has        := False;
      F.Win_Max_Grid_W := 0.0;
      F.Win_Min_Grid_W := 0.0;
      F.Win_Has_V      := False;
      F.Win_V_Min_V    := 0.0;
      F.Win_V_Max_V    := 0.0;
      F.Win_Has_F      := False;
      F.Win_F_Min_Hz   := 0.0;
      F.Win_F_Max_Hz   := 0.0;
   end Attach_And_Reset_Window;

end Monitor.Filter;
