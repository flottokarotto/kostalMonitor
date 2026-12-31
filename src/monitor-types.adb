--  Monitor.Types - Derived metric calculations
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

package body Monitor.Types is

   function Clamp (Val, Lo, Hi : Float) return Float is
   begin
      if Val < Lo then
         return Lo;
      elsif Val > Hi then
         return Hi;
      else
         return Val;
      end if;
   end Clamp;

   ---------------------
   -- Compute_Derived --
   ---------------------

   function Compute_Derived
     (Inv  : Inverter_Sample;
      KSEM : KSEM_Sample) return Derived_Metrics
   is
      D           : Derived_Metrics;
      MPPT_Sum    : Float := 0.0;
      MPPT_Active : Boolean := False;
      Grid_Imp    : Float := 0.0;
      Grid_Exp    : Float := 0.0;
   begin
      if Inv.Valid then
         for I in 1 .. Natural'Min (Inv.MPPT_Count, Max_MPPT_Strings) loop
            if Inv.MPPT_Strings (I).Valid then
               MPPT_Sum := MPPT_Sum + Float'Max (0.0, Inv.MPPT_Strings (I).Power_W);
               MPPT_Active := True;
            end if;
         end loop;

         if MPPT_Active then
            D.PV_Power_W := MPPT_Sum;
         elsif Inv.DC_Power_W > 0.0 then
            D.PV_Power_W := Inv.DC_Power_W;
         elsif Inv.Has_Storage and then Inv.Bat_Power_W < -10.0 then
            D.PV_Power_W := 0.0;
         else
            D.PV_Power_W := Float'Max (0.0, Inv.AC_Power_W);
         end if;

         if Inv.Has_Storage then
            D.Battery_Power_W := Inv.Bat_Power_W;
         end if;

         declare
            Bat_Chg : constant Float := Float'Max (0.0, D.Battery_Power_W);
            Bat_Dis : constant Float := Float'Max (0.0, -D.Battery_Power_W);
            P_In    : constant Float := D.PV_Power_W + Bat_Dis;
            P_Out   : constant Float := Float'Max (0.0, Inv.AC_Power_W) + Bat_Chg;
         begin
            if P_In > 10.0 then
               D.Efficiency_Pct := Clamp (100.0 * P_Out / P_In, 0.0, 100.0);
            end if;
         end;
      end if;

      if KSEM.Valid then
         D.Grid_Power_W := KSEM.Total_Power_W;
         if KSEM.Total_Power_W > 0.0 then
            Grid_Imp := KSEM.Total_Power_W;
         else
            Grid_Exp := -KSEM.Total_Power_W;
         end if;
      end if;

      --  AC_Power_W is net AC output from inverter to house/grid (+ = producing).
      --  Grid_Power_W is KSEM power at grid tie (+ = import, - = export).
      if Inv.Valid and then KSEM.Valid then
         D.Home_Consumption_W := Float'Max (0.0, Inv.AC_Power_W + KSEM.Total_Power_W);
      elsif KSEM.Valid then
         D.Home_Consumption_W := Float'Max (0.0, KSEM.Total_Power_W);
      elsif Inv.Valid then
         D.Home_Consumption_W := Float'Max (0.0, Inv.AC_Power_W);
      end if;

      if KSEM.Valid then
         D.Balance_Valid := True;
         if D.Home_Consumption_W > 1.0 then
            D.Autarky_Pct :=
              Clamp (100.0 * (1.0 - Grid_Imp / D.Home_Consumption_W), 0.0, 100.0);
         elsif Inv.Valid then
            D.Autarky_Pct := 100.0;
         else
            D.Autarky_Pct := 0.0;
         end if;

         if D.PV_Power_W > 1.0 then
            D.Self_Consumption_Pct :=
              Clamp (100.0 * (D.PV_Power_W - Grid_Exp) / D.PV_Power_W, 0.0, 100.0);
         else
            D.Self_Consumption_Pct := 0.0;
         end if;
      else
         D.Balance_Valid        := False;
         D.Autarky_Pct          := 0.0;
         D.Self_Consumption_Pct := 0.0;
      end if;

      return D;
   end Compute_Derived;

end Monitor.Types;
