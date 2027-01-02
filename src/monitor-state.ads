--  Monitor.State - Thread-safe live state and bounded sample queues
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Interfaces;
with Monitor.Time;
with Monitor.Types; use Monitor.Types;

package Monitor.State is

   Queue_Capacity          : constant := 512;
   Event_Queue_Capacity    : constant := 128;
   WS_Event_Queue_Capacity : constant := 64;

   type Inv_Ring_Index is mod Queue_Capacity;
   type Ev_Ring_Index is mod Event_Queue_Capacity;
   type WS_Ev_Ring_Index is mod WS_Event_Queue_Capacity;
   type Inv_Ring_Array is array (Inv_Ring_Index) of Inverter_Sample;
   type KSEM_Ring_Array is array (Inv_Ring_Index) of KSEM_Sample;
   type Ev_Ring_Array is array (Ev_Ring_Index) of Event_Record;
   type WS_Ev_Ring_Array is array (WS_Ev_Ring_Index) of Event_Record;

   protected Live_State is
      procedure Initialize
        (Start_Ms     : Monitor.Time.Timestamp_Ms;
         Simulate     : Boolean;
         Inv_Enabled  : Boolean;
         KSEM_Enabled : Boolean);

      --  Device metadata updates
      procedure Set_Inverter_Meta (Meta : Device_Metadata);
      procedure Set_KSEM_Meta (Meta : Device_Metadata);
      procedure Pop_Dirty_Meta
        (Inv_Meta   : out Device_Metadata;
         Inv_Dirty  : out Boolean;
         KSEM_Meta  : out Device_Metadata;
         KSEM_Dirty : out Boolean);

      --  Sample updates (stores latest + optionally enqueues for SQLite writer)
      procedure Push_Inverter (Sample : Inverter_Sample; Persist : Boolean := True);
      procedure Push_KSEM (Sample : KSEM_Sample; Persist : Boolean := True);

      --  Event recorder queue & active event counters
      procedure Push_Event (Ev : Event_Record);
      procedure Set_Active_Event_Count (Is_KSEM : Boolean; Count : Natural);

      --  Demo waveform capture handshake between web server and KSEM poller
      procedure Request_Demo_Event;
      procedure Consume_Demo_Event (Triggered : out Boolean);

      --  Poller status updates
      procedure Set_Inverter_Stats (Stats : Poller_Stats);
      procedure Set_KSEM_Stats (Stats : Poller_Stats);

      --  DB writer liveness & health tracking
      procedure Report_DB_Writer_Started
        (Now_Mono_Ms : Interfaces.Integer_64;
         Now_Wall_Ms : Monitor.Time.Timestamp_Ms);
      procedure Report_DB_Flush
        (Success     : Boolean;
         Now_Mono_Ms : Interfaces.Integer_64;
         Now_Wall_Ms : Monitor.Time.Timestamp_Ms;
         Err_Msg     : String := "");
      procedure Report_DB_Writer_Fatal (Err_Msg : String);
      function Get_DB_Health return DB_Health_Status;

      --  Drain queued samples & events for batched SQLite inserts
      procedure Drain_Inverter
        (Target : out Inverter_Sample_Array;
         Count  : out Natural);
      procedure Drain_KSEM
        (Target : out KSEM_Sample_Array;
         Count  : out Natural);
      procedure Drain_Events
        (Target : out Event_Record_Array;
         Count  : out Natural);

      --  Snapshot for /api/live
      function Get_Snapshot return Live_Snapshot;

      --  Non-blocking poll for WebSocket broadcaster
      procedure Poll_WS_Updates
        (Last_Live_Seq   : in out Interfaces.Unsigned_64;
         Last_Inv_Seq    : in out Interfaces.Unsigned_64;
         Last_KSEM_Seq   : in out Interfaces.Unsigned_64;
         Live_Changed    : out Boolean;
         Snap            : out Live_Snapshot;
         Has_Inv_Sample  : out Boolean;
         Inv_S           : out Inverter_Sample;
         Has_KSEM_Sample : out Boolean;
         KSEM_S          : out KSEM_Sample;
         Events          : out Event_Record_Array;
         Ev_Count        : out Natural);

      --  Coordinated shutdown flag
      procedure Request_Shutdown;
      function Is_Shutdown return Boolean;

   private
      Start_Time_Ms : Monitor.Time.Timestamp_Ms := 0;
      Sim_Mode      : Boolean := False;
      Shutdown      : Boolean := False;

      Latest_Inv         : Inverter_Sample;
      Latest_KSEM        : KSEM_Sample;
      Last_Persisted_Inv : Inverter_Sample;
      Last_Persisted_KSEM : KSEM_Sample;
      Live_Seq           : Interfaces.Unsigned_64 := 0;
      Persisted_Inv_Seq  : Interfaces.Unsigned_64 := 0;
      Persisted_KSEM_Seq : Interfaces.Unsigned_64 := 0;
      Inv_Meta_Data : Device_Metadata;
      KSEM_Meta_Data : Device_Metadata;
      Inv_Meta_Dirty  : Boolean := False;
      KSEM_Meta_Dirty : Boolean := False;

      Inv_Stats_Data  : Poller_Stats;
      KSEM_Stats_Data : Poller_Stats;

      Inv_Buf      : Inv_Ring_Array;
      Inv_Head     : Inv_Ring_Index := 0;
      Inv_Tail     : Inv_Ring_Index := 0;
      Inv_Count    : Natural := 0;
      Inv_Dropped  : Interfaces.Unsigned_64 := 0;

      KSEM_Buf     : KSEM_Ring_Array;
      KSEM_Head    : Inv_Ring_Index := 0;
      KSEM_Tail    : Inv_Ring_Index := 0;
      KSEM_Count   : Natural := 0;
      KSEM_Dropped : Interfaces.Unsigned_64 := 0;

      Ev_Buf       : Ev_Ring_Array;
      Ev_Head      : Ev_Ring_Index := 0;
      Ev_Tail      : Ev_Ring_Index := 0;
      Ev_Count     : Natural := 0;
      WS_Ev_Buf    : WS_Ev_Ring_Array;
      WS_Ev_Head   : WS_Ev_Ring_Index := 0;
      WS_Ev_Tail   : WS_Ev_Ring_Index := 0;
      WS_Ev_Count  : Natural := 0;
      Active_Inv_Events  : Natural := 0;
      Active_KSEM_Events : Natural := 0;
      Demo_Pending       : Boolean := False;
      DB_Health          : DB_Health_Status;
   end Live_State;

end Monitor.State;
