--  Monitor.Types - Shared telemetry, device metadata, and snapshot types
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Interfaces;
with Monitor.Time;

package Monitor.Types is

   Max_MPPT_Strings : constant := 4;

   type MPPT_String_Data is record
      String_ID : Natural := 0;
      Voltage_V : Float := 0.0;
      Current_A : Float := 0.0;
      Power_W   : Float := 0.0;
      State     : Natural := 0;
      Valid     : Boolean := False;
   end record;

   type MPPT_String_Array is array (1 .. Max_MPPT_Strings) of MPPT_String_Data;

   type Device_Metadata is record
      Role         : Unbounded_String;
      Host         : Unbounded_String;
      Port         : Natural := 0;
      Unit_Id      : Natural := 0;
      Manufacturer : Unbounded_String;
      Model        : Unbounded_String;
      Serial       : Unbounded_String;
      Firmware     : Unbounded_String;
      Models_CSV   : Unbounded_String;
      Discovered   : Boolean := False;
      Updated_Ms   : Monitor.Time.Timestamp_Ms := 0;
   end record;

   type Inverter_Sample is record
      Ts_Ms           : Monitor.Time.Timestamp_Ms := 0;
      AC_Power_W      : Float := 0.0;
      AC_Voltage_L1_V : Float := 0.0;
      AC_Voltage_L2_V : Float := 0.0;
      AC_Voltage_L3_V : Float := 0.0;
      AC_Current_A    : Float := 0.0;
      AC_Current_L1_A : Float := 0.0;
      AC_Current_L2_A : Float := 0.0;
      AC_Current_L3_A : Float := 0.0;
      AC_Frequency_Hz : Float := 0.0;
      AC_VA           : Float := 0.0;
      AC_VAR          : Float := 0.0;
      AC_PF           : Float := 0.0;
      AC_Energy_Wh    : Float := 0.0;
      DC_Power_W      : Float := 0.0;
      DC_Voltage_V    : Float := 0.0;
      DC_Current_A    : Float := 0.0;
      Cabinet_Temp_C  : Float := 0.0;
      Heatsink_Temp_C : Float := 0.0;
      Op_State         : Natural := 0;
      Has_Grid_Metrics : Boolean := True;
      Has_Storage      : Boolean := False;
      Bat_SOC_Pct     : Float := 0.0;
      Bat_Power_W     : Float := 0.0;   --  + charging, - discharging
      Bat_Voltage_V   : Float := 0.0;
      Bat_Current_A   : Float := 0.0;
      Bat_SOH_Pct     : Float := 0.0;
      Bat_Cycles      : Natural := 0;
      Bat_Cell_V_Min  : Float := 0.0;
      Bat_Cell_V_Max  : Float := 0.0;
      Bat_Cell_V_Avg  : Float := 0.0;
      Bat_Status      : Natural := 0;
      Bat_Alarm       : Boolean := False;
      MPPT_Count       : Natural := 0;
      MPPT_Strings     : MPPT_String_Array := [others => <>];
      Inv_Events_1     : Interfaces.Unsigned_32 := 0;  --  SunSpec Model 103 Evt1
      Inv_Vendor_Evt_1 : Interfaces.Unsigned_32 := 0;  --  SunSpec Model 103 EvtVnd1
      MPPT_Events      : Interfaces.Unsigned_32 := 0;  --  SunSpec Model 160 Evt (global + strings)
      Bat_Events_1     : Interfaces.Unsigned_32 := 0;  --  SunSpec Model 802 Evt1
      Has_Raw_Extrema  : Boolean := False;
      Raw_Peak_PV_W    : Float   := 0.0;
      Raw_Peak_AC_W    : Float   := 0.0;
      Raw_V_Min_V      : Float   := 0.0;
      Raw_V_Max_V      : Float   := 0.0;
      Raw_F_Min_Hz     : Float   := 0.0;
      Raw_F_Max_Hz     : Float   := 0.0;
      RTT_Ms           : Float := 0.0;
      Valid            : Boolean := False;
   end record;

   type Phase_Reading is record
      Power_W   : Float := 0.0;
      Voltage_V : Float := 0.0;
      Current_A : Float := 0.0;
      VA        : Float := 0.0;
      VAR       : Float := 0.0;
      PF        : Float := 0.0;
   end record;

   type KSEM_Sample is record
      Ts_Ms           : Monitor.Time.Timestamp_Ms := 0;
      Total_Power_W   : Float := 0.0;   --  + import, - export
      Voltage_LN_V    : Float := 0.0;
      Voltage_LL_V    : Float := 0.0;
      Total_Current_A : Float := 0.0;
      Frequency_Hz    : Float := 0.0;
      Total_VA        : Float := 0.0;
      Total_VAR       : Float := 0.0;
      Total_PF        : Float := 0.0;
      Total_Exp_Wh    : Float := 0.0;
      Total_Imp_Wh    : Float := 0.0;
      L1              : Phase_Reading;
      L2              : Phase_Reading;
      L3              : Phase_Reading;
      Meter_Events    : Interfaces.Unsigned_32 := 0;  --  SunSpec Model 203 Evt
      Has_Raw_Extrema : Boolean := False;
      Raw_Max_Grid_W  : Float   := 0.0;  --  Signed max of total_power_w across raw window
      Raw_Min_Grid_W  : Float   := 0.0;  --  Signed min of total_power_w across raw window
      Raw_V_Min_V     : Float   := 0.0;
      Raw_V_Max_V     : Float   := 0.0;
      Raw_F_Min_Hz    : Float   := 0.0;
      Raw_F_Max_Hz    : Float   := 0.0;
      RTT_Ms          : Float := 0.0;
      Valid           : Boolean := False;
   end record;

   type Poller_Stats is record
      Enabled       : Boolean := False;
      Connected     : Boolean := False;
      Total_Polls   : Interfaces.Unsigned_64 := 0;
      Error_Count   : Interfaces.Unsigned_64 := 0;
      Last_Poll_Ms  : Monitor.Time.Timestamp_Ms := 0;
      Last_RTT_Ms   : Float := 0.0;
      Effective_Hz  : Float := 0.0;
      Last_Error    : Unbounded_String;
   end record;

   type Derived_Metrics is record
      PV_Power_W           : Float := 0.0;
      Battery_Power_W      : Float := 0.0;  --  + charging, - discharging
      Grid_Power_W         : Float := 0.0;  --  + import, - export
      Home_Consumption_W   : Float := 0.0;
      Balance_Valid        : Boolean := False;
      Autarky_Pct          : Float := 0.0;
      Self_Consumption_Pct : Float := 0.0;
      Efficiency_Pct       : Float := 0.0;
   end record;

   type Event_Thresholds is record
      Voltage_High_V        : Float := 253.0;  --  230 V + 10% (EN 50160)
      Voltage_Low_V         : Float := 207.0;  --  230 V - 10% (EN 50160)
      Voltage_Unbalance_Pct : Float := 2.0;    --  Phase voltage unbalance (%)
      Freq_High_Hz          : Float := 50.20;  --  VDE-AR-N 4105 primary threshold
      Freq_Low_Hz           : Float := 49.80;  --  VDE-AR-N 4105 primary threshold
      Temp_High_C           : Float := 70.0;   --  Inverter cabinet/heatsink warning
   end record;

   type Event_Record is record
      Event_UID     : Unbounded_String;
      Start_Ts_Ms   : Monitor.Time.Timestamp_Ms := 0;
      End_Ts_Ms     : Monitor.Time.Timestamp_Ms := 0;   --  0 = still active (SQL NULL)
      Duration_Ms   : Interfaces.Integer_64 := 0;
      Source        : Unbounded_String;                 --  "ksem" | "inverter"
      Event_Type    : Unbounded_String;
      Channel       : Unbounded_String;
      Severity      : Unbounded_String;                 --  "warning" | "critical"
      Threshold     : Float := 0.0;
      Trigger_Value : Float := 0.0;
      Peak_Value    : Float := 0.0;
      Peak_Ts_Ms    : Monitor.Time.Timestamp_Ms := 0;
      Unit          : Unbounded_String;
      Active        : Boolean := True;
      Trace_JSON    : Unbounded_String;
   end record;

   type Event_Record_Array is array (Positive range <>) of Event_Record;

   type Live_Snapshot is record
      Now_Ms        : Monitor.Time.Timestamp_Ms := 0;
      Start_Time_Ms : Monitor.Time.Timestamp_Ms := 0;
      Simulate      : Boolean := False;
      Inverter      : Inverter_Sample;
      KSEM          : KSEM_Sample;
      Inv_Meta      : Device_Metadata;
      KSEM_Meta     : Device_Metadata;
      Inv_Stats     : Poller_Stats;
      KSEM_Stats    : Poller_Stats;
      Dropped_Inv   : Interfaces.Unsigned_64 := 0;
      Dropped_KSEM  : Interfaces.Unsigned_64 := 0;
      Active_Events : Natural := 0;
      Derived       : Derived_Metrics;
   end record;

   type Inverter_Sample_Array is array (Positive range <>) of Inverter_Sample;
   type KSEM_Sample_Array is array (Positive range <>) of KSEM_Sample;

   type DB_Stats is record
      Inverter_Rows : Interfaces.Unsigned_64 := 0;
      KSEM_Rows     : Interfaces.Unsigned_64 := 0;
      MPPT_Rows     : Interfaces.Unsigned_64 := 0;
      Event_Rows    : Interfaces.Unsigned_64 := 0;
      Hourly_Rows   : Interfaces.Unsigned_64 := 0;
      Daily_Rows    : Interfaces.Unsigned_64 := 0;
      Earliest_Ms   : Monitor.Time.Timestamp_Ms := 0;
      Latest_Ms     : Monitor.Time.Timestamp_Ms := 0;
      File_Bytes    : Interfaces.Unsigned_64 := 0;
      WAL_Bytes     : Interfaces.Unsigned_64 := 0;
   end record;

   type DB_Health_Status is record
      Writer_Started     : Boolean := False;
      Writer_OK          : Boolean := False;
      Last_Flush_Mono_Ms : Interfaces.Integer_64 := 0;
      Last_Flush_Wall_Ms : Monitor.Time.Timestamp_Ms := 0;
      Consecutive_Errors : Natural := 0;
      Last_Error         : Unbounded_String;
   end record;

   --  Compute derived energy balance metrics from raw samples
   function Compute_Derived
     (Inv  : Inverter_Sample;
      KSEM : KSEM_Sample) return Derived_Metrics;

end Monitor.Types;
