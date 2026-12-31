--  Monitor.Filter - Exact ZOH-discretized PT1 implementation
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Ada.Numerics.Long_Elementary_Functions;

package body Monitor.Filter is

   use type Interfaces.Integer_64;

   -------------------
   -- Compute_Alpha --
   -------------------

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

   -----------------
   -- PT1_Channel --
   -----------------

   procedure Reset (Self : in out PT1_Channel) is
   begin
      Self.Initialized := False;
      Self.State       := 0.0;
   end Reset;

   function Is_Initialized (Self : PT1_Channel) return Boolean is
     (Self.Initialized);

   function Value (Self : PT1_Channel) return Float is
     (if Self.Initialized then Float (Self.State) else 0.0);

   procedure Step
     (Self   : in out PT1_Channel;
      Raw    : Float;
      Alpha  : Long_Float;
      Output : out Float)
   is
   begin
      if not Raw'Valid then
         Output := Value (Self);
         return;
      end if;

      if not Self.Initialized or else Alpha >= 1.0 then
         Self.State       := Long_Float (Raw);
         Self.Initialized := True;
      elsif Alpha > 0.0 then
         Self.State := Self.State + Alpha * (Long_Float (Raw) - Self.State);
      end if;

      Output := Float (Self.State);
   end Step;

   procedure Update
     (Self   : in out PT1_Channel;
      Raw    : Float;
      Dt_Ms  : Interfaces.Integer_64;
      Tau_Ms : Natural;
      Output : out Float)
   is
      Alpha : constant Long_Float :=
        (if Tau_Ms = 0 then 1.0 else Compute_Alpha (Dt_Ms, Tau_Ms));
   begin
      Self.Step (Raw, Alpha, Output);
   end Update;

   ------------------
   -- Window_Range --
   ------------------

   procedure Reset_Range (R : in out Window_Range) is
   begin
      R.Has_Value := False;
      R.Min_Val   := 0.0;
      R.Max_Val   := 0.0;
   end Reset_Range;

   procedure Observe_Range (R : in out Window_Range; Val : Float) is
   begin
      if not Val'Valid then
         return;
      end if;
      if not R.Has_Value then
         R.Min_Val   := Val;
         R.Max_Val   := Val;
         R.Has_Value := True;
      else
         if Val < R.Min_Val then R.Min_Val := Val; end if;
         if Val > R.Max_Val then R.Max_Val := Val; end if;
      end if;
   end Observe_Range;

   procedure Observe_Voltages (R : in out Window_Range; V1, V2, V3 : Float) is
      Vs : constant array (1 .. 3) of Float := [V1, V2, V3];
   begin
      for V of Vs loop
         if V'Valid and then V > 50.0 and then V <= 1000.0 then
            Observe_Range (R, V);
         end if;
      end loop;
   end Observe_Voltages;

   procedure Observe_Freq (R : in out Window_Range; Freq : Float) is
   begin
      if Freq'Valid and then Freq > 1.0 and then Freq <= 100.0 then
         Observe_Range (R, Freq);
      end if;
   end Observe_Freq;

   ---------------
   -- Phase_PT1 --
   ---------------

   procedure Reset_Phase (P : in out Phase_PT1) is
   begin
      P.Power_W.Reset;
      P.Voltage_V.Reset;
      P.Current_A.Reset;
      P.VA.Reset;
      P.VAR.Reset;
      P.PF.Reset;
   end Reset_Phase;

   procedure Step_Phase
     (P      : in out Phase_PT1;
      Raw    : Phase_Reading;
      Alpha  : Long_Float;
      Output : out Phase_Reading)
   is
   begin
      P.Power_W.Step (Raw.Power_W, Alpha, Output.Power_W);
      P.Voltage_V.Step (Raw.Voltage_V, Alpha, Output.Voltage_V);
      P.Current_A.Step (Raw.Current_A, Alpha, Output.Current_A);
      P.VA.Step (Raw.VA, Alpha, Output.VA);
      P.VAR.Step (Raw.VAR, Alpha, Output.VAR);
      P.PF.Step (Raw.PF, Alpha, Output.PF);
   end Step_Phase;

   --------------
   -- MPPT_PT1 --
   --------------

   procedure Reset_MPPT (M : in out MPPT_PT1) is
   begin
      M.String_ID := 0;
      M.Voltage_V.Reset;
      M.Current_A.Reset;
      M.Power_W.Reset;
   end Reset_MPPT;

   procedure Step_MPPT
     (M      : in out MPPT_PT1;
      Raw    : MPPT_String_Data;
      Alpha  : Long_Float;
      Output : out MPPT_String_Data)
   is
   begin
      if not Raw.Valid then
         Reset_MPPT (M);
         Output := Raw;
         return;
      end if;

      if M.String_ID /= Raw.String_ID then
         M.String_ID := Raw.String_ID;
         M.Voltage_V.Reset;
         M.Current_A.Reset;
         M.Power_W.Reset;
      end if;

      Output.String_ID := Raw.String_ID;
      Output.State     := Raw.State;
      Output.Valid     := Raw.Valid;
      M.Voltage_V.Step (Raw.Voltage_V, Alpha, Output.Voltage_V);
      M.Current_A.Step (Raw.Current_A, Alpha, Output.Current_A);
      M.Power_W.Step (Raw.Power_W, Alpha, Output.Power_W);
   end Step_MPPT;

   -----------
   -- Reset --
   -----------

   procedure Reset (F : in out Inverter_PT1) is
   begin
      F.Initialized := False;
      F.Last_M      := 0;
      F.AC_Power_W.Reset;
      F.AC_Voltage_L1_V.Reset;
      F.AC_Voltage_L2_V.Reset;
      F.AC_Voltage_L3_V.Reset;
      F.AC_Current_A.Reset;
      F.AC_Current_L1_A.Reset;
      F.AC_Current_L2_A.Reset;
      F.AC_Current_L3_A.Reset;
      F.AC_Frequency_Hz.Reset;
      F.AC_VA.Reset;
      F.AC_VAR.Reset;
      F.AC_PF.Reset;
      F.DC_Power_W.Reset;
      F.DC_Voltage_V.Reset;
      F.DC_Current_A.Reset;
      F.Cabinet_Temp_C.Reset;
      F.Heatsink_Temp_C.Reset;
      F.Bat_SOC_Pct.Reset;
      F.Bat_Power_W.Reset;
      F.Bat_Voltage_V.Reset;
      F.Bat_Current_A.Reset;
      F.Bat_SOH_Pct.Reset;
      F.Bat_Cell_V_Min.Reset;
      F.Bat_Cell_V_Max.Reset;
      F.Bat_Cell_V_Avg.Reset;
      for I in F.MPPT'Range loop
         Reset_MPPT (F.MPPT (I));
      end loop;
      Reset_Range (F.Win_PV);
      Reset_Range (F.Win_AC);
      Reset_Range (F.Win_V);
      Reset_Range (F.Win_F);
   end Reset;

   procedure Reset (F : in out KSEM_PT1) is
   begin
      F.Initialized := False;
      F.Last_M      := 0;
      F.Total_Power_W.Reset;
      F.Voltage_LN_V.Reset;
      F.Voltage_LL_V.Reset;
      F.Total_Current_A.Reset;
      F.Frequency_Hz.Reset;
      F.Total_VA.Reset;
      F.Total_VAR.Reset;
      F.Total_PF.Reset;
      Reset_Phase (F.L1);
      Reset_Phase (F.L2);
      Reset_Phase (F.L3);
      Reset_Range (F.Win_Grid);
      Reset_Range (F.Win_V);
      Reset_Range (F.Win_F);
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
      Filtered := Raw;
      Filtered.Has_Raw_Extrema := False;

      if not Raw.Valid then
         F.Last_M      := Now_M;
         F.Initialized := False;
         return;
      end if;

      --  Track raw pre-PT1 window extrema for permanent rollups
      Observe_Range (F.Win_PV, Float'Max (0.0, (if Raw.DC_Power_W'Valid then Raw.DC_Power_W else 0.0)));
      Observe_Range (F.Win_AC, Float'Max (0.0, (if Raw.AC_Power_W'Valid then Raw.AC_Power_W else 0.0)));
      if Raw.Has_Grid_Metrics then
         Observe_Voltages (F.Win_V, Raw.AC_Voltage_L1_V, Raw.AC_Voltage_L2_V, Raw.AC_Voltage_L3_V);
         Observe_Freq (F.Win_F, Raw.AC_Frequency_Hz);
      end if;

      if Tau_Ms = 0 or else not F.Initialized then
         Alpha         := 1.0;
         F.Initialized := True;
      else
         Alpha := Compute_Alpha (Now_M - F.Last_M, Tau_Ms);
      end if;
      F.Last_M := Now_M;

      --  PT1-filtered analog instantaneous quantities
      F.AC_Power_W.Step (Raw.AC_Power_W, Alpha, Filtered.AC_Power_W);
      if Raw.Has_Grid_Metrics then
         F.AC_Voltage_L1_V.Step (Raw.AC_Voltage_L1_V, Alpha, Filtered.AC_Voltage_L1_V);
         F.AC_Voltage_L2_V.Step (Raw.AC_Voltage_L2_V, Alpha, Filtered.AC_Voltage_L2_V);
         F.AC_Voltage_L3_V.Step (Raw.AC_Voltage_L3_V, Alpha, Filtered.AC_Voltage_L3_V);
         F.AC_Frequency_Hz.Step (Raw.AC_Frequency_Hz, Alpha, Filtered.AC_Frequency_Hz);
      else
         F.AC_Voltage_L1_V.Reset;
         F.AC_Voltage_L2_V.Reset;
         F.AC_Voltage_L3_V.Reset;
         F.AC_Frequency_Hz.Reset;
      end if;
      F.AC_Current_A.Step (Raw.AC_Current_A, Alpha, Filtered.AC_Current_A);
      F.AC_Current_L1_A.Step (Raw.AC_Current_L1_A, Alpha, Filtered.AC_Current_L1_A);
      F.AC_Current_L2_A.Step (Raw.AC_Current_L2_A, Alpha, Filtered.AC_Current_L2_A);
      F.AC_Current_L3_A.Step (Raw.AC_Current_L3_A, Alpha, Filtered.AC_Current_L3_A);
      F.AC_VA.Step (Raw.AC_VA, Alpha, Filtered.AC_VA);
      F.AC_VAR.Step (Raw.AC_VAR, Alpha, Filtered.AC_VAR);
      F.AC_PF.Step (Raw.AC_PF, Alpha, Filtered.AC_PF);
      F.DC_Power_W.Step (Raw.DC_Power_W, Alpha, Filtered.DC_Power_W);
      F.DC_Voltage_V.Step (Raw.DC_Voltage_V, Alpha, Filtered.DC_Voltage_V);
      F.DC_Current_A.Step (Raw.DC_Current_A, Alpha, Filtered.DC_Current_A);
      F.Cabinet_Temp_C.Step (Raw.Cabinet_Temp_C, Alpha, Filtered.Cabinet_Temp_C);
      F.Heatsink_Temp_C.Step (Raw.Heatsink_Temp_C, Alpha, Filtered.Heatsink_Temp_C);

      if Raw.Has_Storage then
         F.Bat_SOC_Pct.Step (Raw.Bat_SOC_Pct, Alpha, Filtered.Bat_SOC_Pct);
         F.Bat_Power_W.Step (Raw.Bat_Power_W, Alpha, Filtered.Bat_Power_W);
         F.Bat_Voltage_V.Step (Raw.Bat_Voltage_V, Alpha, Filtered.Bat_Voltage_V);
         F.Bat_Current_A.Step (Raw.Bat_Current_A, Alpha, Filtered.Bat_Current_A);
         F.Bat_SOH_Pct.Step (Raw.Bat_SOH_Pct, Alpha, Filtered.Bat_SOH_Pct);
         F.Bat_Cell_V_Min.Step (Raw.Bat_Cell_V_Min, Alpha, Filtered.Bat_Cell_V_Min);
         F.Bat_Cell_V_Max.Step (Raw.Bat_Cell_V_Max, Alpha, Filtered.Bat_Cell_V_Max);
         F.Bat_Cell_V_Avg.Step (Raw.Bat_Cell_V_Avg, Alpha, Filtered.Bat_Cell_V_Avg);
      else
         F.Bat_SOC_Pct.Reset;
         F.Bat_Power_W.Reset;
         F.Bat_Voltage_V.Reset;
         F.Bat_Current_A.Reset;
         F.Bat_SOH_Pct.Reset;
         F.Bat_Cell_V_Min.Reset;
         F.Bat_Cell_V_Max.Reset;
         F.Bat_Cell_V_Avg.Reset;
      end if;

      for I in F.MPPT'Range loop
         Step_MPPT (F.MPPT (I), Raw.MPPT_Strings (I), Alpha, Filtered.MPPT_Strings (I));
      end loop;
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
      Filtered := Raw;
      Filtered.Has_Raw_Extrema := False;

      if not Raw.Valid then
         F.Last_M      := Now_M;
         F.Initialized := False;
         return;
      end if;

      --  Track raw pre-PT1 window extrema for permanent rollups
      Observe_Range (F.Win_Grid, (if Raw.Total_Power_W'Valid then Raw.Total_Power_W else 0.0));
      Observe_Voltages (F.Win_V, Raw.L1.Voltage_V, Raw.L2.Voltage_V, Raw.L3.Voltage_V);
      Observe_Freq (F.Win_F, Raw.Frequency_Hz);

      if Tau_Ms = 0 or else not F.Initialized then
         Alpha         := 1.0;
         F.Initialized := True;
      else
         Alpha := Compute_Alpha (Now_M - F.Last_M, Tau_Ms);
      end if;
      F.Last_M := Now_M;

      --  PT1-filtered analog instantaneous quantities
      F.Total_Power_W.Step (Raw.Total_Power_W, Alpha, Filtered.Total_Power_W);
      F.Voltage_LN_V.Step (Raw.Voltage_LN_V, Alpha, Filtered.Voltage_LN_V);
      F.Voltage_LL_V.Step (Raw.Voltage_LL_V, Alpha, Filtered.Voltage_LL_V);
      F.Total_Current_A.Step (Raw.Total_Current_A, Alpha, Filtered.Total_Current_A);
      F.Frequency_Hz.Step (Raw.Frequency_Hz, Alpha, Filtered.Frequency_Hz);
      F.Total_VA.Step (Raw.Total_VA, Alpha, Filtered.Total_VA);
      F.Total_VAR.Step (Raw.Total_VAR, Alpha, Filtered.Total_VAR);
      F.Total_PF.Step (Raw.Total_PF, Alpha, Filtered.Total_PF);
      Step_Phase (F.L1, Raw.L1, Alpha, Filtered.L1);
      Step_Phase (F.L2, Raw.L2, Alpha, Filtered.L2);
      Step_Phase (F.L3, Raw.L3, Alpha, Filtered.L3);
   end Update;

   -----------------------------
   -- Attach_And_Reset_Window --
   -----------------------------

   procedure Attach_And_Reset_Window
     (F      : in out Inverter_PT1;
      Sample : in out Inverter_Sample)
   is
   begin
      if F.Win_PV.Has_Value then
         Sample.Has_Raw_Extrema := True;
         Sample.Raw_Peak_PV_W   := F.Win_PV.Max_Val;
         Sample.Raw_Peak_AC_W   := F.Win_AC.Max_Val;
         if F.Win_V.Has_Value then
            Sample.Raw_V_Min_V := F.Win_V.Min_Val;
            Sample.Raw_V_Max_V := F.Win_V.Max_Val;
         else
            Sample.Raw_V_Min_V := 0.0;
            Sample.Raw_V_Max_V := 0.0;
         end if;
         if F.Win_F.Has_Value then
            Sample.Raw_F_Min_Hz := F.Win_F.Min_Val;
            Sample.Raw_F_Max_Hz := F.Win_F.Max_Val;
         else
            Sample.Raw_F_Min_Hz := 0.0;
            Sample.Raw_F_Max_Hz := 0.0;
         end if;
      else
         Sample.Has_Raw_Extrema := False;
      end if;
      Reset_Range (F.Win_PV);
      Reset_Range (F.Win_AC);
      Reset_Range (F.Win_V);
      Reset_Range (F.Win_F);
   end Attach_And_Reset_Window;

   procedure Attach_And_Reset_Window
     (F      : in out KSEM_PT1;
      Sample : in out KSEM_Sample)
   is
   begin
      if F.Win_Grid.Has_Value then
         Sample.Has_Raw_Extrema := True;
         Sample.Raw_Max_Grid_W  := F.Win_Grid.Max_Val;
         Sample.Raw_Min_Grid_W  := F.Win_Grid.Min_Val;
         if F.Win_V.Has_Value then
            Sample.Raw_V_Min_V := F.Win_V.Min_Val;
            Sample.Raw_V_Max_V := F.Win_V.Max_Val;
         else
            Sample.Raw_V_Min_V := 0.0;
            Sample.Raw_V_Max_V := 0.0;
         end if;
         if F.Win_F.Has_Value then
            Sample.Raw_F_Min_Hz := F.Win_F.Min_Val;
            Sample.Raw_F_Max_Hz := F.Win_F.Max_Val;
         else
            Sample.Raw_F_Min_Hz := 0.0;
            Sample.Raw_F_Max_Hz := 0.0;
         end if;
      else
         Sample.Has_Raw_Extrema := False;
      end if;
      Reset_Range (F.Win_Grid);
      Reset_Range (F.Win_V);
      Reset_Range (F.Win_F);
   end Attach_And_Reset_Window;

end Monitor.Filter;
