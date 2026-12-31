--  Monitor.Modbus_KSEM - Implementation using AdaModbus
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
with Ada_Modbus.Energy.SunSpec.Meter;

with Monitor.Events;
with Monitor.Filter;
with Monitor.State;
with Monitor.Time;

package body Monitor.Modbus_KSEM is

   use Ada_Modbus;
   use Ada_Modbus.Transport.TCP;
   use Ada_Modbus.Energy.SunSpec;
   use Ada_Modbus.Energy.SunSpec.Meter;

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
     (Ctx   : in out MM.Master_Context;
      Slave : Unit_Id;
      Addr  : Register_Address;
      Meta  : in out Device_Metadata)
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
      Info.Meta.Role    := To_Unbounded_String ("ksem");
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
               when Model_Meter_1P | Model_Meter_SP |
                    Model_Meter_3P_WYE | Model_Meter_3P_Delta =>
                  Info.Meter_Addr     := M_Start;
                  Info.Meter_Model_Id := M_ID;
                  Info.Meter_Len      := M_Len;
               when others =>
                  null;
            end case;

            Advance_Model_Iterator (Iter, Model_Length (M_Len));
         end;
      end loop;

      if Info.Meter_Addr = 0 then
         Last_St := Invalid_Response;
         return False;
      end if;

      Info.Meta.Models_CSV := Models;
      Info.Meta.Discovered := True;
      Info.Meta.Updated_Ms := Monitor.Time.Now_Ms;
      Last_St := Success;
      return True;
   end Discover;

   function Decode_Bitfield32 (Hi, Lo : Register_Value) return Unsigned_32 is
      Val : constant Unsigned_32 :=
        Shift_Left (Unsigned_32 (Hi), 16) or Unsigned_32 (Lo);
   begin
      if Val = 16#FFFF_FFFF# then
         return 0;
      end if;
      return Val;
   end Decode_Bitfield32;

   function Poll_Once
     (Ctx     : in out MM.Master_Context;
      Unit    : Unit_Id;
      Info    : Discovery_Info;
      Sample  : out KSEM_Sample;
      Last_St : out Status) return Boolean
   is
      T0     : constant Integer_64 := Monitor.Time.Monotonic_Ms;
      Count  : constant Natural := (if Info.Meter_Len >= 105 then 105 else 55);
      Regs   : Register_Array (0 .. Count - 1);
      SF     : Meter_Scale_Factors;
      Data   : Meter_Data;
      M_Type : constant Meter_Type := To_Meter_Type (Model_ID (Info.Meter_Model_Id));
   begin
      Sample := (others => <>);
      Sample.Ts_Ms := Monitor.Time.Now_Ms;

      if not Read_Regs (Ctx, Unit, Info.Meter_Addr + 2, Count, Regs, Last_St) then
         return False;
      end if;

      Decode_Meter_Scale_Factors (Regs (0 .. 54), SF);
      Decode_Meter_Totals (Regs (0 .. 54), SF, M_Type, Data);
      Decode_Meter_Phases (Regs (0 .. 54), SF, Data);

      if Count >= 105 then
         Sample.Meter_Events := Decode_Bitfield32 (Regs (103), Regs (104));
      end if;

      Sample.Total_Power_W   := Data.Total_Power;
      Sample.Voltage_LN_V    := Data.Total_Voltage;
      Sample.Voltage_LL_V    := Data.Total_Voltage_LL;
      Sample.Total_Current_A := Data.Total_Current;
      Sample.Frequency_Hz    := Data.Frequency;
      Sample.Total_VA        := Data.Total_VA;
      Sample.Total_VAR       := Data.Total_VAR;
      Sample.Total_PF        := Data.Total_PF;
      Sample.Total_Exp_Wh    := Data.Total_Exp_Wh;
      Sample.Total_Imp_Wh    := Data.Total_Imp_Wh;
      Sample.L1 := (Power_W   => Data.Phase_A.Power_W,
                    Voltage_V => Data.Phase_A.Voltage_V,
                    Current_A => Data.Phase_A.Current_A,
                    VA        => Data.Phase_A.VA,
                    VAR       => Data.Phase_A.VAR,
                    PF        => Data.Phase_A.PF);
      Sample.L2 := (Power_W   => Data.Phase_B.Power_W,
                    Voltage_V => Data.Phase_B.Voltage_V,
                    Current_A => Data.Phase_B.Current_A,
                    VA        => Data.Phase_B.VA,
                    VAR       => Data.Phase_B.VAR,
                    PF        => Data.Phase_B.PF);
      Sample.L3 := (Power_W   => Data.Phase_C.Power_W,
                    Voltage_V => Data.Phase_C.Voltage_V,
                    Current_A => Data.Phase_C.Current_A,
                    VA        => Data.Phase_C.VA,
                    VAR       => Data.Phase_C.VAR,
                    PF        => Data.Phase_C.PF);
      Sample.RTT_Ms := Float (Integer_64'Max (0, Monitor.Time.Monotonic_Ms - T0));
      Sample.Valid  := True;
      Last_St := Success;
      return True;
   end Poll_Once;

   ------------------------
   -- Run_Poll_Once_Test --
   ------------------------

   procedure Run_Poll_Once_Test
     (Host      : String;
      Port      : Natural;
      Unit_Id   : Natural;
      Info      : out Discovery_Info;
      Sample    : out KSEM_Sample;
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
      Filter         : Monitor.Filter.KSEM_PT1;
      First_Persist  : Boolean := True;
      Last_Persist_M : Integer_64 := 0;
      Ev_Rec         : Monitor.Events.KSEM_Recorder;
      Ev_Cfg         : Event_Thresholds;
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
           (Is_KSEM => True, Count => Monitor.Events.Active_Count (Ev_Rec));
      end Push_Emitted;
   begin
      accept Start (Thresholds : Event_Thresholds) do
         Ev_Cfg := Thresholds;
      end Start;
      Monitor.Events.Init (Ev_Rec, Ev_Cfg, Post_Points => 15);
      Stats.Enabled := True;
      Monitor.State.Live_State.Set_KSEM_Stats (Stats);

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
               Monitor.State.Live_State.Set_KSEM_Stats (Stats);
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
                  Monitor.State.Live_State.Set_KSEM_Stats (Stats);
                  Wait_Or_Shutdown (Backoff);
                  Backoff := Natural'Min (Backoff * 2, 15_000);
               else
                  Stats.Connected  := True;
                  Stats.Last_Error := Null_Unbounded_String;
                  Monitor.State.Live_State.Set_KSEM_Meta (Info.Meta);
                  Monitor.State.Live_State.Set_KSEM_Stats (Stats);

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
                        S        : KSEM_Sample;
                        Filtered : KSEM_Sample;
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
                           declare
                              Demo_Req : Boolean;
                           begin
                              Monitor.State.Live_State.Consume_Demo_Event (Demo_Req);
                              if Demo_Req then
                                 Monitor.Events.Trigger_Demo (Ev_Rec, Duration_Ticks => 10);
                              end if;
                           end;
                           Monitor.Events.Process_KSEM (Ev_Rec, S, Now_M, Ev_Buf, Ev_Cnt);
                           Push_Emitted;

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

                           Monitor.State.Live_State.Push_KSEM (Filtered, Persist => Persist);
                           Monitor.State.Live_State.Set_KSEM_Stats (Stats);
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
                              Monitor.State.Live_State.Set_KSEM_Stats (Stats);
                              Wait_Or_Shutdown (Backoff);
                              Backoff := Natural'Min (Backoff * 2, 15_000);
                           else
                              --  First poll failure (e.g. stale socket after VM sleep): try an
                              --  immediate silent reconnect before raising device_offline.
                              Monitor.State.Live_State.Set_KSEM_Stats (Stats);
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
               Monitor.State.Live_State.Set_KSEM_Stats (Stats);
               Wait_Or_Shutdown (Backoff);
               Backoff := Natural'Min (Backoff * 2, 15_000);
         end;
      end loop;

      Monitor.Events.Flush_All
        (Ev_Rec, Monitor.Time.Now_Ms, Monitor.Time.Monotonic_Ms, Ev_Buf, Ev_Cnt);
      Push_Emitted;
   end Poller_Task;

end Monitor.Modbus_KSEM;
