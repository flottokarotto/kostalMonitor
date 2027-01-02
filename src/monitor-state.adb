--  Monitor.State - Protected object implementation
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;

package body Monitor.State is

   use type Interfaces.Unsigned_64;

   protected body Live_State is

      ----------------
      -- Initialize --
      ----------------

      procedure Initialize
        (Start_Ms     : Monitor.Time.Timestamp_Ms;
         Simulate     : Boolean;
         Inv_Enabled  : Boolean;
         KSEM_Enabled : Boolean)
      is
      begin
         Start_Time_Ms           := Start_Ms;
         Sim_Mode                := Simulate;
         Shutdown                := False;
         Inv_Stats_Data.Enabled  := Inv_Enabled;
         KSEM_Stats_Data.Enabled := KSEM_Enabled;
         DB_Health               := (others => <>);
      end Initialize;

      -----------------------
      -- Set_Inverter_Meta --
      -----------------------

      procedure Set_Inverter_Meta (Meta : Device_Metadata) is
      begin
         Inv_Meta_Data  := Meta;
         Inv_Meta_Dirty := True;
      end Set_Inverter_Meta;

      -------------------
      -- Set_KSEM_Meta --
      -------------------

      procedure Set_KSEM_Meta (Meta : Device_Metadata) is
      begin
         KSEM_Meta_Data  := Meta;
         KSEM_Meta_Dirty := True;
      end Set_KSEM_Meta;

      --------------------
      -- Pop_Dirty_Meta --
      --------------------

      procedure Pop_Dirty_Meta
        (Inv_Meta   : out Device_Metadata;
         Inv_Dirty  : out Boolean;
         KSEM_Meta  : out Device_Metadata;
         KSEM_Dirty : out Boolean)
      is
      begin
         Inv_Meta        := Inv_Meta_Data;
         Inv_Dirty       := Inv_Meta_Dirty;
         KSEM_Meta       := KSEM_Meta_Data;
         KSEM_Dirty      := KSEM_Meta_Dirty;
         Inv_Meta_Dirty  := False;
         KSEM_Meta_Dirty := False;
      end Pop_Dirty_Meta;

      -------------------
      -- Push_Inverter --
      -------------------

      procedure Push_Inverter (Sample : Inverter_Sample; Persist : Boolean := True) is
      begin
         Latest_Inv := Sample;
         Live_Seq   := Live_Seq + 1;
         if Persist then
            Last_Persisted_Inv := Sample;
            Persisted_Inv_Seq  := Persisted_Inv_Seq + 1;
            if Inv_Count = Queue_Capacity then
               Inv_Tail    := Inv_Tail + 1;
               Inv_Count   := Inv_Count - 1;
               Inv_Dropped := Inv_Dropped + 1;
            end if;
            Inv_Buf (Inv_Head) := Sample;
            Inv_Head           := Inv_Head + 1;
            Inv_Count          := Inv_Count + 1;
         end if;
      end Push_Inverter;

      ---------------
      -- Push_KSEM --
      ---------------

      procedure Push_KSEM (Sample : KSEM_Sample; Persist : Boolean := True) is
      begin
         Latest_KSEM := Sample;
         Live_Seq    := Live_Seq + 1;
         if Persist then
            Last_Persisted_KSEM := Sample;
            Persisted_KSEM_Seq  := Persisted_KSEM_Seq + 1;
            if KSEM_Count = Queue_Capacity then
               KSEM_Tail    := KSEM_Tail + 1;
               KSEM_Count   := KSEM_Count - 1;
               KSEM_Dropped := KSEM_Dropped + 1;
            end if;
            KSEM_Buf (KSEM_Head) := Sample;
            KSEM_Head            := KSEM_Head + 1;
            KSEM_Count           := KSEM_Count + 1;
         end if;
      end Push_KSEM;

      ----------------
      -- Push_Event --
      ----------------

      procedure Push_Event (Ev : Event_Record) is
      begin
         if Ev_Count = Event_Queue_Capacity then
            Ev_Tail  := Ev_Tail + 1;
            Ev_Count := Ev_Count - 1;
         end if;
         Ev_Buf (Ev_Head) := Ev;
         Ev_Head          := Ev_Head + 1;
         Ev_Count         := Ev_Count + 1;

         if WS_Ev_Count = WS_Event_Queue_Capacity then
            WS_Ev_Tail  := WS_Ev_Tail + 1;
            WS_Ev_Count := WS_Ev_Count - 1;
         end if;
         WS_Ev_Buf (WS_Ev_Head) := Ev;
         WS_Ev_Head             := WS_Ev_Head + 1;
         WS_Ev_Count            := WS_Ev_Count + 1;
      end Push_Event;

      ----------------------------
      -- Set_Active_Event_Count --
      ----------------------------

      procedure Set_Active_Event_Count (Is_KSEM : Boolean; Count : Natural) is
      begin
         if Is_KSEM then
            Active_KSEM_Events := Count;
         else
            Active_Inv_Events := Count;
         end if;
      end Set_Active_Event_Count;

      ------------------------
      -- Set_Inverter_Stats --
      ------------------------

      procedure Set_Inverter_Stats (Stats : Poller_Stats) is
      begin
         Inv_Stats_Data := Stats;
      end Set_Inverter_Stats;

      --------------------
      -- Set_KSEM_Stats --
      --------------------

      procedure Set_KSEM_Stats (Stats : Poller_Stats) is
      begin
         KSEM_Stats_Data := Stats;
      end Set_KSEM_Stats;

      ------------------------------
      -- Report_DB_Writer_Started --
      ------------------------------

      procedure Report_DB_Writer_Started
        (Now_Mono_Ms : Interfaces.Integer_64;
         Now_Wall_Ms : Monitor.Time.Timestamp_Ms)
      is
      begin
         DB_Health :=
           (Writer_Started     => True,
            Writer_OK          => True,
            Last_Flush_Mono_Ms => Now_Mono_Ms,
            Last_Flush_Wall_Ms => Now_Wall_Ms,
            Consecutive_Errors => 0,
            Last_Error         => Null_Unbounded_String);
      end Report_DB_Writer_Started;

      ---------------------
      -- Report_DB_Flush --
      ---------------------

      procedure Report_DB_Flush
        (Success     : Boolean;
         Now_Mono_Ms : Interfaces.Integer_64;
         Now_Wall_Ms : Monitor.Time.Timestamp_Ms;
         Err_Msg     : String := "")
      is
      begin
         if Success then
            DB_Health.Writer_OK          := True;
            DB_Health.Consecutive_Errors := 0;
            DB_Health.Last_Error         := Null_Unbounded_String;
            DB_Health.Last_Flush_Mono_Ms := Now_Mono_Ms;
            DB_Health.Last_Flush_Wall_Ms := Now_Wall_Ms;
         else
            DB_Health.Consecutive_Errors := DB_Health.Consecutive_Errors + 1;
            DB_Health.Last_Error         := To_Unbounded_String (Err_Msg);
            if DB_Health.Consecutive_Errors >= 3 then
               DB_Health.Writer_OK := False;
            end if;
         end if;
      end Report_DB_Flush;

      ----------------------------
      -- Report_DB_Writer_Fatal --
      ----------------------------

      procedure Report_DB_Writer_Fatal (Err_Msg : String) is
      begin
         DB_Health.Writer_OK  := False;
         DB_Health.Last_Error := To_Unbounded_String (Err_Msg);
      end Report_DB_Writer_Fatal;

      -------------------
      -- Get_DB_Health --
      -------------------

      function Get_DB_Health return DB_Health_Status is
      begin
         return DB_Health;
      end Get_DB_Health;

      --------------------
      -- Drain_Inverter --
      --------------------

      procedure Drain_Inverter
        (Target : out Inverter_Sample_Array;
         Count  : out Natural)
      is
         N : constant Natural := Natural'Min (Inv_Count, Target'Length);
      begin
         Count := N;
         for I in 0 .. N - 1 loop
            Target (Target'First + I) := Inv_Buf (Inv_Tail);
            Inv_Tail                  := Inv_Tail + 1;
         end loop;
         Inv_Count := Inv_Count - N;
      end Drain_Inverter;

      ----------------
      -- Drain_KSEM --
      ----------------

      procedure Drain_KSEM
        (Target : out KSEM_Sample_Array;
         Count  : out Natural)
      is
         N : constant Natural := Natural'Min (KSEM_Count, Target'Length);
      begin
         Count := N;
         for I in 0 .. N - 1 loop
            Target (Target'First + I) := KSEM_Buf (KSEM_Tail);
            KSEM_Tail                 := KSEM_Tail + 1;
         end loop;
         KSEM_Count := KSEM_Count - N;
      end Drain_KSEM;

      ------------------
      -- Drain_Events --
      ------------------

      procedure Drain_Events
        (Target : out Event_Record_Array;
         Count  : out Natural)
      is
         N : constant Natural := Natural'Min (Ev_Count, Target'Length);
      begin
         Count := N;
         for I in 0 .. N - 1 loop
            Target (Target'First + I) := Ev_Buf (Ev_Tail);
            Ev_Tail                   := Ev_Tail + 1;
         end loop;
         Ev_Count := Ev_Count - N;
      end Drain_Events;

      ------------------
      -- Get_Snapshot --
      ------------------

      function Get_Snapshot return Live_Snapshot is
         Snap : Live_Snapshot;
      begin
         Snap.Now_Ms        := Monitor.Time.Now_Ms;
         Snap.Start_Time_Ms := Start_Time_Ms;
         Snap.Simulate      := Sim_Mode;
         Snap.Inverter      := Latest_Inv;
         Snap.KSEM          := Latest_KSEM;
         Snap.Inv_Meta      := Inv_Meta_Data;
         Snap.KSEM_Meta     := KSEM_Meta_Data;
         Snap.Inv_Stats     := Inv_Stats_Data;
         Snap.KSEM_Stats    := KSEM_Stats_Data;
         Snap.Dropped_Inv   := Inv_Dropped;
         Snap.Dropped_KSEM  := KSEM_Dropped;
         Snap.Active_Events := Active_Inv_Events + Active_KSEM_Events;
         Snap.Derived       := Compute_Derived (Latest_Inv, Latest_KSEM);
         return Snap;
      end Get_Snapshot;

      ---------------------
      -- Poll_WS_Updates --
      ---------------------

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
         Ev_Count        : out Natural)
      is
         N : constant Natural := Natural'Min (WS_Ev_Count, Events'Length);
      begin
         if Live_Seq /= Last_Live_Seq then
            Last_Live_Seq      := Live_Seq;
            Live_Changed       := True;
            Snap.Now_Ms        := Monitor.Time.Now_Ms;
            Snap.Start_Time_Ms := Start_Time_Ms;
            Snap.Simulate      := Sim_Mode;
            Snap.Inverter      := Latest_Inv;
            Snap.KSEM          := Latest_KSEM;
            Snap.Inv_Meta      := Inv_Meta_Data;
            Snap.KSEM_Meta     := KSEM_Meta_Data;
            Snap.Inv_Stats     := Inv_Stats_Data;
            Snap.KSEM_Stats    := KSEM_Stats_Data;
            Snap.Dropped_Inv   := Inv_Dropped;
            Snap.Dropped_KSEM  := KSEM_Dropped;
            Snap.Active_Events := Active_Inv_Events + Active_KSEM_Events;
            Snap.Derived       := Compute_Derived (Latest_Inv, Latest_KSEM);
         else
            Live_Changed := False;
         end if;

         if Persisted_Inv_Seq /= Last_Inv_Seq then
            Last_Inv_Seq   := Persisted_Inv_Seq;
            Has_Inv_Sample := True;
            Inv_S          := Last_Persisted_Inv;
         else
            Has_Inv_Sample := False;
         end if;

         if Persisted_KSEM_Seq /= Last_KSEM_Seq then
            Last_KSEM_Seq   := Persisted_KSEM_Seq;
            Has_KSEM_Sample := True;
            KSEM_S          := Last_Persisted_KSEM;
         else
            Has_KSEM_Sample := False;
         end if;

         Ev_Count := N;
         for I in 0 .. N - 1 loop
            Events (Events'First + I) := WS_Ev_Buf (WS_Ev_Tail);
            WS_Ev_Tail                := WS_Ev_Tail + 1;
         end loop;
         WS_Ev_Count := WS_Ev_Count - N;
      end Poll_WS_Updates;

      ----------------------
      -- Request_Shutdown --
      ----------------------

      procedure Request_Shutdown is
      begin
         Shutdown := True;
      end Request_Shutdown;

      ------------------------
      -- Request_Demo_Event --
      ------------------------

      procedure Request_Demo_Event is
      begin
         Demo_Pending := True;
      end Request_Demo_Event;

      ------------------------
      -- Consume_Demo_Event --
      ------------------------

      procedure Consume_Demo_Event (Triggered : out Boolean) is
      begin
         Triggered    := Demo_Pending;
         Demo_Pending := False;
      end Consume_Demo_Event;

      -----------------
      -- Is_Shutdown --
      -----------------

      function Is_Shutdown return Boolean is
      begin
         return Shutdown;
      end Is_Shutdown;

   end Live_State;

end Monitor.State;
