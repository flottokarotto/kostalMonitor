--  Monitor.Modbus_Kostal - Implementation using AdaModbus
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Ada.Exceptions;
with Ada.Real_Time;
with Ada.Strings;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Interfaces;            use Interfaces;

with Ada_Modbus.Master;
with Ada_Modbus.Transport.TCP;
with Ada_Modbus.Energy.SunSpec;
with Ada_Modbus.Energy.SunSpec.Common;
with Ada_Modbus.Energy.SunSpec.Inverter;
with Ada_Modbus.Energy.SunSpec.Storage;
with Ada_Modbus.Energy.SunSpec.Battery;
with Ada_Modbus.Scaling;

with Monitor.Events;
with Monitor.Filter;
with Monitor.State;
with Monitor.Time;

package body Monitor.Modbus_Kostal is

   use Ada_Modbus;
   use Ada_Modbus.Transport.TCP;
   use Ada_Modbus.Energy.SunSpec;
   use Ada_Modbus.Energy.SunSpec.Inverter;
   use Ada_Modbus.Energy.SunSpec.Storage;
   use Ada_Modbus.Energy.SunSpec.Battery;

   type Conn_Access is access all TCP_Connection;

   function Send_CB (Ctx : in out Conn_Access; Data : Byte_Array) return Natural is
   begin
      return Send (Ctx.all, Data);
   end Send_CB;

   function Recv_CB
     (Ctx        : in out Conn_Access;
      Buffer     : out Byte_Array;
      Max_Length : Natural;
      Timeout_Ms : Natural) return Natural
   is
   begin
      return Receive (Ctx.all, Buffer, Max_Length, Timeout_Ms);
   end Recv_CB;

   function Tick_CB return Unsigned_32 is
   begin
      return Monitor.Time.Modbus_Tick_Ms;
   end Tick_CB;

   package MM is new Ada_Modbus.Master
     (Transport_Context => Conn_Access,
      Send              => Send_CB,
      Receive           => Recv_CB,
      Get_Tick_Ms       => Tick_CB);

   function Trim_Img (N : Natural) return String is
     (Ada.Strings.Fixed.Trim (N'Image, Ada.Strings.Both));

   function Decode_Bitfield32 (Hi, Lo : Register_Value) return Unsigned_32 is
      Val : constant Unsigned_32 :=
        Shift_Left (Unsigned_32 (Hi), 16) or Unsigned_32 (Lo);
   begin
      if Val = 16#FFFF_FFFF# then
         return 0;
      end if;
      return Val;
   end Decode_Bitfield32;

   function Read_Regs
     (Ctx      : in out MM.Master_Context;
      Slave    : Unit_Id;
      Address  : Register_Address;
      Quantity : Natural;
      Values   : out Register_Array;
      Last_St  : out Status) return Boolean
   is
   begin
      Last_St := MM.Read_Holding_Registers
        (Ctx, Slave, Address, Register_Count (Quantity), Values);
      return Last_St = Success;
   end Read_Regs;

   procedure Read_Common
     (Ctx    : in out MM.Master_Context;
      Slave  : Unit_Id;
      Addr   : Register_Address;
      Meta   : in out Device_Metadata)
   is
      use Ada_Modbus.Energy.SunSpec.Common;
      R16 : Register_Array (0 .. 15);
      R8  : Register_Array (0 .. 7);
      S   : SunSpec_String;
      L   : Natural;
      St  : Status;
   begin
      if Read_Regs (Ctx, Slave, Addr + Reg_Manufacturer, 16, R16, St) then
         Decode_String (R16, S, L);
         Meta.Manufacturer := To_Unbounded_String (S (1 .. L));
      end if;
      if Read_Regs (Ctx, Slave, Addr + Reg_Model, 16, R16, St) then
         Decode_String (R16, S, L);
         Meta.Model := To_Unbounded_String (S (1 .. L));
      end if;
      if Read_Regs (Ctx, Slave, Addr + Reg_Serial, 16, R16, St) then
         Decode_String (R16, S, L);
         Meta.Serial := To_Unbounded_String (S (1 .. L));
      end if;
      if Read_Regs (Ctx, Slave, Addr + Reg_Version, 8, R8, St) then
         Decode_String (R8, S, L);
         Meta.Firmware := To_Unbounded_String (S (1 .. L));
      end if;
   end Read_Common;

   function Discover
     (Ctx     : in out MM.Master_Context;
      Host    : String;
      Port    : Natural;
      Unit    : Unit_Id;
      Info    : out Discovery_Info;
      Last_St : out Status) return Boolean
   is
      SunS   : Register_Array (0 .. 1);
      Header : Register_Array (0 .. 1);
      Iter   : Model_Iterator;
      Models : Unbounded_String;
   begin
      Info := (others => <>);
      Info.Meta.Role    := To_Unbounded_String ("inverter");
      Info.Meta.Host    := To_Unbounded_String (Host);
      Info.Meta.Port    := Port;
      Info.Meta.Unit_Id := Natural (Unit);

      if not Read_Regs (Ctx, Unit, Default_Base_Address, 2, SunS, Last_St) then
         return False;
      end if;
      if SunS (0) /= SunS_ID_High or else SunS (1) /= SunS_ID_Low then
         Last_St := Invalid_Response;
         return False;
      end if;

      Init_Model_Iterator (Iter, Default_Base_Address, Max_Offset => 600);
      while Iter.Is_Valid loop
         if not Read_Regs (Ctx, Unit, Get_Header_Address (Iter), 2, Header, Last_St) then
            return False;
         end if;
         exit when Header (0) = End_Model_ID;

         declare
            M_ID    : constant Natural := Natural (Header (0));
            M_Len   : constant Natural := Natural (Header (1));
            M_Start : constant Register_Address := Get_Header_Address (Iter);
         begin
            if Length (Models) > 0 then
               Append (Models, ",");
            end if;
            Append (Models, Trim_Img (M_ID));

            case M_ID is
               when Model_Common =>
                  Read_Common (Ctx, Unit, M_Start, Info.Meta);
               when Model_Inverter_1P | Model_Inverter_SP | Model_Inverter_3P =>
                  Info.Inv_Addr     := M_Start;
                  Info.Inv_Model_Id := M_ID;
                  Info.Inv_Len      := M_Len;
               when Model_Storage =>
                  Info.Storage_Addr := M_Start;
               when Model_MPPT =>
                  Info.MPPT_Addr := M_Start;
                  Info.MPPT_Len  := M_Len;
                  declare
                     H_Regs : Register_Array (0 .. 7);
                     H      : MPPT_Header;
                     Tmp_St : Status;
                  begin
                     if Read_Regs (Ctx, Unit, M_Start + MPPT_Reg_DCA_SF, 8, H_Regs, Tmp_St) then
                        Decode_MPPT_Header (H_Regs, H);
                        Info.MPPT_Modules := Natural'Min (H.Num_Modules, Max_MPPT_Strings);
                     end if;
                  end;
               when Model_Battery_Base =>
                  Info.Battery_Addr := M_Start;
               when others =>
                  null;
            end case;

            Advance_Model_Iterator (Iter, Model_Length (M_Len));
         end;
      end loop;

      if Info.Inv_Addr = 0 then
         Last_St := Invalid_Response;
         return False;
      end if;

      Info.Meta.Models_CSV := Models;
      Info.Meta.Discovered := True;
      Info.Meta.Updated_Ms := Monitor.Time.Now_Ms;
      Last_St := Success;
      return True;
   end Discover;

   function Poll_Once
     (Ctx     : in out MM.Master_Context;
      Unit    : Unit_Id;
      Info    : Discovery_Info;
      Sample  : out Inverter_Sample;
      Last_St : out Status) return Boolean
   is
      T0     : constant Integer_64 := Monitor.Time.Monotonic_Ms;
      Count  : constant Natural := Natural'Min (Natural'Max (Info.Inv_Len, 38), 50);
      Regs   : Register_Array (0 .. Count - 1);
      Tmp_St : Status;
   begin
      Sample := (others => <>);
      Sample.Ts_Ms := Monitor.Time.Now_Ms;

      if not Read_Regs (Ctx, Unit, Info.Inv_Addr + 2, Count, Regs, Last_St) then
         return False;
      end if;

      --  Indices relative to offset 2 (Reg_AC_Current)
      declare
         I_SF   : constant Scale_Factor := To_Scale_Factor (Regs (4));
         V_SF   : constant Scale_Factor := To_Scale_Factor (Regs (11));
         P_SF   : constant Scale_Factor := To_Scale_Factor (Regs (13));
         F_SF   : constant Scale_Factor := To_Scale_Factor (Regs (15));
         VA_SF  : constant Scale_Factor := To_Scale_Factor (Regs (17));
         VAR_SF : constant Scale_Factor := To_Scale_Factor (Regs (19));
         PF_SF  : constant Scale_Factor := To_Scale_Factor (Regs (21));
         WH_SF  : constant Scale_Factor := To_Scale_Factor (Regs (24));
         DCI_SF : constant Scale_Factor := To_Scale_Factor (Regs (26));
         DCV_SF : constant Scale_Factor := To_Scale_Factor (Regs (28));
         DCW_SF : constant Scale_Factor := To_Scale_Factor (Regs (30));
         T_SF   : constant Scale_Factor := To_Scale_Factor (Regs (35));
      begin
         if Is_Implemented (Regs (0)) then
            Sample.AC_Current_A := Apply_Scale (Regs (0), I_SF);
         end if;
         if Is_Implemented (Regs (1)) then
            Sample.AC_Current_L1_A := Apply_Scale (Regs (1), I_SF);
         end if;
         if Is_Implemented (Regs (2)) then
            Sample.AC_Current_L2_A := Apply_Scale (Regs (2), I_SF);
         end if;
         if Is_Implemented (Regs (3)) then
            Sample.AC_Current_L3_A := Apply_Scale (Regs (3), I_SF);
         end if;
         if Is_Implemented (Regs (8)) then
            Sample.AC_Voltage_L1_V := Apply_Scale (Regs (8), V_SF);
         end if;
         if Is_Implemented (Regs (9)) then
            Sample.AC_Voltage_L2_V := Apply_Scale (Regs (9), V_SF);
         end if;
         if Is_Implemented (Regs (10)) then
            Sample.AC_Voltage_L3_V := Apply_Scale (Regs (10), V_SF);
         end if;
         if Is_Implemented_Int16 (Regs (12)) then
            Sample.AC_Power_W := Apply_Scale_Signed (Regs (12), P_SF);
         end if;
         if Is_Implemented (Regs (14)) then
            Sample.AC_Frequency_Hz := Apply_Scale (Regs (14), F_SF);
         end if;
         if Is_Implemented_Int16 (Regs (16)) then
            Sample.AC_VA := Apply_Scale_Signed (Regs (16), VA_SF);
         end if;
         if Is_Implemented_Int16 (Regs (18)) then
            Sample.AC_VAR := Apply_Scale_Signed (Regs (18), VAR_SF);
         end if;
         if Is_Implemented_Int16 (Regs (20)) then
            Sample.AC_PF := Apply_Scale_Signed (Regs (20), PF_SF);
         end if;
         if Regs (22) /= Ada_Modbus.Energy.SunSpec.Not_Implemented
           or else Regs (23) /= Ada_Modbus.Energy.SunSpec.Not_Implemented
         then
            Sample.AC_Energy_Wh := Ada_Modbus.Scaling.Apply_U32 (Regs (22), Regs (23), WH_SF);
         end if;
         if Is_Implemented (Regs (25)) then
            Sample.DC_Current_A := Apply_Scale (Regs (25), DCI_SF);
         end if;
         if Is_Implemented (Regs (27)) then
            Sample.DC_Voltage_V := Apply_Scale (Regs (27), DCV_SF);
         end if;
         if Is_Implemented_Int16 (Regs (29)) then
            Sample.DC_Power_W := Apply_Scale_Signed (Regs (29), DCW_SF);
         end if;
         if Is_Implemented_Int16 (Regs (31)) then
            Sample.Cabinet_Temp_C := Apply_Scale_Signed (Regs (31), T_SF);
         end if;
         if Is_Implemented_Int16 (Regs (32)) then
            Sample.Heatsink_Temp_C := Apply_Scale_Signed (Regs (32), T_SF);
         end if;
         if Is_Implemented (Regs (36)) then
            Sample.Op_State := Natural (Regs (36));
         end if;
         if Count >= 40 then
            Sample.Inv_Events_1 := Decode_Bitfield32 (Regs (38), Regs (39));
         end if;
         if Count >= 44 then
            Sample.Inv_Vendor_Evt_1 := Decode_Bitfield32 (Regs (42), Regs (43));
         end if;
      end;

      --  Coalesced single read of Model 160 MPPT (header + up to 4 modules <= 88 regs)
      if Info.MPPT_Addr > 0 and then Info.MPPT_Modules > 0 then
         declare
            N_Mod    : constant Natural := Natural'Min (Info.MPPT_Modules, Max_MPPT_Strings);
            Total_R  : constant Natural := 8 + N_Mod * MPPT_Module_Size;
            MPPT_Buf : Register_Array (0 .. Total_R - 1);
            Header   : MPPT_Header;
            Mod_Data : MPPT_Module_Data;
            MPPT_Sum : Float := 0.0;
            MPPT_Any : Boolean := False;
         begin
            if Read_Regs (Ctx, Unit, Info.MPPT_Addr + MPPT_Reg_DCA_SF, Total_R, MPPT_Buf, Tmp_St) then
               Decode_MPPT_Header (MPPT_Buf (0 .. 7), Header);
               Sample.MPPT_Count  := N_Mod;
               Sample.MPPT_Events := Decode_Bitfield32 (MPPT_Buf (4), MPPT_Buf (5));
               for M in 1 .. N_Mod loop
                  declare
                     S_Idx : constant Natural := 8 + (M - 1) * MPPT_Module_Size;
                  begin
                     if S_Idx + 19 <= MPPT_Buf'Last then
                        Sample.MPPT_Events := Sample.MPPT_Events
                          or Decode_Bitfield32 (MPPT_Buf (S_Idx + 18), MPPT_Buf (S_Idx + 19));
                     end if;
                     Decode_MPPT_Module
                       (MPPT_Buf (S_Idx .. S_Idx + MPPT_Module_Size - 1),
                        Header,
                        Mod_Data);
                     if Mod_Data.Is_Valid then
                        Sample.MPPT_Strings (M) :=
                          (String_ID => (if Mod_Data.Module_ID > 0 then Mod_Data.Module_ID else M),
                           Voltage_V => Mod_Data.Voltage_V,
                           Current_A => Mod_Data.Current_A,
                           Power_W   => Mod_Data.Power_W,
                           State     => MPPT_State'Pos (Mod_Data.State),
                           Valid     => True);
                        MPPT_Sum := MPPT_Sum + Float'Max (0.0, Mod_Data.Power_W);
                        MPPT_Any := True;
                     end if;
                  end;
               end loop;
               --  PLENTICORE hybrid Model 103 DCW reports net DC bus power (PV - battery charge).
               --  Use the sum of Model 160 MPPT strings so DC_Power_W reflects gross PV generation.
               if MPPT_Any then
                  Sample.DC_Power_W := MPPT_Sum;
               end if;
            end if;
         end;
      end if;

      --  Optional Model 124 (Basic Storage)
      if Info.Storage_Addr > 0 then
         declare
            S_Regs : Register_Array (0 .. Model_124_Data_Length - 1);
            S_Data : Storage_Data;
         begin
            if Read_Regs
              (Ctx, Unit, Info.Storage_Addr + Reg_WChaMax,
               Model_124_Data_Length, S_Regs, Tmp_St)
            then
               Decode_Storage_Registers (S_Regs, S_Data);
               Sample.Has_Storage   := True;
               Sample.Bat_SOC_Pct   := S_Data.SOC_Percent;
               Sample.Bat_Voltage_V := S_Data.Battery_Voltage_V;
               Sample.Bat_Status    := Storage_Status'Pos (S_Data.Status);
            end if;
         end;
      end if;

      --  Optional Model 802 (Extended Battery)
      if Info.Battery_Addr > 0 then
         declare
            B_Regs : Register_Array (0 .. 61);
            B_SF   : Battery_Scale_Factors;
            B_Data : Battery_Data;
         begin
            if Read_Regs (Ctx, Unit, Info.Battery_Addr + 2, 62, B_Regs, Tmp_St) then
               Decode_Battery_Scale_Factors (B_Regs, B_SF);
               Decode_Battery_Data (B_Regs, B_SF, B_Data);
               Sample.Has_Storage    := True;
               Sample.Bat_SOC_Pct    := B_Data.SOC_Percent;
               --  Normalize SunSpec Model 802 polarity (- charging, + discharging)
               --  to KostalMonitor's convention (+ charging, - discharging).
               Sample.Bat_Power_W    := -B_Data.Power_W;
               Sample.Bat_Voltage_V  := B_Data.Voltage_V;
               Sample.Bat_Current_A  := -B_Data.Current_A;
               Sample.Bat_SOH_Pct    := B_Data.SOH_Percent;
               Sample.Bat_Cycles     := B_Data.Cycle_Count;
               Sample.Bat_Cell_V_Min := B_Data.Cell_V_Min;
               Sample.Bat_Cell_V_Max := B_Data.Cell_V_Max;
               Sample.Bat_Cell_V_Avg := B_Data.Cell_V_Avg;
               Sample.Bat_Events_1   := Decode_Bitfield32 (B_Regs (24), B_Regs (25));
               Sample.Bat_Alarm      := B_Data.Has_Alarm or else Sample.Bat_Events_1 /= 0;
               if B_Data.Charge_St /= Charge_Off then
                  Sample.Bat_Status := Charge_State'Pos (B_Data.Charge_St);
               elsif Sample.Bat_Power_W > 15.0 then
                  Sample.Bat_Status := Charge_State'Pos (Charge_Charging);
               elsif Sample.Bat_Power_W < -15.0 then
                  Sample.Bat_Status := Charge_State'Pos (Charge_Discharging);
               elsif Sample.Bat_SOC_Pct >= 99.5 then
                  Sample.Bat_Status := Charge_State'Pos (Charge_Full);
               elsif Sample.Bat_SOC_Pct > 0.0 then
                  Sample.Bat_Status := Charge_State'Pos (Charge_Holding);
               else
                  Sample.Bat_Status := Charge_State'Pos (Charge_Off);
               end if;
            end if;
         end;
      end if;

      Sanitize_Sample (Sample);
      Sample.RTT_Ms := Float (Integer_64'Max (0, Monitor.Time.Monotonic_Ms - T0));
      Sample.Valid  := True;
      Last_St := Success;
      return True;
   end Poll_Once;

   ---------------------
   -- Sanitize_Sample --
   ---------------------

   procedure Sanitize_Sample (Sample : in out Inverter_Sample) is
      Max_S : constant Float :=
        Float'Max (abs (Sample.AC_VA), abs (Sample.AC_Power_W));
   begin
      --  Power triangle bound: |Q| <= |S| (with generous tolerance for register skew).
      --  PLENTICORE firmware can report bogus VAr (e.g. 0x69A1 = 27041 var) in OFF state
      --  while reporting 0 W / 0 VA.
      if abs (Sample.AC_VAR) > Max_S * 1.25 + 100.0 then
         Sample.AC_VAR := 0.0;
      end if;
   end Sanitize_Sample;

   ------------------------
   -- Run_Poll_Once_Test --
   ------------------------

   procedure Run_Poll_Once_Test
     (Host      : String;
      Port      : Natural;
      Unit_Id   : Natural;
      Info      : out Discovery_Info;
      Sample    : out Inverter_Sample;
      OK        : out Boolean;
      Error_Msg : out Status)
   is
      Conn     : aliased TCP_Connection;
      Conn_Ptr : constant Conn_Access := Conn'Unchecked_Access;
      Ctx      : MM.Master_Context;
      Unit     : constant Ada_Modbus.Unit_Id := Ada_Modbus.Unit_Id (Unit_Id);
   begin
      OK := False;
      Connect (Conn, Host, Port, 3.0, Error_Msg);
      if Error_Msg /= Success then
         return;
      end if;

      MM.Initialize
        (Ctx,
         (Mode => MM.TCP, Default_Slave => Unit, Default_Timeout => 2000),
         Conn_Ptr);

      if Discover (Ctx, Host, Port, Unit, Info, Error_Msg) then
         OK := Poll_Once (Ctx, Unit, Info, Sample, Error_Msg);
      end if;
      Disconnect (Conn);
   exception
      when others =>
         Disconnect (Conn);
         Error_Msg := Timeout;
         OK := False;
   end Run_Poll_Once_Test;

   -----------------
   -- Poller_Task --
   -----------------

   task body Poller_Task is
      use Ada.Real_Time;
      Host     : constant String := Host_Access.all;
      Unit     : constant Ada_Modbus.Unit_Id := Ada_Modbus.Unit_Id (Unit_Id);
      Conn     : aliased TCP_Connection;
      Conn_Ptr : constant Conn_Access := Conn'Unchecked_Access;
      Ctx      : MM.Master_Context;
      Info     : Discovery_Info;
      Stats    : Poller_Stats;
      Backoff           : Natural := 1000;
      Consec_Poll_Fails : Natural := 0;
      Next_At  : Ada.Real_Time.Time;
      Win_T0         : Integer_64 := 0;
      Win_Cnt        : Natural := 0;
      Filter         : Monitor.Filter.Inverter_PT1;
      First_Persist  : Boolean := True;
      Last_Persist_M : Integer_64 := 0;
      Ev_Rec         : Monitor.Events.Inverter_Recorder;
      Ev_Cfg         : Event_Thresholds;
      Mon_Grid       : Boolean := False;
      Ev_Buf         : Event_Record_Array (1 .. Monitor.Events.Max_Emit_Per_Update);
      Ev_Cnt         : Natural := 0;
      St             : Status;

      procedure Wait_Or_Shutdown (Duration_Ms : Natural) is
         Target : constant Ada.Real_Time.Time := Clock + Milliseconds (Duration_Ms);
      begin
         while not Monitor.State.Live_State.Is_Shutdown and then Clock < Target loop
            declare
               Step_End : constant Ada.Real_Time.Time := Clock + Milliseconds (100);
            begin
               if Step_End < Target then
                  delay until Step_End;
               else
                  delay until Target;
               end if;
            end;
         end loop;
      end Wait_Or_Shutdown;

      procedure Push_Emitted is
      begin
         for I in 1 .. Ev_Cnt loop
            Monitor.State.Live_State.Push_Event (Ev_Buf (I));
         end loop;
         Monitor.State.Live_State.Set_Active_Event_Count
           (Is_KSEM => False, Count => Monitor.Events.Active_Count (Ev_Rec));
      end Push_Emitted;
   begin
      accept Start
        (Thresholds   : Event_Thresholds;
         Monitor_Grid : Boolean)
      do
         Ev_Cfg   := Thresholds;
         Mon_Grid := Monitor_Grid;
      end Start;
      Monitor.Events.Init (Ev_Rec, Ev_Cfg, Mon_Grid, Post_Points => 5);
      Stats.Enabled := True;
      Monitor.State.Live_State.Set_Inverter_Stats (Stats);

      while not Monitor.State.Live_State.Is_Shutdown loop
         begin
            Connect (Conn, Host, Port, 3.0, St);
            if St /= Success then
               Monitor.Events.Notify_Connection
                 (Ev_Rec, False, Monitor.Time.Now_Ms, Monitor.Time.Monotonic_Ms, Ev_Buf, Ev_Cnt);
               Push_Emitted;
               Stats.Connected   := False;
               Stats.Error_Count := Stats.Error_Count + 1;
               Stats.Last_Error  := To_Unbounded_String ("Connect failed: " & St'Image);
               Monitor.State.Live_State.Set_Inverter_Stats (Stats);
               Wait_Or_Shutdown (Backoff);
               Backoff := Natural'Min (Backoff * 2, 15_000);
            else
               MM.Initialize
                 (Ctx,
                  (Mode => MM.TCP, Default_Slave => Unit, Default_Timeout => 2000),
                  Conn_Ptr);

               if not Discover (Ctx, Host, Port, Unit, Info, St) then
                  Disconnect (Conn);
                  Monitor.Events.Notify_Connection
                    (Ev_Rec, False, Monitor.Time.Now_Ms, Monitor.Time.Monotonic_Ms, Ev_Buf, Ev_Cnt);
                  Push_Emitted;
                  Stats.Connected   := False;
                  Stats.Error_Count := Stats.Error_Count + 1;
                  Stats.Last_Error  := To_Unbounded_String ("Discover failed: " & St'Image);
                  Monitor.State.Live_State.Set_Inverter_Stats (Stats);
                  Wait_Or_Shutdown (Backoff);
                  Backoff := Natural'Min (Backoff * 2, 15_000);
               else
                  Stats.Connected  := True;
                  Stats.Last_Error := Null_Unbounded_String;
                  Monitor.State.Live_State.Set_Inverter_Meta (Info.Meta);
                  Monitor.State.Live_State.Set_Inverter_Stats (Stats);

                  Next_At       := Clock;
                  Win_T0        := Monitor.Time.Monotonic_Ms;
                  Win_Cnt       := 0;
                  First_Persist := True;
                  Monitor.Filter.Reset (Filter);
                  Monitor.Events.Notify_Connection
                    (Ev_Rec, True, Monitor.Time.Now_Ms, Monitor.Time.Monotonic_Ms, Ev_Buf, Ev_Cnt);
                  Push_Emitted;

                  while not Monitor.State.Live_State.Is_Shutdown loop
                     declare
                        S        : Inverter_Sample;
                        Filtered : Inverter_Sample;
                        Now_M    : Integer_64;
                        Persist  : Boolean;
                     begin
                        if Poll_Once (Ctx, Unit, Info, S, St) then
                           Consec_Poll_Fails  := 0;
                           Backoff            := 1000;
                           Now_M              := Monitor.Time.Monotonic_Ms;
                           Stats.Total_Polls  := Stats.Total_Polls + 1;
                           Stats.Last_Poll_Ms := S.Ts_Ms;
                           Stats.Last_RTT_Ms  := S.RTT_Ms;
                           Stats.Last_Error   := Null_Unbounded_String;
                           Win_Cnt := Win_Cnt + 1;

                           declare
                              Dt : constant Integer_64 := Now_M - Win_T0;
                           begin
                              if Dt >= 1000 then
                                 Stats.Effective_Hz := Float (Win_Cnt) * 1000.0 / Float (Dt);
                                 Win_T0  := Now_M;
                                 Win_Cnt := 0;
                              end if;
                           end;

                           --  Event detection ALWAYS runs on the raw pre-PT1 sample
                           Monitor.Events.Process_Inverter (Ev_Rec, S, Now_M, Ev_Buf, Ev_Cnt);
                           Push_Emitted;

                           --  When KSEM is active, drop redundant inverter grid frequency/voltages
                           --  so the higher-precision KSEM values are the single source of truth.
                           if not Mon_Grid then
                              S.Has_Grid_Metrics := False;
                              S.AC_Voltage_L1_V  := 0.0;
                              S.AC_Voltage_L2_V  := 0.0;
                              S.AC_Voltage_L3_V  := 0.0;
                              S.AC_Frequency_Hz  := 0.0;
                           end if;

                           Monitor.Filter.Update (Filter, S, Now_M, Filter_Tau_Ms, Filtered);

                           Persist := First_Persist
                             or else DB_Interval_Ms <= Interval_Ms
                             or else (Now_M - Last_Persist_M) >= Integer_64 (DB_Interval_Ms);
                           if Persist then
                              if First_Persist or else DB_Interval_Ms <= Interval_Ms then
                                 Last_Persist_M := Now_M;
                                 First_Persist  := False;
                              else
                                 Last_Persist_M := Last_Persist_M + Integer_64 (DB_Interval_Ms);
                                 if (Now_M - Last_Persist_M) >= Integer_64 (DB_Interval_Ms) then
                                    Last_Persist_M := Now_M;
                                 end if;
                              end if;
                              Monitor.Filter.Attach_And_Reset_Window (Filter, Filtered);
                           end if;

                           Monitor.State.Live_State.Push_Inverter (Filtered, Persist => Persist);
                           Monitor.State.Live_State.Set_Inverter_Stats (Stats);
                        else
                           Consec_Poll_Fails := Consec_Poll_Fails + 1;
                           Stats.Error_Count := Stats.Error_Count + 1;
                           Stats.Last_Error  := To_Unbounded_String ("Poll failed: " & St'Image);
                           Disconnect (Conn);
                           if Consec_Poll_Fails >= 2 then
                              Monitor.Events.Notify_Connection
                                (Ev_Rec, False, Monitor.Time.Now_Ms, Monitor.Time.Monotonic_Ms,
                                 Ev_Buf, Ev_Cnt);
                              Push_Emitted;
                              Stats.Connected := False;
                              Monitor.State.Live_State.Set_Inverter_Stats (Stats);
                              Wait_Or_Shutdown (Backoff);
                              Backoff := Natural'Min (Backoff * 2, 15_000);
                           else
                              --  First poll failure (e.g. stale socket after VM sleep): try an
                              --  immediate silent reconnect before raising device_offline.
                              Monitor.State.Live_State.Set_Inverter_Stats (Stats);
                           end if;
                           exit;
                        end if;
                     end;

                     Next_At := Next_At + Milliseconds (Interval_Ms);
                     if Next_At < Clock then
                        Next_At := Clock;
                     end if;
                     while not Monitor.State.Live_State.Is_Shutdown and then Clock < Next_At loop
                        declare
                           Step_End : constant Ada.Real_Time.Time := Clock + Milliseconds (100);
                        begin
                           if Step_End < Next_At then
                              delay until Step_End;
                           else
                              delay until Next_At;
                           end if;
                        end;
                     end loop;
                  end loop;

                  Disconnect (Conn);
               end if;
            end if;
         exception
            when E : others =>
               Disconnect (Conn);
               Monitor.Events.Notify_Connection
                 (Ev_Rec, False, Monitor.Time.Now_Ms, Monitor.Time.Monotonic_Ms, Ev_Buf, Ev_Cnt);
               Push_Emitted;
               Stats.Connected   := False;
               Stats.Error_Count := Stats.Error_Count + 1;
               Stats.Last_Error  := To_Unbounded_String (Ada.Exceptions.Exception_Message (E));
               Monitor.State.Live_State.Set_Inverter_Stats (Stats);
               Wait_Or_Shutdown (Backoff);
               Backoff := Natural'Min (Backoff * 2, 15_000);
         end;
      end loop;

      Monitor.Events.Flush_All
        (Ev_Rec, Monitor.Time.Now_Ms, Monitor.Time.Monotonic_Ms, Ev_Buf, Ev_Cnt);
      Push_Emitted;
   end Poller_Task;

end Monitor.Modbus_Kostal;
