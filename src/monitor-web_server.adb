--  Monitor.Web_Server - Implementation using Ada Web Server (AWS)
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Ada.Directories;
with Ada.Exceptions;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada_JSON;
with AWS.Config;
with AWS.Config.Set;
with AWS.Messages;
with AWS.MIME;
with AWS.Parameters;
with AWS.Response;
with AWS.Response.Set;
with AWS.Server;
with AWS.Status;
with Interfaces; use Interfaces;

with Monitor.Auth;
with Monitor.Database;
with Monitor.Events;
with Monitor.JSON;
with Monitor.Metrics;
with Monitor.State;
with Monitor.Time;
with Monitor.Types;
with Monitor.WS;

package body Monitor.Web_Server is

   use type Ada.Directories.File_Kind;

   Server   : AWS.Server.HTTP;
   Running  : Boolean := False;
   Curr_Cfg : Monitor.Config.App_Config;

   protected Export_Seq is
      procedure Next (Val : out Unsigned_64);
   private
      Counter : Unsigned_64 := 0;
   end Export_Seq;

   protected body Export_Seq is
      procedure Next (Val : out Unsigned_64) is
      begin
         Counter := Counter + 1;
         Val := Counter;
      end Next;
   end Export_Seq;

   Metrics_DB_TTL_Ms : constant Integer_64 := 10_000;

   protected Metrics_DB_Cache is
      procedure Get
        (Stats : out Monitor.Types.DB_Stats;
         Fresh : out Boolean;
         Now_M : Integer_64);
      procedure Put
        (Stats : Monitor.Types.DB_Stats;
         Now_M : Integer_64);
   private
      Valid   : Boolean := False;
      Last_M  : Integer_64 := 0;
      Cached  : Monitor.Types.DB_Stats;
   end Metrics_DB_Cache;

   protected body Metrics_DB_Cache is
      procedure Get
        (Stats : out Monitor.Types.DB_Stats;
         Fresh : out Boolean;
         Now_M : Integer_64)
      is
      begin
         Stats := Cached;
         Fresh := Valid and then (Now_M - Last_M) < Metrics_DB_TTL_Ms;
      end Get;

      procedure Put
        (Stats : Monitor.Types.DB_Stats;
         Now_M : Integer_64)
      is
      begin
         Cached := Stats;
         Last_M := Now_M;
         Valid  := True;
      end Put;
   end Metrics_DB_Cache;

   function Is_Safe_Path (URI : String) return Boolean is
   begin
      if URI'Length = 0 then
         return False;
      end if;
      if Ada.Strings.Fixed.Index (URI, "..") > 0 then
         return False;
      end if;
      if Ada.Strings.Fixed.Index (URI, "\") > 0 then
         return False;
      end if;
      for C of URI loop
         if C = ASCII.NUL then
            return False;
         end if;
      end loop;
      return True;
   end Is_Safe_Path;

   function Guess_MIME (Path : String) return String is
      Dot : constant Natural :=
        Ada.Strings.Fixed.Index (Path, ".", Going => Ada.Strings.Backward);
   begin
      if Dot = 0 then
         return AWS.MIME.Content_Type (Path);
      end if;
      declare
         Ext : constant String := Path (Dot .. Path'Last);
      begin
         if Ext = ".html" or else Ext = ".htm" then
            return "text/html; charset=utf-8";
         elsif Ext = ".js" or else Ext = ".mjs" then
            return "application/javascript; charset=utf-8";
         elsif Ext = ".css" then
            return "text/css; charset=utf-8";
         elsif Ext = ".json" then
            return "application/json; charset=utf-8";
         elsif Ext = ".svg" then
            return "image/svg+xml";
         elsif Ext = ".png" then
            return "image/png";
         elsif Ext = ".ico" then
            return "image/x-icon";
         elsif Ext = ".woff2" then
            return "font/woff2";
         elsif Ext = ".woff" then
            return "font/woff";
         elsif Ext = ".map" then
            return "application/json";
         else
            return AWS.MIME.Content_Type (Path);
         end if;
      end;
   end Guess_MIME;

   procedure Add_CORS (R : in out AWS.Response.Data) is
   begin
      AWS.Response.Set.Add_Header (R, "Access-Control-Allow-Origin", "*");
      AWS.Response.Set.Add_Header (R, "Access-Control-Allow-Methods", "GET, POST, OPTIONS");
      AWS.Response.Set.Add_Header (R, "Access-Control-Allow-Headers", "Content-Type, Authorization");
   end Add_CORS;

   function JSON_Response
     (Body_S : Unbounded_String;
      Code   : AWS.Messages.Status_Code := AWS.Messages.S200)
      return AWS.Response.Data
   is
      R : AWS.Response.Data := AWS.Response.Build
        (Content_Type    => "application/json; charset=utf-8",
         UString_Message => Body_S,
         Status_Code     => Code,
         Cache_Control   => AWS.Messages.No_Store);
   begin
      Add_CORS (R);
      return R;
   end JSON_Response;

   function Error_JSON
     (Message : String;
      Code    : AWS.Messages.Status_Code := AWS.Messages.S500)
      return AWS.Response.Data
   is
   begin
      return JSON_Response (Monitor.JSON.Error_JSON (Message), Code);
   end Error_JSON;

   function Parse_I64_Param
     (Params  : AWS.Parameters.List;
      Name    : String;
      Default : Integer_64) return Integer_64
   is
      V : constant String := AWS.Parameters.Get (Params, Name);
   begin
      if V'Length = 0 then
         return Default;
      end if;
      return Integer_64'Value (V);
   exception
      when Constraint_Error =>
         return Default;
   end Parse_I64_Param;

   function Parse_Pos_Param
     (Params  : AWS.Parameters.List;
      Name    : String;
      Default : Positive;
      Max_Val : Positive) return Positive
   is
      V : constant String := AWS.Parameters.Get (Params, Name);
      N : Integer;
   begin
      if V'Length = 0 then
         return Default;
      end if;
      N := Integer'Value (V);
      if N < 1 then
         return Default;
      end if;
      return Positive (Integer'Min (N, Integer (Max_Val)));
   exception
      when Constraint_Error =>
         return Default;
   end Parse_Pos_Param;

   function Handle_Request (Request : AWS.Status.Data) return AWS.Response.Data is
      URI     : constant String := AWS.Status.URI (Request);
      Method  : constant String := AWS.Status.Method (Request);
      Params  : constant AWS.Parameters.List := AWS.Status.Parameters (Request);
      DB_Path : constant String := To_String (Curr_Cfg.DB_Path);
      Web_Dir : constant String := To_String (Curr_Cfg.Web_Root);
      Now     : constant Monitor.Time.Timestamp_Ms := Monitor.Time.Now_Ms;
   begin
      if Method = "OPTIONS" and then URI'Length >= 5
        and then URI (URI'First .. URI'First + 4) = "/api/"
      then
         declare
            R : AWS.Response.Data := AWS.Response.Build
              (Content_Type => "text/plain",
               Message_Body => "",
               Status_Code  => AWS.Messages.S204);
         begin
            Add_CORS (R);
            return R;
         end;
      end if;

      if URI = "/api/health" then
         declare
            Snap      : constant Monitor.Types.Live_Snapshot :=
              Monitor.State.Live_State.Get_Snapshot;
            DB_Health : constant Monitor.Types.DB_Health_Status :=
              Monitor.State.Live_State.Get_DB_Health;
            Now_M     : constant Integer_64 := Monitor.Time.Monotonic_Ms;
            Healthy   : Boolean;
            Body_JSON : Unbounded_String;
         begin
            Monitor.JSON.Build_Health_JSON
              (Snap              => Snap,
               DB_Health         => DB_Health,
               Now_Mono_Ms       => Now_M,
               Flush_Interval_Ms => Curr_Cfg.Flush_Interval_Ms,
               Shutting_Down     => Monitor.State.Live_State.Is_Shutdown,
               Healthy           => Healthy,
               Body_JSON         => Body_JSON);
            return JSON_Response
              (Body_JSON,
               (if Healthy then AWS.Messages.S200 else AWS.Messages.S503));
         end;

      elsif URI = "/api/auth/status" then
         declare
            Req : constant Boolean := Monitor.Auth.Is_Enabled;
            OK  : constant Boolean := Monitor.Auth.Is_Request_Authorized (Request);
            Obj : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
         begin
            Ada_JSON.Set_Field (Obj, "auth_required", Req);
            Ada_JSON.Set_Field (Obj, "authenticated", OK);
            return JSON_Response (Ada_JSON.Write (Obj, Compact => True));
         end;

      elsif URI = "/api/auth/login" and then Method = "POST" then
         if not Monitor.Auth.Is_Enabled then
            return JSON_Response (To_Unbounded_String ("{""ok"":true}"));
         end if;
         declare
            use type Ada_JSON.JSON_Value_Type;
            use type Monitor.Auth.Login_Result;
            Raw_Body : constant String := To_String (AWS.Status.Binary_Data (Request));
            Parsed   : constant Ada_JSON.Read_Result := Ada_JSON.Read (Raw_Body);
            Res      : Monitor.Auth.Login_Result;
            Token    : Unbounded_String;
         begin
            if not Parsed.Success
              or else Ada_JSON.Kind (Parsed.Value) /= Ada_JSON.JSON_Object_Type
              or else not Ada_JSON.Has_Field (Parsed.Value, "password")
              or else Ada_JSON.Kind (Ada_JSON.Get (Parsed.Value, "password"))
                      /= Ada_JSON.JSON_String_Type
            then
               return Error_JSON ("Missing password field", AWS.Messages.S400);
            end if;

            Monitor.Auth.Try_Login
              (Password    => String'(Ada_JSON.Get (Parsed.Value, "password")),
               Now_Mono_Ms => Monitor.Time.Monotonic_Ms,
               Result      => Res,
               Token       => Token);

            case Res is
               when Monitor.Auth.Login_OK =>
                  declare
                     R      : AWS.Response.Data :=
                       JSON_Response (To_Unbounded_String ("{""ok"":true}"));
                     Cookie : constant String :=
                       Monitor.Auth.Cookie_Name & "=" & To_String (Token)
                       & "; HttpOnly; SameSite=Lax; Path=/; Max-Age=2592000"
                       & (if Monitor.Auth.Is_HTTPS_Request (Request) then "; Secure" else "");
                  begin
                     AWS.Response.Set.Add_Header (R, "Set-Cookie", Cookie);
                     return R;
                  end;
               when Monitor.Auth.Login_Rate_Limited =>
                  return Error_JSON
                    ("Too many failed attempts; please wait a few seconds",
                     AWS.Messages.S429);
               when Monitor.Auth.Login_Invalid =>
                  return Error_JSON ("Invalid password", AWS.Messages.S401);
            end case;
         end;

      elsif URI = "/api/auth/logout" and then Method = "POST" then
         declare
            Tok    : constant String := Monitor.Auth.Get_Session_Cookie (Request);
            R      : AWS.Response.Data :=
              JSON_Response (To_Unbounded_String ("{""ok"":true}"));
            Cookie : constant String :=
              Monitor.Auth.Cookie_Name & "=; HttpOnly; SameSite=Lax; Path=/; Max-Age=0"
              & (if Monitor.Auth.Is_HTTPS_Request (Request) then "; Secure" else "");
         begin
            if Tok'Length > 0 then
               Monitor.Auth.Revoke_Token (Tok);
            end if;
            AWS.Response.Set.Add_Header (R, "Set-Cookie", Cookie);
            return R;
         end;
      end if;

      --  Optional password gate for /metrics and all protected /api/* routes
      if (URI = "/metrics"
          or else (URI'Length >= 5 and then URI (URI'First .. URI'First + 4) = "/api/"))
        and then not Monitor.Auth.Is_Request_Authorized (Request)
      then
         return Error_JSON ("Unauthorized", AWS.Messages.S401);
      end if;

      if URI = "/metrics" then
         declare
            Snap  : constant Monitor.Types.Live_Snapshot :=
              Monitor.State.Live_State.Get_Snapshot;
            Now_M : constant Integer_64 := Monitor.Time.Monotonic_Ms;
            DB_S  : Monitor.Types.DB_Stats;
            Fresh : Boolean;
         begin
            Metrics_DB_Cache.Get (DB_S, Fresh, Now_M);
            if not Fresh then
               DB_S := Monitor.Database.Get_DB_Stats (DB_Path);
               Metrics_DB_Cache.Put (DB_S, Now_M);
            end if;
            declare
               R : AWS.Response.Data := AWS.Response.Build
                 (Content_Type    => "text/plain; version=0.0.4; charset=utf-8",
                  UString_Message => Monitor.Metrics.Render_Prometheus (Snap, DB_S),
                  Status_Code     => AWS.Messages.S200,
                  Cache_Control   => AWS.Messages.No_Store);
            begin
               Add_CORS (R);
               return R;
            end;
         end;

      elsif URI = "/api/live" then
         return JSON_Response
           (Monitor.JSON.Live_Snapshot_JSON (Monitor.State.Live_State.Get_Snapshot));

      elsif URI = "/api/history" then
         declare
            From_Ms : constant Integer_64 :=
              Parse_I64_Param (Params, "from", Now - 300_000);
            To_Ms   : constant Integer_64 :=
              Parse_I64_Param (Params, "to", Now);
            Buckets : constant Positive :=
              Parse_Pos_Param (Params, "buckets", 400, 2000);
         begin
            return JSON_Response
              (Monitor.Database.Query_History_JSON (DB_Path, From_Ms, To_Ms, Buckets));
         end;

      elsif URI = "/api/mppt/history" then
         declare
            From_Ms : constant Integer_64 :=
              Parse_I64_Param (Params, "from", Now - 300_000);
            To_Ms   : constant Integer_64 :=
              Parse_I64_Param (Params, "to", Now);
            Buckets : constant Positive :=
              Parse_Pos_Param (Params, "buckets", 300, 1500);
         begin
            return JSON_Response
              (Monitor.Database.Query_MPPT_History_JSON (DB_Path, From_Ms, To_Ms, Buckets));
         end;

      elsif URI = "/api/ksem/phases" then
         declare
            From_Ms : constant Integer_64 :=
              Parse_I64_Param (Params, "from", Now - 300_000);
            To_Ms   : constant Integer_64 :=
              Parse_I64_Param (Params, "to", Now);
            Buckets : constant Positive :=
              Parse_Pos_Param (Params, "buckets", 300, 1500);
         begin
            return JSON_Response
              (Monitor.Database.Query_KSEM_Phases_JSON (DB_Path, From_Ms, To_Ms, Buckets));
         end;

      elsif URI = "/api/grid/quality" then
         declare
            From_Ms : constant Integer_64 :=
              Parse_I64_Param (Params, "from", Now - 86_400_000);
            To_Ms   : constant Integer_64 :=
              Parse_I64_Param (Params, "to", Now);
         begin
            return JSON_Response
              (Monitor.Database.Query_Grid_Quality_JSON (DB_Path, From_Ms, To_Ms));
         end;

      elsif URI = "/api/energy/summary" then
         declare
            Raw_Gran : constant String := AWS.Parameters.Get (Params, "granularity");
            Gran     : constant String :=
              (if Raw_Gran = "hour" or else Raw_Gran = "month" or else Raw_Gran = "year"
               then Raw_Gran
               else "day");
            Def_Cnt  : constant Positive :=
              (if Gran = "hour" then 48
               elsif Gran = "month" then 12
               elsif Gran = "year" then 10
               else 30);
            Max_Cnt  : constant Positive :=
              (if Gran = "hour" then 720
               elsif Gran = "month" then 120
               elsif Gran = "year" then 50
               else 3660);
            Days_Raw : constant String := AWS.Parameters.Get (Params, "days");
            Lim_Raw  : constant String := AWS.Parameters.Get (Params, "limit");
            Count    : constant Positive :=
              (if Days_Raw'Length > 0 then Parse_Pos_Param (Params, "days", Def_Cnt, Max_Cnt)
               elsif Lim_Raw'Length > 0 then Parse_Pos_Param (Params, "limit", Def_Cnt, Max_Cnt)
               else Def_Cnt);
         begin
            return JSON_Response
              (Monitor.Database.Query_Energy_Summary_JSON (DB_Path, Count, Gran));
         end;

      elsif URI = "/api/events" then
         declare
            From_Ms  : constant Integer_64 :=
              Parse_I64_Param (Params, "from", Now - 86_400_000);
            To_Ms    : constant Integer_64 :=
              Parse_I64_Param (Params, "to", Now);
            Limit    : constant Positive :=
              Parse_Pos_Param (Params, "limit", 200, 1000);
            Severity : constant String := AWS.Parameters.Get (Params, "severity");
            Source   : constant String := AWS.Parameters.Get (Params, "source");
         begin
            return JSON_Response
              (Monitor.Database.Query_Events_JSON
                 (DB_Path, From_Ms, To_Ms, Limit, Severity, Source));
         end;

      elsif URI = "/api/events/trace" then
         declare
            Ev_Id : constant Integer_64 := Parse_I64_Param (Params, "id", 0);
         begin
            if Ev_Id <= 0 then
               return Error_JSON ("Missing or invalid event id", AWS.Messages.S400);
            end if;
            return JSON_Response
              (Monitor.Database.Query_Event_Trace_JSON (DB_Path, Ev_Id));
         end;

      elsif URI = "/api/events/demo" and then Method = "POST" then
         --  Disabled outside --simulate mode for safety; keep implementation for future testing.
         if not Curr_Cfg.Simulate then
            return Error_JSON ("Demo event endpoint is disabled", AWS.Messages.S403);
         end if;
         declare
            Snap : constant Monitor.Types.Live_Snapshot :=
              Monitor.State.Live_State.Get_Snapshot;
         begin
            if Snap.KSEM_Stats.Connected and then Snap.KSEM.Valid then
               Monitor.State.Live_State.Request_Demo_Event;
               return JSON_Response
                 (To_Unbounded_String
                    ("{""status"":""recording"",""mode"":""live"",""duration_ms"":5000}"));
            else
               Monitor.State.Live_State.Push_Event
                 (Monitor.Events.Make_Synthetic_Demo_Event (Now));
               return JSON_Response
                 (To_Unbounded_String
                    ("{""status"":""recorded"",""mode"":""synthetic"",""duration_ms"":2000}"));
            end if;
         end;

      elsif URI = "/api/status" then
         declare
            Snap : constant Monitor.Types.Live_Snapshot :=
              Monitor.State.Live_State.Get_Snapshot;
            DB_S : constant Monitor.Types.DB_Stats :=
              Monitor.Database.Get_DB_Stats (DB_Path);
         begin
            return JSON_Response
              (Monitor.JSON.System_Status_JSON
                 (Snap           => Snap,
                  DB             => DB_S,
                  Inv_Int_Ms     => Curr_Cfg.Inverter_Interval_Ms,
                  Inv_DB_Int_Ms  => Curr_Cfg.Inverter_DB_Interval_Ms,
                  Inv_Tau_Ms     => Curr_Cfg.Inverter_Filter_Tau_Ms,
                  KSEM_Int_Ms    => Curr_Cfg.KSEM_Interval_Ms,
                  KSEM_DB_Int_Ms => Curr_Cfg.KSEM_DB_Interval_Ms,
                  KSEM_Tau_Ms    => Curr_Cfg.KSEM_Filter_Tau_Ms,
                  DB_Path        => DB_Path,
                  Retention_Days => Curr_Cfg.Retention_Days,
                  Max_Samples    => Curr_Cfg.Max_Samples,
                  Max_Events     => Curr_Cfg.Max_Events,
                  Thresholds     => Curr_Cfg.Events));
         end;

      elsif URI = "/api/export.csv" then
         declare
            Tbl_S   : constant String := AWS.Parameters.Get (Params, "table");
            From_Ms : constant Integer_64 :=
              Parse_I64_Param (Params, "from", Now - 86_400_000);
            To_Ms   : constant Integer_64 :=
              Parse_I64_Param (Params, "to", Now);
            Tbl     : Monitor.Database.Export_Table;
            Name    : Unbounded_String;
         begin
            if Tbl_S = "inverter" then
               Tbl  := Monitor.Database.Table_Inverter;
               Name := To_Unbounded_String ("kostal_inverter.csv");
            elsif Tbl_S = "mppt" then
               Tbl  := Monitor.Database.Table_MPPT;
               Name := To_Unbounded_String ("kostal_mppt.csv");
            elsif Tbl_S = "events" then
               Tbl  := Monitor.Database.Table_Events;
               Name := To_Unbounded_String ("kostal_events.csv");
            elsif Tbl_S = "hourly" then
               Tbl  := Monitor.Database.Table_Hourly;
               Name := To_Unbounded_String ("kostal_hourly_summary.csv");
            elsif Tbl_S = "daily" then
               Tbl  := Monitor.Database.Table_Daily;
               Name := To_Unbounded_String ("kostal_daily_summary.csv");
            elsif Tbl_S = "ksem" or else Tbl_S = "" then
               Tbl  := Monitor.Database.Table_KSEM;
               Name := To_Unbounded_String ("kostal_ksem.csv");
            else
               return Error_JSON ("Invalid table parameter", AWS.Messages.S400);
            end if;

            declare
               Max_Rows  : constant Positive :=
                 Parse_Pos_Param
                   (Params,
                    "limit",
                    Monitor.Database.Default_CSV_Max_Rows,
                    Monitor.Database.Max_CSV_Rows);
               Seq       : Unsigned_64;
               Row_Count : Natural := 0;
               Truncated : Boolean := False;
            begin
               Export_Seq.Next (Seq);
               declare
                  Now_Img  : constant String :=
                    Ada.Strings.Fixed.Trim (Now'Image, Ada.Strings.Left);
                  Seq_Img  : constant String :=
                    Ada.Strings.Fixed.Trim (Seq'Image, Ada.Strings.Left);
                  Tmp_Path : constant String :=
                    "/tmp/kostal_export_" & Now_Img & "_" & Seq_Img & ".csv";
               begin
                  Monitor.Database.Export_CSV_To_File
                    (DB_Path   => DB_Path,
                     Table     => Tbl,
                     From_Ms   => From_Ms,
                     To_Ms     => To_Ms,
                     File_Path => Tmp_Path,
                     Row_Count => Row_Count,
                     Truncated => Truncated,
                     Max_Rows  => Max_Rows);
                  declare
                     R : AWS.Response.Data := AWS.Response.File
                       (Content_Type  => "text/csv; charset=utf-8",
                        Filename      => Tmp_Path,
                        Status_Code   => AWS.Messages.S200,
                        Cache_Control => AWS.Messages.No_Store,
                        Once          => True,
                        Disposition   => AWS.Response.Attachment,
                        User_Filename => To_String (Name));
                  begin
                     Add_CORS (R);
                     AWS.Response.Set.Add_Header
                       (R, "X-CSV-Rows",
                        Ada.Strings.Fixed.Trim (Row_Count'Image, Ada.Strings.Left));
                     AWS.Response.Set.Add_Header
                       (R, "X-CSV-Row-Limit",
                        Ada.Strings.Fixed.Trim (Max_Rows'Image, Ada.Strings.Left));
                     AWS.Response.Set.Add_Header
                       (R, "X-CSV-Truncated",
                        (if Truncated then "true" else "false"));
                     return R;
                  end;
               exception
                  when others =>
                     if Ada.Directories.Exists (Tmp_Path) then
                        Ada.Directories.Delete_File (Tmp_Path);
                     end if;
                     raise;
               end;
            end;
         end;

      elsif URI'Length >= 5 and then URI (URI'First .. URI'First + 4) = "/api/" then
         return Error_JSON ("Not found", AWS.Messages.S404);
      end if;

      --  Static React SPA serving
      if not Is_Safe_Path (URI) then
         return Error_JSON ("Forbidden", AWS.Messages.S403);
      end if;

      declare
         Rel_Path : constant String := (if URI = "/" then "/index.html" else URI);
         Full     : constant String := Web_Dir & Rel_Path;
         Index    : constant String := Web_Dir & "/index.html";
      begin
         if Ada.Directories.Exists (Full)
           and then Ada.Directories.Kind (Full) = Ada.Directories.Ordinary_File
         then
            return AWS.Response.File
              (Content_Type => Guess_MIME (Full),
               Filename     => Full);
         elsif Ada.Directories.Exists (Index) then
            return AWS.Response.File
              (Content_Type => "text/html; charset=utf-8",
               Filename     => Index);
         else
            return AWS.Response.Build
              (Content_Type => "text/html; charset=utf-8",
               Message_Body =>
                 "<!doctype html><html><body style='font-family:sans-serif;padding:2rem'>" &
                 "<h1>kostal_monitor API active</h1>" &
                 "<p>React bundle not found at <code>" & Web_Dir & "</code>. " &
                 "Build it with <code>cd frontend && npm install && npm run build</code>.</p>" &
                 "<p><a href='/api/live'>/api/live</a> | <a href='/api/status'>/api/status</a></p>" &
                 "</body></html>",
               Status_Code  => AWS.Messages.S200);
         end if;
      end;
   exception
      when E : others =>
         return Error_JSON (Ada.Exceptions.Exception_Message (E), AWS.Messages.S500);
   end Handle_Request;

   -----------
   -- Start --
   -----------

   procedure Start (Cfg : Monitor.Config.App_Config) is
      AWS_Cfg : AWS.Config.Object := AWS.Config.Get_Current;
      Host    : constant String := To_String (Cfg.HTTP_Host);
   begin
      Curr_Cfg := Cfg;
      Monitor.Auth.Configure (To_String (Cfg.Auth_Password));
      AWS.Config.Set.Server_Name (AWS_Cfg, "kostal_monitor");
      if Host'Length > 0 and then Host /= "0.0.0.0" then
         AWS.Config.Set.Server_Host (AWS_Cfg, Host);
      end if;
      AWS.Config.Set.Server_Port (AWS_Cfg, Cfg.HTTP_Port);
      AWS.Config.Set.Max_Connection (AWS_Cfg, 16);
      AWS.Config.Set.Reuse_Address (AWS_Cfg, True);

      Monitor.WS.Start_Broadcaster;

      AWS.Server.Start
        (Web_Server => Server,
         Callback   => Handle_Request'Access,
         Config     => AWS_Cfg);
      Running := True;
   end Start;

   ----------
   -- Stop --
   ----------

   procedure Stop is
   begin
      if Running then
         Running := False;
         Monitor.WS.Stop_Broadcaster;
         AWS.Server.Shutdown (Server);
      end if;
   end Stop;

end Monitor.Web_Server;
