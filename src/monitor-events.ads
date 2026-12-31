--  Monitor.Events - Raw (pre-PT1) power-quality & system event recorder
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Interfaces;
with Monitor.Time;
with Monitor.Types; use Monitor.Types;

package Monitor.Events is

   Pre_Trigger_Points  : constant := 15;
   Max_Trace_Points    : constant := 120;
   Max_Emit_Per_Update : constant := 16;

   type KSEM_Recorder is private;
   type Inverter_Recorder is private;

   procedure Init
     (R           : out KSEM_Recorder;
      Thresholds  : Event_Thresholds;
      Post_Points : Positive := 15);

   procedure Init
     (R            : out Inverter_Recorder;
      Thresholds   : Event_Thresholds;
      Monitor_Grid : Boolean;
      Post_Points  : Positive := 5);

   --  Evaluate a RAW (unfiltered, undecimated) sample.
   procedure Process_KSEM
     (R       : in out KSEM_Recorder;
      Raw     : KSEM_Sample;
      Now_M   : Interfaces.Integer_64;
      Emitted : out Event_Record_Array;
      Count   : out Natural);

   procedure Process_Inverter
     (R       : in out Inverter_Recorder;
      Raw     : Inverter_Sample;
      Now_M   : Interfaces.Integer_64;
      Emitted : out Event_Record_Array;
      Count   : out Natural);

   procedure Notify_Connection
     (R         : in out KSEM_Recorder;
      Connected : Boolean;
      Now_Ts    : Monitor.Time.Timestamp_Ms;
      Now_M     : Interfaces.Integer_64;
      Emitted   : out Event_Record_Array;
      Count     : out Natural);

   procedure Notify_Connection
     (R         : in out Inverter_Recorder;
      Connected : Boolean;
      Now_Ts    : Monitor.Time.Timestamp_Ms;
      Now_M     : Interfaces.Integer_64;
      Emitted   : out Event_Record_Array;
      Count     : out Natural);

   --  Flush any open or post-trigger events on clean shutdown.
   procedure Flush_All
     (R       : in out KSEM_Recorder;
      Now_Ts  : Monitor.Time.Timestamp_Ms;
      Now_M   : Interfaces.Integer_64;
      Emitted : out Event_Record_Array;
      Count   : out Natural);

   procedure Flush_All
     (R       : in out Inverter_Recorder;
      Now_Ts  : Monitor.Time.Timestamp_Ms;
      Now_M   : Interfaces.Integer_64;
      Emitted : out Event_Record_Array;
      Count   : out Natural);

   function Active_Count (R : KSEM_Recorder) return Natural;
   function Active_Count (R : Inverter_Recorder) return Natural;

   --  Arm a one-shot live demo waveform capture on the next KSEM ticks
   --  (15 pre-trigger + Duration_Ticks active + Post_Points post-trigger).
   procedure Trigger_Demo
     (R              : in out KSEM_Recorder;
      Duration_Ticks : Positive := 10);

   --  Fallback synthetic demo waveform event when KSEM is disabled/offline.
   function Make_Synthetic_Demo_Event
     (Now_Ts : Monitor.Time.Timestamp_Ms) return Event_Record;

private

   type Trace_Point is record
      Ts_Ms : Monitor.Time.Timestamp_Ms := 0;
      Value : Float := 0.0;
   end record;

   type Pre_Ring_Array is array (0 .. Pre_Trigger_Points - 1) of Trace_Point;
   type Trace_Array is array (1 .. Max_Trace_Points) of Trace_Point;

   type Channel_State is (Idle, Active, Post_Trigger);

   type Analog_Channel is record
      Pre_Buf        : Pre_Ring_Array := [others => <>];
      Pre_Head       : Natural := 0;
      Pre_Count      : Natural := 0;
      State          : Channel_State := Idle;
      Ev             : Event_Record;
      Start_M        : Interfaces.Integer_64 := 0;
      Trace          : Trace_Array := [others => <>];
      Trace_Len      : Natural := 0;
      Post_Remaining : Natural := 0;
   end record;

   type Discrete_Channel is record
      Active  : Boolean := False;
      Ev      : Event_Record;
      Start_M : Interfaces.Integer_64 := 0;
   end record;

   type Bitfield_Channel is record
      Active  : Boolean := False;
      Mask    : Interfaces.Unsigned_32 := 0;
      Ev      : Event_Record;
      Start_M : Interfaces.Integer_64 := 0;
   end record;

   type KSEM_Recorder is record
      Cfg         : Event_Thresholds;
      Post_Points : Positive := 15;
      Next_Seq    : Interfaces.Unsigned_64 := 0;

      OV_L1       : Analog_Channel;
      OV_L2       : Analog_Channel;
      OV_L3       : Analog_Channel;
      UV_L1       : Analog_Channel;
      UV_L2       : Analog_Channel;
      UV_L3       : Analog_Channel;
      Unbal       : Analog_Channel;
      OF_Grid        : Analog_Channel;
      UF_Grid        : Analog_Channel;
      Demo           : Analog_Channel;
      Demo_Remaining : Natural := 0;
      Meter_Evt      : Bitfield_Channel;
      Offline        : Discrete_Channel;
      Was_Conn       : Boolean := False;
   end record;

   type Inverter_Recorder is record
      Cfg          : Event_Thresholds;
      Monitor_Grid : Boolean := False;
      Post_Points  : Positive := 5;
      Next_Seq     : Interfaces.Unsigned_64 := 0;

      Temp_Cab     : Analog_Channel;
      Temp_HS      : Analog_Channel;
      OV_L1        : Analog_Channel;
      OV_L2        : Analog_Channel;
      OV_L3        : Analog_Channel;
      UV_L1        : Analog_Channel;
      UV_L2        : Analog_Channel;
      UV_L3        : Analog_Channel;
      OF_Grid      : Analog_Channel;
      UF_Grid      : Analog_Channel;
      Fault        : Discrete_Channel;
      Inv_Evt      : Bitfield_Channel;
      MPPT_Evt     : Bitfield_Channel;
      Bat_Alarm    : Bitfield_Channel;
      Offline      : Discrete_Channel;
      Was_Conn     : Boolean := False;
   end record;

end Monitor.Events;
