--  Monitor.Simulator - Implementation using AdaModbus TCP Slave
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Ada.Exceptions;
with Ada.Numerics;
with Ada.Numerics.Elementary_Functions; use Ada.Numerics.Elementary_Functions;
with Ada.Text_IO;
with Interfaces;                        use Interfaces;

with Ada_Modbus;
with Ada_Modbus.Protocol.TCP;
with Ada_Modbus.Slave;
with Ada_Modbus.Transport.TCP;
with Ada_Modbus.Energy.SunSpec;

package body Monitor.Simulator is

   use Ada_Modbus;
   use Ada_Modbus.Transport.TCP;
   use Ada_Modbus.Energy.SunSpec;

   Base_Addr : constant := 40_000;
   Reg_Size  : constant := 400;

   function To_Reg_I16 (V : Integer) return Register_Value is
      Clamped : constant Integer := Integer'Max (-32767, Integer'Min (32767, V));
   begin
      if Clamped < 0 then
         return Register_Value (Unsigned_16 (65536 + Clamped));
      end if;
      return Register_Value (Clamped);
   end To_Reg_I16;

   function To_Reg_U16 (V : Integer) return Register_Value is
     (Register_Value (Integer'Max (0, Integer'Min (65534, V))));

   procedure Write_String
     (Regs  : in out Register_Array;
      Start : Natural;
      Words : Natural;
      Text  : String)
   is
      Idx : Natural := Text'First;
   begin
      for W in 0 .. Words - 1 loop
         declare
            Hi, Lo : Unsigned_16 := 0;
         begin
            if Idx <= Text'Last then
               Hi := Character'Pos (Text (Idx));
               Idx := Idx + 1;
            end if;
            if Idx <= Text'Last then
               Lo := Character'Pos (Text (Idx));
               Idx := Idx + 1;
            end if;
            Regs (Start + W) := Register_Value (Hi * 256 + Lo);
         end;
      end loop;
   end Write_String;

   procedure Write_U32
     (Regs  : in out Register_Array;
      Start : Natural;
      Val   : Unsigned_32)
   is
   begin
      Regs (Start)     := Register_Value (Shift_Right (Val, 16) and 16#FFFF#);
      Regs (Start + 1) := Register_Value (Val and 16#FFFF#);
   end Write_U32;

   Warmup_S      : constant Float    := 15.0;
   Slot_Period_S : constant Float    := 30.0;
   Num_Scenarios : constant Positive := 7;

   function Bell_Envelope (Local_T, Duration_S : Float) return Float is
   begin
      if Local_T <= 0.0 or else Local_T >= Duration_S then
         return 0.0;
      end if;
      return 0.5 * (1.0 - Cos (2.0 * Ada.Numerics.Pi * (Local_T / Duration_S)));
   end Bell_Envelope;

   --------------------------------
   -- Evaluate_Event_Disturbance --
   --------------------------------

   function Evaluate_Event_Disturbance (T : Float) return Event_Disturbance is
      Res : Event_Disturbance;
   begin
      if T < Warmup_S then
         return Res;
      end if;

      declare
         Elapsed  : constant Float    := T - Warmup_S;
         Slot_Idx : constant Natural  := Natural (Float'Floor (Elapsed / Slot_Period_S));
         Scen     : constant Positive := (Slot_Idx mod Num_Scenarios) + 1;
         Local_T  : constant Float    := Elapsed - Float (Slot_Idx) * Slot_Period_S;
         Env      : Float;
      begin
         case Scen is
            when 1 =>
               --  L1 over-voltage (warning, avoids unbalance/L2/L3 thresholds)
               Env := Bell_Envelope (Local_T, 6.0);
               if Env > 0.0 then
                  Res.Scenario := Scen;
                  Res.DV_L1    := 27.0 * Env;
                  Res.DV_L2    := 21.5 * Env;
                  Res.DV_L3    := 20.5 * Env;
               end if;

            when 2 =>
               --  L2 under-voltage + voltage unbalance (escalates unbalance to critical)
               Env := Bell_Envelope (Local_T, 6.0);
               if Env > 0.0 then
                  Res.Scenario := Scen;
                  Res.DV_L1    := -3.0 * Env;
                  Res.DV_L2    := -31.0 * Env;
                  Res.DV_L3    := -2.0 * Env;
               end if;

            when 3 =>
               --  Under-frequency excursion (~49.68 Hz)
               Env := Bell_Envelope (Local_T, 6.0);
               if Env > 0.0 then
                  Res.Scenario := Scen;
                  Res.DFreq_Hz := -0.32 * Env;
               end if;

            when 4 =>
               --  Over-frequency excursion (~50.34 Hz)
               Env := Bell_Envelope (Local_T, 6.0);
               if Env > 0.0 then
                  Res.Scenario := Scen;
                  Res.DFreq_Hz := 0.34 * Env;
               end if;

            when 5 =>
               --  Inverter heatsink over-temperature (crosses 70 C warning & 80 C critical)
               Env := Bell_Envelope (Local_T, 7.0);
               if Env > 0.0 then
                  Res.Scenario    := Scen;
                  Res.DTemp_Cab_C := 16.0 * Env;
                  Res.DTemp_HS_C  := 34.5 * Env;
               end if;

            when 6 =>
               --  Discrete inverter fault (Op_State = 7)
               if Local_T >= 0.0 and then Local_T < 4.0 then
                  Res.Scenario       := Scen;
                  Res.Inverter_Fault := True;
               end if;

            when 7 =>
               --  Discrete battery alarm (Model 802 Evt1 /= 0)
               if Local_T >= 0.0 and then Local_T < 4.0 then
                  Res.Scenario      := Scen;
                  Res.Battery_Alarm := True;
               end if;

            when others =>
               null;
         end case;
      end;

      return Res;
   end Evaluate_Event_Disturbance;

   --  Protected register banks
   protected Inv_Bank is
      procedure Init;
      procedure Update (T : Float; Yield_Wh : Float);
      procedure Read (Start : Natural; Count : Natural; Values : out Register_Array; St : out Status);
   private
      Regs : Register_Array (0 .. Reg_Size - 1) := [others => 0];
   end Inv_Bank;

   protected KSEM_Bank is
      procedure Init;
      procedure Update
        (T      : Float;
         Grid_W : Float;
         Imp_Wh : Float;
         Exp_Wh : Float);
      procedure Read (Start : Natural; Count : Natural; Values : out Register_Array; St : out Status);
   private
      Regs : Register_Array (0 .. Reg_Size - 1) := [others => 0];
   end KSEM_Bank;

   protected body Inv_Bank is

      procedure Init is
      begin
         Regs := [others => 0];
         --  SunS marker
         Regs (0) := SunS_ID_High;
         Regs (1) := SunS_ID_Low;

         --  Model 1: Common (at index 2, len 66 -> ends at 69)
         Regs (2) := 1;
         Regs (3) := 66;
         Write_String (Regs, 4,  16, "KOSTAL");
         Write_String (Regs, 20, 16, "PLENTICORE plus 10");
         Write_String (Regs, 36, 8,  "G2-SIM");
         Write_String (Regs, 44, 8,  "02.07.01245");
         Write_String (Regs, 52, 16, "SIM90418273645");
         Regs (68) := 71;

         --  Model 103: 3P Inverter (at index 70, len 50 -> ends at 121)
         Regs (70) := 103;
         Regs (71) := 50;

         --  Model 124: Basic Storage (at index 122, len 24 -> ends at 147)
         Regs (122) := 124;
         Regs (123) := 24;

         --  Model 160: MPPT 3 strings (at index 148, len 68 -> ends at 217)
         Regs (148) := 160;
         Regs (149) := 68;
         Regs (150) := To_Reg_I16 (-2);  --  DCA_SF
         Regs (151) := To_Reg_I16 (-1);  --  DCV_SF
         Regs (152) := To_Reg_I16 (0);   --  DCW_SF
         Regs (153) := To_Reg_I16 (0);   --  DCWH_SF
         Regs (156) := 3;                --  N = 3 strings

         --  Model 802: Battery Base (at index 218, len 62 -> ends at 281)
         Regs (218) := 802;
         Regs (219) := 62;

         --  End Marker (at index 282)
         Regs (282) := End_Model_ID;
         Regs (283) := 0;
      end Init;

      procedure Update (T : Float; Yield_Wh : Float) is
         Dist   : constant Event_Disturbance := Evaluate_Event_Disturbance (T);
         Cloud  : constant Float := 0.85 + 0.15 * Sin (T * 0.11);
         S1_W   : constant Float := Float'Max (0.0, (2450.0 + 350.0 * Sin (T * 0.23)) * Cloud);
         S2_W   : constant Float := Float'Max (0.0, (1980.0 + 280.0 * Cos (T * 0.19)) * Cloud);
         S3_W   : constant Float := Float'Max (0.0, (820.0 + 160.0 * Sin (T * 0.37)) * Cloud);
         S1_V   : constant Float := 548.0 + 12.0 * Sin (T * 0.07);
         S2_V   : constant Float := 492.0 + 9.0 * Cos (T * 0.09);
         S3_V   : constant Float := 386.0 + 7.0 * Sin (T * 0.13);
         DC_W   : constant Float := S1_W + S2_W + S3_W;
         DC_V   : constant Float := (S1_V + S2_V + S3_V) / 3.0;
         DC_I   : constant Float := (if DC_V > 1.0 then DC_W / DC_V else 0.0);
         Bat_W  : constant Float := 1100.0 * Sin (T * 0.06);  --  + charge, - discharge
         AC_W   : constant Float :=
           (if Dist.Inverter_Fault then 0.0 else Float'Max (0.0, (DC_W - Bat_W) * 0.968));
         Freq   : constant Float := 50.0 + 0.03 * Sin (T * 0.41) + Dist.DFreq_Hz;
         V_L1   : constant Float := Float'Max (50.0, 230.4 + 0.8 * Sin (T * 0.29) + Dist.DV_L1);
         V_L2   : constant Float := Float'Max (50.0, 229.8 + 0.7 * Cos (T * 0.31) + Dist.DV_L2);
         V_L3   : constant Float := Float'Max (50.0, 230.1 + 0.9 * Sin (T * 0.27) + Dist.DV_L3);
         I_Tot  : constant Float := AC_W / 230.1;
         SOC    : constant Float := 62.5 + 14.0 * Sin (T * 0.015);
         Bat_V  : constant Float := 384.0 + (SOC - 50.0) * 0.45;
         Bat_I  : constant Float := Bat_W / Bat_V;
         Cell_A : constant Float := 3.285 + (SOC - 50.0) * 0.002;
         Temp_C : constant Float := 38.5 + DC_W / 1800.0;
         VA     : constant Float := AC_W * 1.01;
         VAR    : constant Float := AC_W * 0.08 * Sin (T * 0.17);
         B      : constant Natural := 70;
      begin
         --  Model 103 data (starts at B + 2 = 72)
         Regs (B + 2)  := To_Reg_U16 (Integer (I_Tot * 100.0));
         Regs (B + 3)  := To_Reg_U16 (Integer (I_Tot * 33.4));
         Regs (B + 4)  := To_Reg_U16 (Integer (I_Tot * 33.3));
         Regs (B + 5)  := To_Reg_U16 (Integer (I_Tot * 33.3));
         Regs (B + 6)  := To_Reg_I16 (-2);  --  I_SF
         Regs (B + 7)  := To_Reg_U16 (Integer (V_L1 * 17.32));
         Regs (B + 8)  := To_Reg_U16 (Integer (V_L2 * 17.32));
         Regs (B + 9)  := To_Reg_U16 (Integer (V_L3 * 17.32));
         Regs (B + 10) := To_Reg_U16 (Integer (V_L1 * 10.0));
         Regs (B + 11) := To_Reg_U16 (Integer (V_L2 * 10.0));
         Regs (B + 12) := To_Reg_U16 (Integer (V_L3 * 10.0));
         Regs (B + 13) := To_Reg_I16 (-1);  --  V_SF
         Regs (B + 14) := To_Reg_I16 (Integer (AC_W));
         Regs (B + 15) := To_Reg_I16 (0);   --  W_SF
         Regs (B + 16) := To_Reg_U16 (Integer (Freq * 100.0));
         Regs (B + 17) := To_Reg_I16 (-2);  --  Hz_SF
         Regs (B + 18) := To_Reg_I16 (Integer (VA));
         Regs (B + 19) := To_Reg_I16 (0);
         Regs (B + 20) := To_Reg_I16 (Integer (VAR));
         Regs (B + 21) := To_Reg_I16 (0);
         Regs (B + 22) := To_Reg_I16 (992);
         Regs (B + 23) := To_Reg_I16 (-3);
         Write_U32 (Regs, B + 24, Unsigned_32 (Integer (Yield_Wh)));
         Regs (B + 26) := To_Reg_I16 (0);
         Regs (B + 27) := To_Reg_U16 (Integer (DC_I * 100.0));
         Regs (B + 28) := To_Reg_I16 (-2);
         Regs (B + 29) := To_Reg_U16 (Integer (DC_V * 10.0));
         Regs (B + 30) := To_Reg_I16 (-1);
         Regs (B + 31) := To_Reg_I16 (Integer (DC_W));
         Regs (B + 32) := To_Reg_I16 (0);
         Regs (B + 33) := To_Reg_I16 (Integer ((Temp_C + Dist.DTemp_Cab_C) * 10.0));
         Regs (B + 34) := To_Reg_I16 (Integer ((Temp_C + 6.4 + Dist.DTemp_HS_C) * 10.0));
         Regs (B + 35) := Not_Implemented_Int16;
         Regs (B + 36) := Not_Implemented_Int16;
         Regs (B + 37) := To_Reg_I16 (-1);
         Regs (B + 38) := (if Dist.Inverter_Fault then 7 else 4);  --  Fault / Running (MPPT)
         Write_U32 (Regs, B + 40, (if Dist.Inverter_Fault then 16#0000_0010# else 0));

         --  Model 124 (starts at 122)
         Regs (122 + 2)  := To_Reg_U16 (6000);
         Regs (122 + 7)  := To_Reg_U16 (100);
         Regs (122 + 8)  := To_Reg_U16 (Integer (SOC * 10.0));
         Regs (122 + 9)  := To_Reg_U16 (220);
         Regs (122 + 10) := To_Reg_U16 (Integer (Bat_V * 10.0));
         Regs (122 + 11) := (if Bat_W > 20.0 then 3 elsif Bat_W < -20.0 then 2 else 5);
         Regs (122 + 18) := To_Reg_I16 (0);
         Regs (122 + 21) := To_Reg_I16 (-1);
         Regs (122 + 22) := To_Reg_I16 (-1);
         Regs (122 + 23) := To_Reg_I16 (-1);
         Regs (122 + 24) := To_Reg_I16 (-1);
         Regs (122 + 25) := To_Reg_I16 (-1);

         --  Model 160 MPPT modules (at 148 + 10 = 158, 20 regs each)
         declare
            Powers   : constant array (1 .. 3) of Float := [S1_W, S2_W, S3_W];
            Voltages : constant array (1 .. 3) of Float := [S1_V, S2_V, S3_V];
         begin
            for M in 1 .. 3 loop
               declare
                  Off : constant Natural := 158 + (M - 1) * 20;
                  Cur : constant Float := Powers (M) / Voltages (M);
               begin
                  Regs (Off)      := Register_Value (M);
                  Regs (Off + 9)  := To_Reg_U16 (Integer (Cur * 100.0));
                  Regs (Off + 10) := To_Reg_U16 (Integer (Voltages (M) * 10.0));
                  Regs (Off + 11) := To_Reg_U16 (Integer (Powers (M)));
                  Regs (Off + 17) := 4;  --  MPPT_Running
               end;
            end loop;
         end;

         --  Model 802 Battery Extended (at 218)
         Regs (218 + 2)  := 26;     --  AHRtg
         Regs (218 + 3)  := 1024;   --  WHRtg * 10 = 10.24 kWh
         Regs (218 + 4)  := 6000;
         Regs (218 + 5)  := 6000;
         Regs (218 + 11) := To_Reg_U16 (Integer (SOC * 10.0));
         Regs (218 + 12) := To_Reg_U16 (Integer ((100.0 - SOC) * 10.0));
         Regs (218 + 13) := 985;    --  98.5% SOH
         Write_U32 (Regs, 218 + 14, 314);
         Regs (218 + 16) := (if Bat_W > 20.0 then 4 elsif Bat_W < -20.0 then 3 else 6);
         Regs (218 + 21) := 4;      --  Li-Ion
         Regs (218 + 22) := (if Bat_W > 20.0 then 7 elsif Bat_W < -20.0 then 8 else 4);
         Write_U32 (Regs, 218 + 26, (if Dist.Battery_Alarm then 16#0000_0008# else 0));
         Regs (218 + 34) := To_Reg_U16 (Integer (Bat_V * 10.0));
         Regs (218 + 37) := To_Reg_U16 (Integer ((Cell_A + 0.012) * 1000.0));
         Regs (218 + 40) := To_Reg_U16 (Integer ((Cell_A - 0.009) * 1000.0));
         Regs (218 + 43) := To_Reg_U16 (Integer (Cell_A * 1000.0));
         --  SunSpec Model 802 polarity: negative = charging, positive = discharging
         Regs (218 + 44) := To_Reg_I16 (Integer (-Bat_I * 100.0));
         Regs (218 + 47) := To_Reg_I16 (Integer (-Bat_W));
         --  Scale factors
         Regs (218 + 52) := To_Reg_I16 (0);
         Regs (218 + 53) := To_Reg_I16 (1);
         Regs (218 + 54) := To_Reg_I16 (0);
         Regs (218 + 55) := To_Reg_I16 (-1);
         Regs (218 + 56) := To_Reg_I16 (-1);
         Regs (218 + 57) := To_Reg_I16 (-1);
         Regs (218 + 58) := To_Reg_I16 (-1);
         Regs (218 + 59) := To_Reg_I16 (-1);
         Regs (218 + 60) := To_Reg_I16 (-3);
         Regs (218 + 61) := To_Reg_I16 (-2);
         Regs (218 + 62) := To_Reg_I16 (-2);
         Regs (218 + 63) := To_Reg_I16 (0);
      end Update;

      procedure Read
        (Start  : Natural;
         Count  : Natural;
         Values : out Register_Array;
         St     : out Status)
      is
      begin
         Values := [others => 0];
         if Start < Base_Addr or else (Start - Base_Addr) + Count > Reg_Size then
            St := Exception_Illegal_Address;
            return;
         end if;
         for I in 0 .. Count - 1 loop
            Values (Values'First + I) := Regs (Start - Base_Addr + I);
         end loop;
         St := Success;
      end Read;

   end Inv_Bank;

   protected body KSEM_Bank is

      procedure Init is
      begin
         Regs := [others => 0];
         Regs (0) := SunS_ID_High;
         Regs (1) := SunS_ID_Low;

         --  Model 1: Common
         Regs (2) := 1;
         Regs (3) := 66;
         Write_String (Regs, 4,  16, "KOSTAL");
         Write_String (Regs, 20, 16, "KSEM G2");
         Write_String (Regs, 36, 8,  "SIM");
         Write_String (Regs, 44, 8,  "2.6.0");
         Write_String (Regs, 52, 16, "KSEM-SIM-9901");
         Regs (68) := 1;

         --  Model 203: Three Phase Wye Meter (at index 70, len 105)
         Regs (70) := 203;
         Regs (71) := 105;

         --  End marker
         Regs (177) := End_Model_ID;
         Regs (178) := 0;
      end Init;

      procedure Update
        (T      : Float;
         Grid_W : Float;
         Imp_Wh : Float;
         Exp_Wh : Float)
      is
         B    : constant Natural := 70;
         Dist : constant Event_Disturbance := Evaluate_Event_Disturbance (T);
         V1   : constant Float := Float'Max (50.0, 230.2 + 0.9 * Sin (T * 0.33) + Dist.DV_L1);
         V2   : constant Float := Float'Max (50.0, 229.6 + 0.8 * Cos (T * 0.29) + Dist.DV_L2);
         V3   : constant Float := Float'Max (50.0, 230.5 + Sin (T * 0.31) + Dist.DV_L3);
         Vln  : constant Float := (V1 + V2 + V3) / 3.0;
         V12  : constant Float := Sqrt (V1 * V1 + V2 * V2 + V1 * V2);
         V23  : constant Float := Sqrt (V2 * V2 + V3 * V3 + V2 * V3);
         V31  : constant Float := Sqrt (V3 * V3 + V1 * V1 + V3 * V1);
         Vll  : constant Float := (V12 + V23 + V31) / 3.0;
         Freq : constant Float :=
           50.0 + 0.035 * Sin (T * 0.43) + 0.01 * Cos (T * 1.1) + Dist.DFreq_Hz;
         P1   : constant Float := Grid_W * 0.39 + 140.0 * Sin (T * 0.51);
         P2   : constant Float := Grid_W * 0.31 - 90.0 * Cos (T * 0.47);
         P3   : constant Float := Grid_W - P1 - P2;
         I1   : constant Float := P1 / V1;
         I2   : constant Float := P2 / V2;
         I3   : constant Float := P3 / V3;
         Itot : constant Float := I1 + I2 + I3;
         VA   : constant Float := Grid_W * 1.02;
         VAR  : constant Float := 115.0 * Sin (T * 0.21);
      begin
         --  Currents (SF = -2)
         Regs (B + 2) := To_Reg_I16 (Integer (Itot * 100.0));
         Regs (B + 3) := To_Reg_I16 (Integer (I1 * 100.0));
         Regs (B + 4) := To_Reg_I16 (Integer (I2 * 100.0));
         Regs (B + 5) := To_Reg_I16 (Integer (I3 * 100.0));
         Regs (B + 6) := To_Reg_I16 (-2);

         --  Voltages (SF = -1)
         Regs (B + 7)  := To_Reg_I16 (Integer (Vln * 10.0));
         Regs (B + 8)  := To_Reg_I16 (Integer (V1 * 10.0));
         Regs (B + 9)  := To_Reg_I16 (Integer (V2 * 10.0));
         Regs (B + 10) := To_Reg_I16 (Integer (V3 * 10.0));
         Regs (B + 11) := To_Reg_I16 (Integer (Vll * 10.0));
         Regs (B + 12) := To_Reg_I16 (Integer (V12 * 10.0));
         Regs (B + 13) := To_Reg_I16 (Integer (V23 * 10.0));
         Regs (B + 14) := To_Reg_I16 (Integer (V31 * 10.0));
         Regs (B + 15) := To_Reg_I16 (-1);

         --  Frequency (SF = -2)
         Regs (B + 16) := To_Reg_I16 (Integer (Freq * 100.0));
         Regs (B + 17) := To_Reg_I16 (-2);

         --  Active Power (SF = 0)
         Regs (B + 18) := To_Reg_I16 (Integer (Grid_W));
         Regs (B + 19) := To_Reg_I16 (Integer (P1));
         Regs (B + 20) := To_Reg_I16 (Integer (P2));
         Regs (B + 21) := To_Reg_I16 (Integer (P3));
         Regs (B + 22) := To_Reg_I16 (0);

         --  Apparent Power (SF = 0)
         Regs (B + 23) := To_Reg_I16 (Integer (VA));
         Regs (B + 24) := To_Reg_I16 (Integer (P1 * 1.02));
         Regs (B + 25) := To_Reg_I16 (Integer (P2 * 1.02));
         Regs (B + 26) := To_Reg_I16 (Integer (P3 * 1.02));
         Regs (B + 27) := To_Reg_I16 (0);

         --  Reactive Power (SF = 0)
         Regs (B + 28) := To_Reg_I16 (Integer (VAR));
         Regs (B + 29) := To_Reg_I16 (Integer (VAR * 0.4));
         Regs (B + 30) := To_Reg_I16 (Integer (VAR * 0.3));
         Regs (B + 31) := To_Reg_I16 (Integer (VAR * 0.3));
         Regs (B + 32) := To_Reg_I16 (0);

         --  Power Factor (SF = -3)
         Regs (B + 33) := To_Reg_I16 (982);
         Regs (B + 34) := To_Reg_I16 (985);
         Regs (B + 35) := To_Reg_I16 (978);
         Regs (B + 36) := To_Reg_I16 (983);
         Regs (B + 37) := To_Reg_I16 (-3);

         --  Energy Exported / Imported (Wh, SF = 0)
         Write_U32 (Regs, B + 38, Unsigned_32 (Integer (Exp_Wh)));
         Write_U32 (Regs, B + 40, Unsigned_32 (Integer (Exp_Wh * 0.34)));
         Write_U32 (Regs, B + 42, Unsigned_32 (Integer (Exp_Wh * 0.33)));
         Write_U32 (Regs, B + 44, Unsigned_32 (Integer (Exp_Wh * 0.33)));
         Write_U32 (Regs, B + 46, Unsigned_32 (Integer (Imp_Wh)));
         Write_U32 (Regs, B + 48, Unsigned_32 (Integer (Imp_Wh * 0.34)));
         Write_U32 (Regs, B + 50, Unsigned_32 (Integer (Imp_Wh * 0.33)));
         Write_U32 (Regs, B + 52, Unsigned_32 (Integer (Imp_Wh * 0.33)));
         Regs (B + 54) := To_Reg_I16 (0);
         Write_U32
           (Regs, B + 105,
            (if Dist.Scenario = 1 then 16#0000_0040#
             elsif Dist.Scenario = 2 then 16#0000_0008#
             else 0));
      end Update;

      procedure Read
        (Start  : Natural;
         Count  : Natural;
         Values : out Register_Array;
         St     : out Status)
      is
      begin
         Values := [others => 0];
         if Start < Base_Addr or else (Start - Base_Addr) + Count > Reg_Size then
            St := Exception_Illegal_Address;
            return;
         end if;
         for I in 0 .. Count - 1 loop
            Values (Values'First + I) := Regs (Start - Base_Addr + I);
         end loop;
         St := Success;
      end Read;

   end KSEM_Bank;

   function Inv_Read_CB
     (Start_Address : Register_Address;
      Quantity      : Register_Count;
      Values        : out Register_Array) return Status
   is
      St : Status;
   begin
      Inv_Bank.Read (Natural (Start_Address), Natural (Quantity), Values, St);
      return St;
   end Inv_Read_CB;

   function KSEM_Read_CB
     (Start_Address : Register_Address;
      Quantity      : Register_Count;
      Values        : out Register_Array) return Status
   is
      St : Status;
   begin
      KSEM_Bank.Read (Natural (Start_Address), Natural (Quantity), Values, St);
      return St;
   end KSEM_Read_CB;

   protected Control is
      procedure Set_Running (V : Boolean);
      function Is_Running return Boolean;
      procedure Set_Ports (Inv_P, KSEM_P : Natural);
      function Get_Inv_Port return Natural;
      function Get_KSEM_Port return Natural;
   private
      Running   : Boolean := False;
      Inv_Port  : Natural := 0;
      KSEM_Port : Natural := 0;
   end Control;

   protected body Control is
      procedure Set_Running (V : Boolean) is
      begin
         Running := V;
      end Set_Running;

      function Is_Running return Boolean is (Running);

      procedure Set_Ports (Inv_P, KSEM_P : Natural) is
      begin
         Inv_Port  := Inv_P;
         KSEM_Port := KSEM_P;
      end Set_Ports;

      function Get_Inv_Port return Natural is (Inv_Port);
      function Get_KSEM_Port return Natural is (KSEM_Port);
   end Control;

   procedure Wake_Listener (Port : Natural) is
      Dummy : TCP_Connection;
      St    : Status;
   begin
      if Port = 0 then
         return;
      end if;
      Connect (Dummy, "127.0.0.1", Port, 0.5, St);
      if St = Success then
         Disconnect (Dummy);
      end if;
   exception
      when E : others =>
         Ada.Text_IO.Put_Line
           (Ada.Text_IO.Standard_Error,
            "[sim] wake listener error: " & Ada.Exceptions.Exception_Message (E));
   end Wake_Listener;

   task type Physics_Task is
      entry Start;
      entry Stop;
   end Physics_Task;

   task body Physics_Task is
      T        : Float := 0.0;
      Yield_Wh : Float := 4_821_500.0;
      Imp_Wh   : Float := 2_194_300.0;
      Exp_Wh   : Float := 3_112_800.0;
   begin
      accept Start;
      loop
         select
            accept Stop;
            exit;
         or
            delay 0.1;
         end select;

         T := T + 0.1;
         declare
            Dist   : constant Event_Disturbance := Evaluate_Event_Disturbance (T);
            Cloud  : constant Float := 0.85 + 0.15 * Sin (T * 0.11);
            DC_W   : constant Float :=
              Float'Max (0.0, (2450.0 + 350.0 * Sin (T * 0.23)
                             + 1980.0 + 280.0 * Cos (T * 0.19)
                             + 820.0 + 160.0 * Sin (T * 0.37)) * Cloud);
            Bat_W  : constant Float := 1100.0 * Sin (T * 0.06);
            AC_W   : constant Float :=
              (if Dist.Inverter_Fault then 0.0 else Float'Max (0.0, (DC_W - Bat_W) * 0.968));
            Pulse  : constant Float := (if Integer (T) mod 20 in 5 .. 8 then 2100.0 else 0.0);
            Home_W : constant Float := 1650.0 + 420.0 * Sin (T * 0.14) + Pulse;
            Grid_W : constant Float := Home_W - AC_W;
         begin
            Yield_Wh := Yield_Wh + (AC_W * 0.1) / 3600.0;
            if Grid_W > 0.0 then
               Imp_Wh := Imp_Wh + (Grid_W * 0.1) / 3600.0;
            else
               Exp_Wh := Exp_Wh + ((-Grid_W) * 0.1) / 3600.0;
            end if;
            Inv_Bank.Update (T, Yield_Wh);
            KSEM_Bank.Update (T, Grid_W, Imp_Wh, Exp_Wh);
         end;
      end loop;
   end Physics_Task;

   task type Modbus_Server_Task is
      entry Start
        (Bind_Port : Natural;
         Slave_Id  : Unit_Id;
         Is_Kostal : Boolean);
      entry Stop;
   end Modbus_Server_Task;

   task body Modbus_Server_Task is
      Server : TCP_Connection;
      Client : TCP_Connection;
      Cfg    : Ada_Modbus.Slave.Slave_Config;
      St     : Status;
      Port   : Natural := 0;
      Unit   : Unit_Id := 1;
      Kostal : Boolean := True;
      Req    : Byte_Array (0 .. Ada_Modbus.Protocol.TCP.Max_ADU_Size - 1);
      Resp   : Byte_Array (0 .. Ada_Modbus.Protocol.TCP.Max_ADU_Size - 1);
      Req_L  : Natural;
      Resp_L : Natural;
      Send_R : Boolean;
      Stopped : Boolean := False;
   begin
      accept Start
        (Bind_Port : Natural;
         Slave_Id  : Unit_Id;
         Is_Kostal : Boolean)
      do
         Port   := Bind_Port;
         Unit   := Slave_Id;
         Kostal := Is_Kostal;
      end Start;

      Cfg.Mode    := Ada_Modbus.Slave.TCP;
      Cfg.Unit_Id := Unit;
      if Kostal then
         Cfg.Callbacks.Read_Holding_Registers := Inv_Read_CB'Access;
      else
         Cfg.Callbacks.Read_Holding_Registers := KSEM_Read_CB'Access;
      end if;

      Listen (Server, "127.0.0.1", Port, St);
      if St = Success then
         while not Stopped and then Control.Is_Running loop
            select
               accept Stop do
                  Stopped := True;
               end Stop;
               exit;
            else
               null;
            end select;

            Accept_Connection (Server, Client, St);
            if St = Success then
               if Stopped or else not Control.Is_Running then
                  Disconnect (Client);
                  exit;
               end if;
               while not Stopped and then Control.Is_Running loop
                  select
                     accept Stop do
                        Stopped := True;
                     end Stop;
                     exit;
                  else
                     null;
                  end select;

                  Receive_Frame (Client, Req, Req_L, 500, St);
                  if St = Success and then Req_L > 0 then
                     Ada_Modbus.Slave.Process_Request
                       (Cfg, Req, Req_L, Resp, Resp_L, Send_R);
                     if Send_R and then Resp_L > 0 then
                        Send_Frame (Client, Resp (0 .. Resp_L - 1), St);
                        exit when St /= Success;
                     end if;
                  elsif St /= Timeout then
                     exit;
                  end if;
               end loop;
               Disconnect (Client);
            end if;
         end loop;

         Close_Server (Server);
      end if;
      if not Stopped then
         accept Stop;
      end if;
   end Modbus_Server_Task;

   type Physics_Access is access Physics_Task;
   type Server_Access is access Modbus_Server_Task;

   Physics_Ptr  : Physics_Access := null;
   Inv_Srv_Ptr  : Server_Access  := null;
   KSEM_Srv_Ptr : Server_Access  := null;

   -----------
   -- Start --
   -----------

   procedure Start
     (Inv_Port  : Natural := 11502;
      Inv_Unit  : Natural := 71;
      KSEM_Port : Natural := 10502;
      KSEM_Unit : Natural := 1)
   is
   begin
      if Control.Is_Running then
         return;
      end if;
      Inv_Bank.Init;
      Inv_Bank.Update (0.0, 4_821_500.0);
      KSEM_Bank.Init;
      KSEM_Bank.Update (0.0, -450.0, 2_194_300.0, 3_112_800.0);
      Control.Set_Ports (Inv_Port, KSEM_Port);
      Control.Set_Running (True);

      Physics_Ptr  := new Physics_Task;
      Inv_Srv_Ptr  := new Modbus_Server_Task;
      KSEM_Srv_Ptr := new Modbus_Server_Task;

      Physics_Ptr.Start;
      Inv_Srv_Ptr.Start (Inv_Port, Unit_Id (Inv_Unit), True);
      KSEM_Srv_Ptr.Start (KSEM_Port, Unit_Id (KSEM_Unit), False);
   end Start;

   ----------
   -- Stop --
   ----------

   procedure Stop is
   begin
      if not Control.Is_Running then
         return;
      end if;
      Control.Set_Running (False);
      Wake_Listener (Control.Get_Inv_Port);
      Wake_Listener (Control.Get_KSEM_Port);
      if Physics_Ptr /= null then
         select
            Physics_Ptr.Stop;
         or
            delay 1.0;
         end select;
      end if;
      if Inv_Srv_Ptr /= null then
         select
            Inv_Srv_Ptr.Stop;
         or
            delay 1.5;
         end select;
      end if;
      if KSEM_Srv_Ptr /= null then
         select
            KSEM_Srv_Ptr.Stop;
         or
            delay 1.5;
         end select;
      end if;
   end Stop;

end Monitor.Simulator;
