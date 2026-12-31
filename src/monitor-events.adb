--  Monitor.Events - Raw power-quality & system event recorder implementation
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Ada.Strings;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada_JSON;

package body Monitor.Events is

   use type Interfaces.Integer_64;
   use type Interfaces.Unsigned_32;
   use type Interfaces.Unsigned_64;

   function Trim_U64 (V : Interfaces.Unsigned_64) return String is
     (Ada.Strings.Fixed.Trim (V'Image, Ada.Strings.Both));

   function Hex_U32 (V : Interfaces.Unsigned_32) return String is
      Digits_S : constant String := "0123456789ABCDEF";
      Tmp      : Interfaces.Unsigned_32 := V;
      Buf      : String (1 .. 8);
      First    : Positive := 8;
   begin
      for I in reverse 1 .. 8 loop
         Buf (I) := Digits_S (Natural (Tmp and 16#F#) + 1);
         Tmp := Interfaces.Shift_Right (Tmp, 4);
         if Buf (I) /= '0' then
            First := I;
         end if;
      end loop;
      return "0x" & Buf (First .. 8);
   end Hex_U32;

   procedure Append_Flag (Dest : in out Unbounded_String; Name : String) is
   begin
      if Length (Dest) > 0 then
         Append (Dest, "+");
      end if;
      Append (Dest, Name);
   end Append_Flag;

   function Decode_Inv_Event_Flags
     (Evt1 : Interfaces.Unsigned_32;
      Vnd1 : Interfaces.Unsigned_32) return String
   is
      Out_S : Unbounded_String;
   begin
      if (Evt1 and 16#0001#) /= 0 then Append_Flag (Out_S, "ground_fault"); end if;
      if (Evt1 and 16#0002#) /= 0 then Append_Flag (Out_S, "dc_over_voltage"); end if;
      if (Evt1 and 16#0004#) /= 0 then Append_Flag (Out_S, "ac_disconnect"); end if;
      if (Evt1 and 16#0008#) /= 0 then Append_Flag (Out_S, "dc_disconnect"); end if;
      if (Evt1 and 16#0010#) /= 0 then Append_Flag (Out_S, "grid_disconnect"); end if;
      if (Evt1 and 16#0020#) /= 0 then Append_Flag (Out_S, "cabinet_open"); end if;
      if (Evt1 and 16#0040#) /= 0 then Append_Flag (Out_S, "manual_shutdown"); end if;
      if (Evt1 and 16#0080#) /= 0 then Append_Flag (Out_S, "over_temp"); end if;
      if (Evt1 and 16#0100#) /= 0 then Append_Flag (Out_S, "over_frequency"); end if;
      if (Evt1 and 16#0200#) /= 0 then Append_Flag (Out_S, "under_frequency"); end if;
      if (Evt1 and 16#0400#) /= 0 then Append_Flag (Out_S, "ac_over_voltage"); end if;
      if (Evt1 and 16#0800#) /= 0 then Append_Flag (Out_S, "ac_under_voltage"); end if;
      if (Evt1 and 16#1000#) /= 0 then Append_Flag (Out_S, "blown_string_fuse"); end if;
      if (Evt1 and 16#2000#) /= 0 then Append_Flag (Out_S, "under_temp"); end if;
      if (Evt1 and 16#4000#) /= 0 then Append_Flag (Out_S, "memory_loss"); end if;
      if (Evt1 and 16#8000#) /= 0 then Append_Flag (Out_S, "hw_test_failure"); end if;
      if (Evt1 and 16#FFFF_0000#) /= 0 then
         Append_Flag (Out_S, "evt:" & Hex_U32 (Evt1));
      end if;
      if Vnd1 /= 0 then
         Append_Flag (Out_S, "vendor:" & Hex_U32 (Vnd1));
      end if;
      if Length (Out_S) = 0 then
         return Hex_U32 (Evt1);
      end if;
      return To_String (Out_S);
   end Decode_Inv_Event_Flags;

   function Decode_MPPT_Event_Flags (Mask : Interfaces.Unsigned_32) return String is
      Out_S : Unbounded_String;
   begin
      if (Mask and 16#0001#) /= 0 then Append_Flag (Out_S, "ground_fault"); end if;
      if (Mask and 16#0002#) /= 0 then Append_Flag (Out_S, "input_over_voltage"); end if;
      if (Mask and 16#0008#) /= 0 then Append_Flag (Out_S, "dc_disconnect"); end if;
      if (Mask and 16#0020#) /= 0 then Append_Flag (Out_S, "cabinet_open"); end if;
      if (Mask and 16#0040#) /= 0 then Append_Flag (Out_S, "manual_shutdown"); end if;
      if (Mask and 16#0080#) /= 0 then Append_Flag (Out_S, "over_temp"); end if;
      if (Mask and 16#0100#) /= 0 then Append_Flag (Out_S, "over_frequency"); end if;
      if (Mask and 16#0200#) /= 0 then Append_Flag (Out_S, "under_frequency"); end if;
      if (Mask and 16#0400#) /= 0 then Append_Flag (Out_S, "ac_over_voltage"); end if;
      if (Mask and 16#0800#) /= 0 then Append_Flag (Out_S, "ac_under_voltage"); end if;
      if (Mask and 16#1000#) /= 0 then Append_Flag (Out_S, "blown_string_fuse"); end if;
      if (Mask and 16#2000#) /= 0 then Append_Flag (Out_S, "under_temp"); end if;
      if (Mask and 16#4000#) /= 0 then Append_Flag (Out_S, "memory_loss"); end if;
      if (Mask and 16#8000#) /= 0 then Append_Flag (Out_S, "hw_test_failure"); end if;
      if (Mask and 16#FFFF_0000#) /= 0 or else Length (Out_S) = 0 then
         Append_Flag (Out_S, Hex_U32 (Mask));
      end if;
      return To_String (Out_S);
   end Decode_MPPT_Event_Flags;

   function Decode_Bat_Event_Flags (Mask : Interfaces.Unsigned_32) return String is
      Out_S : Unbounded_String;
   begin
      if Mask = 0 then
         return "battery";
      end if;
      if (Mask and 16#0001#) /= 0 then Append_Flag (Out_S, "comm_error"); end if;
      if (Mask and 16#0002#) /= 0 then Append_Flag (Out_S, "over_temp"); end if;
      if (Mask and 16#0004#) /= 0 then Append_Flag (Out_S, "over_voltage"); end if;
      if (Mask and 16#0008#) /= 0 then Append_Flag (Out_S, "under_voltage"); end if;
      if (Mask and 16#0010#) /= 0 then Append_Flag (Out_S, "over_current"); end if;
      if (Mask and 16#0020#) /= 0 then Append_Flag (Out_S, "under_temp"); end if;
      if (Mask and 16#0040#) /= 0 then Append_Flag (Out_S, "cell_imbalance"); end if;
      if (Mask and 16#0080#) /= 0 then Append_Flag (Out_S, "contactor_error"); end if;
      if (Mask and 16#0100#) /= 0 then Append_Flag (Out_S, "fan_error"); end if;
      if (Mask and 16#0200#) /= 0 then Append_Flag (Out_S, "ground_fault"); end if;
      if (Mask and 16#0400#) /= 0 then Append_Flag (Out_S, "isolation_fault"); end if;
      if (Mask and 16#FFFF_F800#) /= 0 or else Length (Out_S) = 0 then
         Append_Flag (Out_S, Hex_U32 (Mask));
      end if;
      return To_String (Out_S);
   end Decode_Bat_Event_Flags;

   function Decode_Meter_Event_Flags (Mask : Interfaces.Unsigned_32) return String is
      Out_S : Unbounded_String;
   begin
      if (Mask and 16#0004#) /= 0 then Append_Flag (Out_S, "power_failure"); end if;
      if (Mask and 16#0008#) /= 0 then Append_Flag (Out_S, "under_voltage"); end if;
      if (Mask and 16#0010#) /= 0 then Append_Flag (Out_S, "low_pf"); end if;
      if (Mask and 16#0020#) /= 0 then Append_Flag (Out_S, "over_current"); end if;
      if (Mask and 16#0040#) /= 0 then Append_Flag (Out_S, "over_voltage"); end if;
      if (Mask and 16#0080#) /= 0 then Append_Flag (Out_S, "missing_sensor"); end if;
      if (Mask and 16#FF00#) /= 0 then Append_Flag (Out_S, "oem_event"); end if;
      if (Mask and 16#FFFF_0003#) /= 0 or else Length (Out_S) = 0 then
         Append_Flag (Out_S, Hex_U32 (Mask));
      end if;
      return To_String (Out_S);
   end Decode_Meter_Event_Flags;

   function Trim_I64 (V : Interfaces.Integer_64) return String is
     (Ada.Strings.Fixed.Trim (V'Image, Ada.Strings.Both));

   function Make_UID
     (Source   : String;
      Ts_Ms    : Monitor.Time.Timestamp_Ms;
      Next_Seq : in out Interfaces.Unsigned_64) return Unbounded_String
   is
   begin
      Next_Seq := Next_Seq + 1;
      return To_Unbounded_String
        (Source & "-" & Trim_I64 (Ts_Ms) & "-" & Trim_U64 (Next_Seq));
   end Make_UID;

   procedure Emit_One
     (Emitted : in out Event_Record_Array;
      Count   : in out Natural;
      Ev      : Event_Record)
   is
   begin
      if Count < Emitted'Length then
         Count := Count + 1;
         Emitted (Emitted'First + Count - 1) := Ev;
      end if;
   end Emit_One;

   function Serialize_Trace
     (Trace : Trace_Array;
      Len   : Natural) return Unbounded_String
   is
      Arr : Ada_JSON.JSON_Array := Ada_JSON.Empty_Array;
   begin
      if Len = 0 then
         return Null_Unbounded_String;
      end if;
      for I in 1 .. Len loop
         declare
            Pair : Ada_JSON.JSON_Array := Ada_JSON.Empty_Array;
         begin
            Ada_JSON.Append (Pair, Ada_JSON.Create (Ada_JSON.Int_64 (Trace (I).Ts_Ms)));
            Ada_JSON.Append
              (Pair,
               Ada_JSON.Create
                 (Long_Float'Rounding (Long_Float (Trace (I).Value) * 1000.0) / 1000.0));
            Ada_JSON.Append (Arr, Ada_JSON.Create (Pair));
         end;
      end loop;
      return Ada_JSON.Write (Ada_JSON.Create (Arr), Compact => True);
   end Serialize_Trace;

   procedure Push_Pre
     (Ch    : in out Analog_Channel;
      Ts_Ms : Monitor.Time.Timestamp_Ms;
      Val   : Float)
   is
   begin
      Ch.Pre_Buf (Ch.Pre_Head) := (Ts_Ms => Ts_Ms, Value => Val);
      Ch.Pre_Head := (Ch.Pre_Head + 1) mod Pre_Trigger_Points;
      if Ch.Pre_Count < Pre_Trigger_Points then
         Ch.Pre_Count := Ch.Pre_Count + 1;
      end if;
   end Push_Pre;

   procedure Load_Pre_Into_Trace (Ch : in out Analog_Channel) is
      Start_Idx : Natural;
   begin
      Ch.Trace_Len := 0;
      if Ch.Pre_Count = 0 then
         return;
      end if;
      Start_Idx := (Ch.Pre_Head + Pre_Trigger_Points - Ch.Pre_Count) mod Pre_Trigger_Points;
      for I in 0 .. Ch.Pre_Count - 1 loop
         if Ch.Trace_Len < Max_Trace_Points then
            Ch.Trace_Len := Ch.Trace_Len + 1;
            Ch.Trace (Ch.Trace_Len) := Ch.Pre_Buf ((Start_Idx + I) mod Pre_Trigger_Points);
         end if;
      end loop;
   end Load_Pre_Into_Trace;

   procedure Append_Trace
     (Ch         : in out Analog_Channel;
      Ts_Ms      : Monitor.Time.Timestamp_Ms;
      Val        : Float;
      Max_Allowed : Positive)
   is
   begin
      if Ch.Trace_Len < Max_Allowed and then Ch.Trace_Len < Max_Trace_Points then
         Ch.Trace_Len := Ch.Trace_Len + 1;
         Ch.Trace (Ch.Trace_Len) := (Ts_Ms => Ts_Ms, Value => Val);
      end if;
   end Append_Trace;

   procedure Eval_Analog
     (Ch          : in out Analog_Channel;
      Next_Seq    : in out Interfaces.Unsigned_64;
      Source      : String;
      Event_Type  : String;
      Channel     : String;
      Unit        : String;
      Val         : Float;
      Ts_Ms       : Monitor.Time.Timestamp_Ms;
      Now_M       : Interfaces.Integer_64;
      Is_High     : Boolean;
      Trig_Thr    : Float;
      Clear_Thr   : Float;
      Crit_Thr    : Float;
      Post_Points : Positive;
      Emitted     : in out Event_Record_Array;
      Count       : in out Natural)
   is
      function Is_Triggered return Boolean is
        (if Is_High then Val > Trig_Thr else Val < Trig_Thr);

      function Is_Cleared return Boolean is
        (if Is_High then Val <= Clear_Thr else Val >= Clear_Thr);

      function Is_Critical return Boolean is
        (if Is_High then Val >= Crit_Thr else Val <= Crit_Thr);

      function Is_More_Extreme (New_V, Old_V : Float) return Boolean is
        (if Is_High then New_V > Old_V else New_V < Old_V);

      Cap_During : constant Positive :=
        (if Post_Points < Max_Trace_Points then Max_Trace_Points - Post_Points else 1);
   begin
      if not Val'Valid then
         return;
      end if;

      case Ch.State is
         when Idle =>
            if Is_Triggered then
               Load_Pre_Into_Trace (Ch);
               Append_Trace (Ch, Ts_Ms, Val, Cap_During);
               Ch.Start_M := Now_M;
               Ch.State   := Active;
               Ch.Ev :=
                 (Event_UID     => Make_UID (Source, Ts_Ms, Next_Seq),
                  Start_Ts_Ms   => Ts_Ms,
                  End_Ts_Ms     => 0,
                  Duration_Ms   => 0,
                  Source        => To_Unbounded_String (Source),
                  Event_Type    => To_Unbounded_String (Event_Type),
                  Channel       => To_Unbounded_String (Channel),
                  Severity      => To_Unbounded_String
                                     (if Is_Critical then "critical" else "warning"),
                  Threshold     => Trig_Thr,
                  Trigger_Value => Val,
                  Peak_Value    => Val,
                  Peak_Ts_Ms    => Ts_Ms,
                  Unit          => To_Unbounded_String (Unit),
                  Active        => True,
                  Trace_JSON    => Null_Unbounded_String);
               Emit_One (Emitted, Count, Ch.Ev);
            end if;
            Push_Pre (Ch, Ts_Ms, Val);

         when Active =>
            Append_Trace (Ch, Ts_Ms, Val, Cap_During);
            if Is_More_Extreme (Val, Ch.Ev.Peak_Value) then
               Ch.Ev.Peak_Value := Val;
               Ch.Ev.Peak_Ts_Ms := Ts_Ms;
            end if;
            if Is_Critical and then To_String (Ch.Ev.Severity) /= "critical" then
               Ch.Ev.Severity    := To_Unbounded_String ("critical");
               Ch.Ev.Duration_Ms := Interfaces.Integer_64'Max (0, Now_M - Ch.Start_M);
               Emit_One (Emitted, Count, Ch.Ev);
            end if;

            if Is_Cleared then
               Ch.Ev.End_Ts_Ms   := Ts_Ms;
               Ch.Ev.Duration_Ms := Interfaces.Integer_64'Max (0, Now_M - Ch.Start_M);
               Ch.Ev.Active      := False;
               Ch.Ev.Trace_JSON  := Null_Unbounded_String;
               Emit_One (Emitted, Count, Ch.Ev);
               Ch.Post_Remaining := Post_Points;
               Ch.State          := Post_Trigger;
            end if;
            Push_Pre (Ch, Ts_Ms, Val);

         when Post_Trigger =>
            if Is_Triggered then
               --  Finalize pending event trace before starting the new event
               Ch.Ev.Trace_JSON := Serialize_Trace (Ch.Trace, Ch.Trace_Len);
               Emit_One (Emitted, Count, Ch.Ev);
               Ch.State := Idle;
               Ch.Trace_Len := 0;
               --  Recursively open the new event with the up-to-date pre-trigger ring
               Load_Pre_Into_Trace (Ch);
               Append_Trace (Ch, Ts_Ms, Val, Cap_During);
               Ch.Start_M := Now_M;
               Ch.State   := Active;
               Ch.Ev :=
                 (Event_UID     => Make_UID (Source, Ts_Ms, Next_Seq),
                  Start_Ts_Ms   => Ts_Ms,
                  End_Ts_Ms     => 0,
                  Duration_Ms   => 0,
                  Source        => To_Unbounded_String (Source),
                  Event_Type    => To_Unbounded_String (Event_Type),
                  Channel       => To_Unbounded_String (Channel),
                  Severity      => To_Unbounded_String
                                     (if Is_Critical then "critical" else "warning"),
                  Threshold     => Trig_Thr,
                  Trigger_Value => Val,
                  Peak_Value    => Val,
                  Peak_Ts_Ms    => Ts_Ms,
                  Unit          => To_Unbounded_String (Unit),
                  Active        => True,
                  Trace_JSON    => Null_Unbounded_String);
               Emit_One (Emitted, Count, Ch.Ev);
            else
               Append_Trace (Ch, Ts_Ms, Val, Max_Trace_Points);
               if Ch.Post_Remaining > 1 then
                  Ch.Post_Remaining := Ch.Post_Remaining - 1;
               else
                  Ch.Ev.Trace_JSON := Serialize_Trace (Ch.Trace, Ch.Trace_Len);
                  Emit_One (Emitted, Count, Ch.Ev);
                  Ch.State          := Idle;
                  Ch.Trace_Len      := 0;
                  Ch.Post_Remaining := 0;
               end if;
            end if;
            Push_Pre (Ch, Ts_Ms, Val);
      end case;
   end Eval_Analog;

   procedure Eval_Discrete
     (Ch         : in out Discrete_Channel;
      Next_Seq   : in out Interfaces.Unsigned_64;
      Source     : String;
      Event_Type : String;
      Channel    : String;
      Severity   : String;
      Cond       : Boolean;
      Ts_Ms      : Monitor.Time.Timestamp_Ms;
      Now_M      : Interfaces.Integer_64;
      Emitted    : in out Event_Record_Array;
      Count      : in out Natural)
   is
   begin
      if Cond and then not Ch.Active then
         Ch.Active  := True;
         Ch.Start_M := Now_M;
         Ch.Ev :=
           (Event_UID     => Make_UID (Source, Ts_Ms, Next_Seq),
            Start_Ts_Ms   => Ts_Ms,
            End_Ts_Ms     => 0,
            Duration_Ms   => 0,
            Source        => To_Unbounded_String (Source),
            Event_Type    => To_Unbounded_String (Event_Type),
            Channel       => To_Unbounded_String (Channel),
            Severity      => To_Unbounded_String (Severity),
            Threshold     => 0.0,
            Trigger_Value => 1.0,
            Peak_Value    => 1.0,
            Peak_Ts_Ms    => Ts_Ms,
            Unit          => Null_Unbounded_String,
            Active        => True,
            Trace_JSON    => Null_Unbounded_String);
         Emit_One (Emitted, Count, Ch.Ev);
      elsif (not Cond) and then Ch.Active then
         Ch.Active         := False;
         Ch.Ev.End_Ts_Ms   := Ts_Ms;
         Ch.Ev.Duration_Ms := Interfaces.Integer_64'Max (0, Now_M - Ch.Start_M);
         Ch.Ev.Active      := False;
         Emit_One (Emitted, Count, Ch.Ev);
      end if;
   end Eval_Discrete;

   procedure Eval_Bitfield
     (Ch         : in out Bitfield_Channel;
      Next_Seq   : in out Interfaces.Unsigned_64;
      Source     : String;
      Event_Type : String;
      Channel    : String;
      Severity   : String;
      Mask       : Interfaces.Unsigned_32;
      Ts_Ms      : Monitor.Time.Timestamp_Ms;
      Now_M      : Interfaces.Integer_64;
      Emitted    : in out Event_Record_Array;
      Count      : in out Natural)
   is
   begin
      if Mask /= 0 and then not Ch.Active then
         Ch.Active  := True;
         Ch.Mask    := Mask;
         Ch.Start_M := Now_M;
         Ch.Ev :=
           (Event_UID     => Make_UID (Source, Ts_Ms, Next_Seq),
            Start_Ts_Ms   => Ts_Ms,
            End_Ts_Ms     => 0,
            Duration_Ms   => 0,
            Source        => To_Unbounded_String (Source),
            Event_Type    => To_Unbounded_String (Event_Type),
            Channel       => To_Unbounded_String (Channel),
            Severity      => To_Unbounded_String (Severity),
            Threshold     => 0.0,
            Trigger_Value => Float (Mask),
            Peak_Value    => Float (Mask),
            Peak_Ts_Ms    => Ts_Ms,
            Unit          => Null_Unbounded_String,
            Active        => True,
            Trace_JSON    => Null_Unbounded_String);
         Emit_One (Emitted, Count, Ch.Ev);
      elsif Mask /= 0 and then Ch.Active and then Mask /= Ch.Mask then
         Ch.Mask           := Ch.Mask or Mask;
         Ch.Ev.Channel     := To_Unbounded_String (Channel);
         Ch.Ev.Peak_Value  := Float (Ch.Mask);
         Ch.Ev.Peak_Ts_Ms  := Ts_Ms;
         Ch.Ev.Duration_Ms := Interfaces.Integer_64'Max (0, Now_M - Ch.Start_M);
         Emit_One (Emitted, Count, Ch.Ev);
      elsif Mask = 0 and then Ch.Active then
         Ch.Active         := False;
         Ch.Mask           := 0;
         Ch.Ev.End_Ts_Ms   := Ts_Ms;
         Ch.Ev.Duration_Ms := Interfaces.Integer_64'Max (0, Now_M - Ch.Start_M);
         Ch.Ev.Active      := False;
         Emit_One (Emitted, Count, Ch.Ev);
      end if;
   end Eval_Bitfield;

   procedure Flush_Bitfield
     (Ch      : in out Bitfield_Channel;
      Now_Ts  : Monitor.Time.Timestamp_Ms;
      Now_M   : Interfaces.Integer_64;
      Emitted : in out Event_Record_Array;
      Count   : in out Natural)
   is
   begin
      if Ch.Active then
         Ch.Active         := False;
         Ch.Mask           := 0;
         Ch.Ev.End_Ts_Ms   := Now_Ts;
         Ch.Ev.Duration_Ms := Interfaces.Integer_64'Max (0, Now_M - Ch.Start_M);
         Ch.Ev.Active      := False;
         Emit_One (Emitted, Count, Ch.Ev);
      end if;
   end Flush_Bitfield;

   procedure Flush_Analog
     (Ch      : in out Analog_Channel;
      Now_Ts  : Monitor.Time.Timestamp_Ms;
      Now_M   : Interfaces.Integer_64;
      Emitted : in out Event_Record_Array;
      Count   : in out Natural)
   is
   begin
      case Ch.State is
         when Idle =>
            null;
         when Active =>
            Ch.Ev.End_Ts_Ms   := Now_Ts;
            Ch.Ev.Duration_Ms := Interfaces.Integer_64'Max (0, Now_M - Ch.Start_M);
            Ch.Ev.Active      := False;
            Ch.Ev.Trace_JSON  := Serialize_Trace (Ch.Trace, Ch.Trace_Len);
            Emit_One (Emitted, Count, Ch.Ev);
            Ch.State          := Idle;
            Ch.Trace_Len      := 0;
            Ch.Post_Remaining := 0;
         when Post_Trigger =>
            Ch.Ev.Trace_JSON := Serialize_Trace (Ch.Trace, Ch.Trace_Len);
            Emit_One (Emitted, Count, Ch.Ev);
            Ch.State          := Idle;
            Ch.Trace_Len      := 0;
            Ch.Post_Remaining := 0;
      end case;
   end Flush_Analog;

   procedure Flush_Discrete
     (Ch      : in out Discrete_Channel;
      Now_Ts  : Monitor.Time.Timestamp_Ms;
      Now_M   : Interfaces.Integer_64;
      Emitted : in out Event_Record_Array;
      Count   : in out Natural)
   is
   begin
      if Ch.Active then
         Ch.Active         := False;
         Ch.Ev.End_Ts_Ms   := Now_Ts;
         Ch.Ev.Duration_Ms := Interfaces.Integer_64'Max (0, Now_M - Ch.Start_M);
         Ch.Ev.Active      := False;
         Emit_One (Emitted, Count, Ch.Ev);
      end if;
   end Flush_Discrete;

   ----------
   -- Init --
   ----------

   procedure Init
     (R           : out KSEM_Recorder;
      Thresholds  : Event_Thresholds;
      Post_Points : Positive := 15)
   is
   begin
      R := (Cfg         => Thresholds,
            Post_Points => Post_Points,
            others      => <>);
   end Init;

   procedure Init
     (R            : out Inverter_Recorder;
      Thresholds   : Event_Thresholds;
      Monitor_Grid : Boolean;
      Post_Points  : Positive := 5)
   is
   begin
      R := (Cfg          => Thresholds,
            Monitor_Grid => Monitor_Grid,
            Post_Points  => Post_Points,
            others       => <>);
   end Init;

   ------------------
   -- Process_KSEM --
   ------------------

   procedure Process_KSEM
     (R       : in out KSEM_Recorder;
      Raw     : KSEM_Sample;
      Now_M   : Interfaces.Integer_64;
      Emitted : out Event_Record_Array;
      Count   : out Natural)
   is
      V_High_Crit : constant Float := Float'Max (264.5, R.Cfg.Voltage_High_V + 11.5);
      V_Low_Crit  : constant Float := Float'Min (184.0, R.Cfg.Voltage_Low_V - 23.0);
      F_High_Crit : constant Float := Float'Max (50.50, R.Cfg.Freq_High_Hz + 0.30);
      F_Low_Crit  : constant Float := Float'Min (49.50, R.Cfg.Freq_Low_Hz - 0.30);
   begin
      Count := 0;
      if not Raw.Valid then
         return;
      end if;

      --  Per-phase over-voltage (EN 50160: +10% = 253 V, hysteresis 2 V)
      if Raw.L1.Voltage_V > 1.0 then
         Eval_Analog (R.OV_L1, R.Next_Seq, "ksem", "over_voltage", "L1", "V",
                      Raw.L1.Voltage_V, Raw.Ts_Ms, Now_M, True,
                      R.Cfg.Voltage_High_V, R.Cfg.Voltage_High_V - 2.0, V_High_Crit,
                      R.Post_Points, Emitted, Count);
         Eval_Analog (R.UV_L1, R.Next_Seq, "ksem", "under_voltage", "L1", "V",
                      Raw.L1.Voltage_V, Raw.Ts_Ms, Now_M, False,
                      R.Cfg.Voltage_Low_V, R.Cfg.Voltage_Low_V + 2.0, V_Low_Crit,
                      R.Post_Points, Emitted, Count);
      end if;

      if Raw.L2.Voltage_V > 1.0 then
         Eval_Analog (R.OV_L2, R.Next_Seq, "ksem", "over_voltage", "L2", "V",
                      Raw.L2.Voltage_V, Raw.Ts_Ms, Now_M, True,
                      R.Cfg.Voltage_High_V, R.Cfg.Voltage_High_V - 2.0, V_High_Crit,
                      R.Post_Points, Emitted, Count);
         Eval_Analog (R.UV_L2, R.Next_Seq, "ksem", "under_voltage", "L2", "V",
                      Raw.L2.Voltage_V, Raw.Ts_Ms, Now_M, False,
                      R.Cfg.Voltage_Low_V, R.Cfg.Voltage_Low_V + 2.0, V_Low_Crit,
                      R.Post_Points, Emitted, Count);
      end if;

      if Raw.L3.Voltage_V > 1.0 then
         Eval_Analog (R.OV_L3, R.Next_Seq, "ksem", "over_voltage", "L3", "V",
                      Raw.L3.Voltage_V, Raw.Ts_Ms, Now_M, True,
                      R.Cfg.Voltage_High_V, R.Cfg.Voltage_High_V - 2.0, V_High_Crit,
                      R.Post_Points, Emitted, Count);
         Eval_Analog (R.UV_L3, R.Next_Seq, "ksem", "under_voltage", "L3", "V",
                      Raw.L3.Voltage_V, Raw.Ts_Ms, Now_M, False,
                      R.Cfg.Voltage_Low_V, R.Cfg.Voltage_Low_V + 2.0, V_Low_Crit,
                      R.Post_Points, Emitted, Count);
      end if;

      --  Voltage unbalance across L1/L2/L3
      declare
         V1 : constant Float := Raw.L1.Voltage_V;
         V2 : constant Float := Raw.L2.Voltage_V;
         V3 : constant Float := Raw.L3.Voltage_V;
         V_Mean : constant Float := (V1 + V2 + V3) / 3.0;
      begin
         if V1'Valid and then V2'Valid and then V3'Valid and then V_Mean > 100.0 then
            declare
               Max_Dev : constant Float :=
                 Float'Max (abs (V1 - V_Mean),
                            Float'Max (abs (V2 - V_Mean), abs (V3 - V_Mean)));
               Unbal_Pct : constant Float := 100.0 * Max_Dev / V_Mean;
            begin
               Eval_Analog (R.Unbal, R.Next_Seq, "ksem", "voltage_unbalance", "grid", "%",
                            Unbal_Pct, Raw.Ts_Ms, Now_M, True,
                            R.Cfg.Voltage_Unbalance_Pct,
                            Float'Max (0.0, R.Cfg.Voltage_Unbalance_Pct - 0.5),
                            R.Cfg.Voltage_Unbalance_Pct * 2.0,
                            R.Post_Points, Emitted, Count);
            end;
         end if;
      end;

      --  Grid frequency deviations (VDE-AR-N 4105: 49.80..50.20 Hz, hysteresis 0.03 Hz)
      if Raw.Frequency_Hz > 1.0 then
         Eval_Analog (R.OF_Grid, R.Next_Seq, "ksem", "over_frequency", "grid", "Hz",
                      Raw.Frequency_Hz, Raw.Ts_Ms, Now_M, True,
                      R.Cfg.Freq_High_Hz, R.Cfg.Freq_High_Hz - 0.03, F_High_Crit,
                      R.Post_Points, Emitted, Count);
         Eval_Analog (R.UF_Grid, R.Next_Seq, "ksem", "under_frequency", "grid", "Hz",
                      Raw.Frequency_Hz, Raw.Ts_Ms, Now_M, False,
                      R.Cfg.Freq_Low_Hz, R.Cfg.Freq_Low_Hz + 0.03, F_Low_Crit,
                      R.Post_Points, Emitted, Count);
      end if;

      --  Hardware SunSpec Model 203 meter event bitfield
      Eval_Bitfield
        (R.Meter_Evt, R.Next_Seq, "ksem", "sunspec_meter_event",
         (if Raw.Meter_Events /= 0 then Decode_Meter_Event_Flags (Raw.Meter_Events) else ""),
         "warning", Raw.Meter_Events, Raw.Ts_Ms, Now_M, Emitted, Count);

      --  Demo waveform recorder on raw L1-N voltage (captures pre/during/post samples)
      if Raw.L1.Voltage_V > 1.0 then
         declare
            Cap_During : constant Positive :=
              (if R.Post_Points < Max_Trace_Points then Max_Trace_Points - R.Post_Points else 1);
         begin
            case R.Demo.State is
               when Idle =>
                  if R.Demo_Remaining > 0 then
                     Load_Pre_Into_Trace (R.Demo);
                     Append_Trace (R.Demo, Raw.Ts_Ms, Raw.L1.Voltage_V, Cap_During);
                     R.Demo.Start_M := Now_M;
                     R.Demo.State   := Active;
                     R.Demo.Ev :=
                       (Event_UID     => Make_UID ("demo", Raw.Ts_Ms, R.Next_Seq),
                        Start_Ts_Ms   => Raw.Ts_Ms,
                        End_Ts_Ms     => 0,
                        Duration_Ms   => 0,
                        Source        => To_Unbounded_String ("ksem"),
                        Event_Type    => To_Unbounded_String ("demo_capture"),
                        Channel       => To_Unbounded_String ("L1"),
                        Severity      => To_Unbounded_String ("warning"),
                        Threshold     => 230.0,
                        Trigger_Value => Raw.L1.Voltage_V,
                        Peak_Value    => Raw.L1.Voltage_V,
                        Peak_Ts_Ms    => Raw.Ts_Ms,
                        Unit          => To_Unbounded_String ("V"),
                        Active        => True,
                        Trace_JSON    => Null_Unbounded_String);
                     R.Demo_Remaining := R.Demo_Remaining - 1;
                     Emit_One (Emitted, Count, R.Demo.Ev);
                  end if;

               when Active =>
                  Append_Trace (R.Demo, Raw.Ts_Ms, Raw.L1.Voltage_V, Cap_During);
                  if Raw.L1.Voltage_V > R.Demo.Ev.Peak_Value then
                     R.Demo.Ev.Peak_Value := Raw.L1.Voltage_V;
                     R.Demo.Ev.Peak_Ts_Ms := Raw.Ts_Ms;
                  end if;
                  if R.Demo_Remaining > 0 then
                     R.Demo_Remaining := R.Demo_Remaining - 1;
                  end if;
                  if R.Demo_Remaining = 0 then
                     R.Demo.Ev.End_Ts_Ms   := Raw.Ts_Ms;
                     R.Demo.Ev.Duration_Ms := Interfaces.Integer_64'Max (0, Now_M - R.Demo.Start_M);
                     R.Demo.Ev.Active      := False;
                     R.Demo.Ev.Trace_JSON  := Null_Unbounded_String;
                     Emit_One (Emitted, Count, R.Demo.Ev);
                     R.Demo.Post_Remaining := R.Post_Points;
                     R.Demo.State          := Post_Trigger;
                  end if;

               when Post_Trigger =>
                  Append_Trace (R.Demo, Raw.Ts_Ms, Raw.L1.Voltage_V, Max_Trace_Points);
                  if R.Demo.Post_Remaining > 1 then
                     R.Demo.Post_Remaining := R.Demo.Post_Remaining - 1;
                  else
                     R.Demo.Ev.Trace_JSON := Serialize_Trace (R.Demo.Trace, R.Demo.Trace_Len);
                     Emit_One (Emitted, Count, R.Demo.Ev);
                     R.Demo.State          := Idle;
                     R.Demo.Trace_Len      := 0;
                     R.Demo.Post_Remaining := 0;
                  end if;
            end case;
            Push_Pre (R.Demo, Raw.Ts_Ms, Raw.L1.Voltage_V);
         end;
      end if;
   end Process_KSEM;

   ----------------------
   -- Process_Inverter --
   ----------------------

   procedure Process_Inverter
     (R       : in out Inverter_Recorder;
      Raw     : Inverter_Sample;
      Now_M   : Interfaces.Integer_64;
      Emitted : out Event_Record_Array;
      Count   : out Natural)
   is
      V_High_Crit : constant Float := Float'Max (264.5, R.Cfg.Voltage_High_V + 11.5);
      V_Low_Crit  : constant Float := Float'Min (184.0, R.Cfg.Voltage_Low_V - 23.0);
      F_High_Crit : constant Float := Float'Max (50.50, R.Cfg.Freq_High_Hz + 0.30);
      F_Low_Crit  : constant Float := Float'Min (49.50, R.Cfg.Freq_Low_Hz - 0.30);
   begin
      Count := 0;
      if not Raw.Valid then
         return;
      end if;

      --  Cabinet & heatsink over-temperature
      if Raw.Cabinet_Temp_C > -40.0 then
         Eval_Analog (R.Temp_Cab, R.Next_Seq, "inverter", "over_temp", "cabinet", "°C",
                      Raw.Cabinet_Temp_C, Raw.Ts_Ms, Now_M, True,
                      R.Cfg.Temp_High_C, R.Cfg.Temp_High_C - 3.0, R.Cfg.Temp_High_C + 10.0,
                      R.Post_Points, Emitted, Count);
      end if;
      if Raw.Heatsink_Temp_C > -40.0 then
         Eval_Analog (R.Temp_HS, R.Next_Seq, "inverter", "over_temp", "heatsink", "°C",
                      Raw.Heatsink_Temp_C, Raw.Ts_Ms, Now_M, True,
                      R.Cfg.Temp_High_C, R.Cfg.Temp_High_C - 3.0, R.Cfg.Temp_High_C + 10.0,
                      R.Post_Points, Emitted, Count);
      end if;

      --  Discrete inverter fault (SunSpec Op_State = 7) & hardware event bitfields
      Eval_Discrete (R.Fault, R.Next_Seq, "inverter", "inverter_fault", "inverter",
                     "critical", Raw.Op_State = 7, Raw.Ts_Ms, Now_M, Emitted, Count);
      declare
         Inv_Mask : constant Interfaces.Unsigned_32 :=
           Raw.Inv_Events_1 or Raw.Inv_Vendor_Evt_1;
         Bat_Mask : constant Interfaces.Unsigned_32 :=
           (if Raw.Has_Storage and then Raw.Bat_Events_1 /= 0 then Raw.Bat_Events_1
            elsif Raw.Has_Storage and then Raw.Bat_Alarm then 1
            else 0);
      begin
         Eval_Bitfield
           (R.Inv_Evt, R.Next_Seq, "inverter", "sunspec_inverter_event",
            (if Inv_Mask /= 0 then Decode_Inv_Event_Flags (Raw.Inv_Events_1, Raw.Inv_Vendor_Evt_1)
             else ""),
            "critical", Inv_Mask, Raw.Ts_Ms, Now_M, Emitted, Count);
         Eval_Bitfield
           (R.MPPT_Evt, R.Next_Seq, "inverter", "sunspec_mppt_event",
            (if Raw.MPPT_Events /= 0 then Decode_MPPT_Event_Flags (Raw.MPPT_Events) else ""),
            "warning", Raw.MPPT_Events, Raw.Ts_Ms, Now_M, Emitted, Count);
         Eval_Bitfield
           (R.Bat_Alarm, R.Next_Seq, "inverter", "battery_alarm",
            (if Raw.Has_Storage and then Raw.Bat_Events_1 /= 0
             then Decode_Bat_Event_Flags (Raw.Bat_Events_1)
             else "battery"),
            "critical", Bat_Mask, Raw.Ts_Ms, Now_M, Emitted, Count);
      end;

      --  Optional grid monitoring when KSEM is disabled
      if R.Monitor_Grid then
         if Raw.AC_Voltage_L1_V > 1.0 then
            Eval_Analog (R.OV_L1, R.Next_Seq, "inverter", "over_voltage", "L1", "V",
                         Raw.AC_Voltage_L1_V, Raw.Ts_Ms, Now_M, True,
                         R.Cfg.Voltage_High_V, R.Cfg.Voltage_High_V - 2.0, V_High_Crit,
                         R.Post_Points, Emitted, Count);
            Eval_Analog (R.UV_L1, R.Next_Seq, "inverter", "under_voltage", "L1", "V",
                         Raw.AC_Voltage_L1_V, Raw.Ts_Ms, Now_M, False,
                         R.Cfg.Voltage_Low_V, R.Cfg.Voltage_Low_V + 2.0, V_Low_Crit,
                         R.Post_Points, Emitted, Count);
         end if;
         if Raw.AC_Voltage_L2_V > 1.0 then
            Eval_Analog (R.OV_L2, R.Next_Seq, "inverter", "over_voltage", "L2", "V",
                         Raw.AC_Voltage_L2_V, Raw.Ts_Ms, Now_M, True,
                         R.Cfg.Voltage_High_V, R.Cfg.Voltage_High_V - 2.0, V_High_Crit,
                         R.Post_Points, Emitted, Count);
            Eval_Analog (R.UV_L2, R.Next_Seq, "inverter", "under_voltage", "L2", "V",
                         Raw.AC_Voltage_L2_V, Raw.Ts_Ms, Now_M, False,
                         R.Cfg.Voltage_Low_V, R.Cfg.Voltage_Low_V + 2.0, V_Low_Crit,
                         R.Post_Points, Emitted, Count);
         end if;
         if Raw.AC_Voltage_L3_V > 1.0 then
            Eval_Analog (R.OV_L3, R.Next_Seq, "inverter", "over_voltage", "L3", "V",
                         Raw.AC_Voltage_L3_V, Raw.Ts_Ms, Now_M, True,
                         R.Cfg.Voltage_High_V, R.Cfg.Voltage_High_V - 2.0, V_High_Crit,
                         R.Post_Points, Emitted, Count);
            Eval_Analog (R.UV_L3, R.Next_Seq, "inverter", "under_voltage", "L3", "V",
                         Raw.AC_Voltage_L3_V, Raw.Ts_Ms, Now_M, False,
                         R.Cfg.Voltage_Low_V, R.Cfg.Voltage_Low_V + 2.0, V_Low_Crit,
                         R.Post_Points, Emitted, Count);
         end if;
         if Raw.AC_Frequency_Hz > 1.0 then
            Eval_Analog (R.OF_Grid, R.Next_Seq, "inverter", "over_frequency", "grid", "Hz",
                         Raw.AC_Frequency_Hz, Raw.Ts_Ms, Now_M, True,
                         R.Cfg.Freq_High_Hz, R.Cfg.Freq_High_Hz - 0.03, F_High_Crit,
                         R.Post_Points, Emitted, Count);
            Eval_Analog (R.UF_Grid, R.Next_Seq, "inverter", "under_frequency", "grid", "Hz",
                         Raw.AC_Frequency_Hz, Raw.Ts_Ms, Now_M, False,
                         R.Cfg.Freq_Low_Hz, R.Cfg.Freq_Low_Hz + 0.03, F_Low_Crit,
                         R.Post_Points, Emitted, Count);
         end if;
      end if;
   end Process_Inverter;

   -----------------------
   -- Notify_Connection --
   -----------------------

   procedure Notify_Connection
     (R         : in out KSEM_Recorder;
      Connected : Boolean;
      Now_Ts    : Monitor.Time.Timestamp_Ms;
      Now_M     : Interfaces.Integer_64;
      Emitted   : out Event_Record_Array;
      Count     : out Natural)
   is
   begin
      Count := 0;
      if Connected then
         R.Was_Conn := True;
         Eval_Discrete (R.Offline, R.Next_Seq, "ksem", "device_offline", "ksem",
                        "critical", False, Now_Ts, Now_M, Emitted, Count);
      elsif R.Was_Conn then
         Eval_Discrete (R.Offline, R.Next_Seq, "ksem", "device_offline", "ksem",
                        "critical", True, Now_Ts, Now_M, Emitted, Count);
      end if;
   end Notify_Connection;

   procedure Notify_Connection
     (R         : in out Inverter_Recorder;
      Connected : Boolean;
      Now_Ts    : Monitor.Time.Timestamp_Ms;
      Now_M     : Interfaces.Integer_64;
      Emitted   : out Event_Record_Array;
      Count     : out Natural)
   is
   begin
      Count := 0;
      if Connected then
         R.Was_Conn := True;
         Eval_Discrete (R.Offline, R.Next_Seq, "inverter", "device_offline", "inverter",
                        "critical", False, Now_Ts, Now_M, Emitted, Count);
      elsif R.Was_Conn then
         Eval_Discrete (R.Offline, R.Next_Seq, "inverter", "device_offline", "inverter",
                        "critical", True, Now_Ts, Now_M, Emitted, Count);
      end if;
   end Notify_Connection;

   ---------------
   -- Flush_All --
   ---------------

   procedure Flush_All
     (R       : in out KSEM_Recorder;
      Now_Ts  : Monitor.Time.Timestamp_Ms;
      Now_M   : Interfaces.Integer_64;
      Emitted : out Event_Record_Array;
      Count   : out Natural)
   is
   begin
      Count := 0;
      Flush_Analog (R.OV_L1, Now_Ts, Now_M, Emitted, Count);
      Flush_Analog (R.OV_L2, Now_Ts, Now_M, Emitted, Count);
      Flush_Analog (R.OV_L3, Now_Ts, Now_M, Emitted, Count);
      Flush_Analog (R.UV_L1, Now_Ts, Now_M, Emitted, Count);
      Flush_Analog (R.UV_L2, Now_Ts, Now_M, Emitted, Count);
      Flush_Analog (R.UV_L3, Now_Ts, Now_M, Emitted, Count);
      Flush_Analog (R.Unbal, Now_Ts, Now_M, Emitted, Count);
      Flush_Analog (R.OF_Grid, Now_Ts, Now_M, Emitted, Count);
      Flush_Analog (R.UF_Grid, Now_Ts, Now_M, Emitted, Count);
      Flush_Analog (R.Demo, Now_Ts, Now_M, Emitted, Count);
      Flush_Bitfield (R.Meter_Evt, Now_Ts, Now_M, Emitted, Count);
      Flush_Discrete (R.Offline, Now_Ts, Now_M, Emitted, Count);
   end Flush_All;

   procedure Flush_All
     (R       : in out Inverter_Recorder;
      Now_Ts  : Monitor.Time.Timestamp_Ms;
      Now_M   : Interfaces.Integer_64;
      Emitted : out Event_Record_Array;
      Count   : out Natural)
   is
   begin
      Count := 0;
      Flush_Analog (R.Temp_Cab, Now_Ts, Now_M, Emitted, Count);
      Flush_Analog (R.Temp_HS, Now_Ts, Now_M, Emitted, Count);
      Flush_Analog (R.OV_L1, Now_Ts, Now_M, Emitted, Count);
      Flush_Analog (R.OV_L2, Now_Ts, Now_M, Emitted, Count);
      Flush_Analog (R.OV_L3, Now_Ts, Now_M, Emitted, Count);
      Flush_Analog (R.UV_L1, Now_Ts, Now_M, Emitted, Count);
      Flush_Analog (R.UV_L2, Now_Ts, Now_M, Emitted, Count);
      Flush_Analog (R.UV_L3, Now_Ts, Now_M, Emitted, Count);
      Flush_Analog (R.OF_Grid, Now_Ts, Now_M, Emitted, Count);
      Flush_Analog (R.UF_Grid, Now_Ts, Now_M, Emitted, Count);
      Flush_Discrete (R.Fault, Now_Ts, Now_M, Emitted, Count);
      Flush_Bitfield (R.Inv_Evt, Now_Ts, Now_M, Emitted, Count);
      Flush_Bitfield (R.MPPT_Evt, Now_Ts, Now_M, Emitted, Count);
      Flush_Bitfield (R.Bat_Alarm, Now_Ts, Now_M, Emitted, Count);
      Flush_Discrete (R.Offline, Now_Ts, Now_M, Emitted, Count);
   end Flush_All;

   ------------------
   -- Active_Count --
   ------------------

   function Active_Count (R : KSEM_Recorder) return Natural is
      N : Natural := 0;
   begin
      if R.OV_L1.State = Active then N := N + 1; end if;
      if R.OV_L2.State = Active then N := N + 1; end if;
      if R.OV_L3.State = Active then N := N + 1; end if;
      if R.UV_L1.State = Active then N := N + 1; end if;
      if R.UV_L2.State = Active then N := N + 1; end if;
      if R.UV_L3.State = Active then N := N + 1; end if;
      if R.Unbal.State = Active then N := N + 1; end if;
      if R.OF_Grid.State = Active then N := N + 1; end if;
      if R.UF_Grid.State = Active then N := N + 1; end if;
      if R.Demo.State = Active then N := N + 1; end if;
      if R.Meter_Evt.Active then N := N + 1; end if;
      if R.Offline.Active then N := N + 1; end if;
      return N;
   end Active_Count;

   ------------------
   -- Trigger_Demo --
   ------------------

   procedure Trigger_Demo
     (R              : in out KSEM_Recorder;
      Duration_Ticks : Positive := 10)
   is
   begin
      if R.Demo.State = Idle and then R.Demo_Remaining = 0 then
         R.Demo_Remaining := Duration_Ticks;
      end if;
   end Trigger_Demo;

   -------------------------------
   -- Make_Synthetic_Demo_Event --
   -------------------------------

   function Make_Synthetic_Demo_Event
     (Now_Ts : Monitor.Time.Timestamp_Ms) return Event_Record
   is
      Trace : Trace_Array := [others => <>];
      Start : constant Monitor.Time.Timestamp_Ms := Now_Ts - 2_000;
      Base  : constant Monitor.Time.Timestamp_Ms := Now_Ts - 5_000;
      V     : Float;
      Peak  : Float := 230.0;
      Pk_Ts : Monitor.Time.Timestamp_Ms := Start;
      Ts    : Monitor.Time.Timestamp_Ms;
   begin
      for I in 1 .. 40 loop
         Ts := Base + Interfaces.Integer_64 (I - 1) * 200;
         if I <= 15 then
            V := 230.0 + Float ((I mod 3) - 1) * 0.25;
         elsif I <= 25 then
            case I is
               when 16 => V := 238.4;
               when 17 => V := 248.9;
               when 18 => V := 254.2;
               when 19 => V := 255.8;
               when 20 => V := 254.7;
               when 21 => V := 253.9;
               when 22 => V := 251.5;
               when 23 => V := 245.2;
               when 24 => V := 236.8;
               when others => V := 231.4;
            end case;
         else
            V := 230.0 + Float ((I mod 3) - 1) * 0.2;
         end if;
         Trace (I) := (Ts_Ms => Ts, Value => V);
         if V > Peak then
            Peak  := V;
            Pk_Ts := Ts;
         end if;
      end loop;

      return
        (Event_UID     => To_Unbounded_String ("demo-synth-" & Trim_I64 (Now_Ts)),
         Start_Ts_Ms   => Start,
         End_Ts_Ms     => Now_Ts,
         Duration_Ms   => 2_000,
         Source        => To_Unbounded_String ("ksem"),
         Event_Type    => To_Unbounded_String ("demo_capture"),
         Channel       => To_Unbounded_String ("L1"),
         Severity      => To_Unbounded_String ("warning"),
         Threshold     => 230.0,
         Trigger_Value => 238.4,
         Peak_Value    => Peak,
         Peak_Ts_Ms    => Pk_Ts,
         Unit          => To_Unbounded_String ("V"),
         Active        => False,
         Trace_JSON    => Serialize_Trace (Trace, 40));
   end Make_Synthetic_Demo_Event;

   function Active_Count (R : Inverter_Recorder) return Natural is
      N : Natural := 0;
   begin
      if R.Temp_Cab.State = Active then N := N + 1; end if;
      if R.Temp_HS.State = Active then N := N + 1; end if;
      if R.OV_L1.State = Active then N := N + 1; end if;
      if R.OV_L2.State = Active then N := N + 1; end if;
      if R.OV_L3.State = Active then N := N + 1; end if;
      if R.UV_L1.State = Active then N := N + 1; end if;
      if R.UV_L2.State = Active then N := N + 1; end if;
      if R.UV_L3.State = Active then N := N + 1; end if;
      if R.OF_Grid.State = Active then N := N + 1; end if;
      if R.UF_Grid.State = Active then N := N + 1; end if;
      if R.Fault.Active then N := N + 1; end if;
      if R.Inv_Evt.Active then N := N + 1; end if;
      if R.MPPT_Evt.Active then N := N + 1; end if;
      if R.Bat_Alarm.Active then N := N + 1; end if;
      if R.Offline.Active then N := N + 1; end if;
      return N;
   end Active_Count;

end Monitor.Events;
