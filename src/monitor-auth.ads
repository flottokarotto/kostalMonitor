--  Monitor.Auth - Optional single-password login & session token store
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with AWS.Status;
with Interfaces;

package Monitor.Auth is

   Cookie_Name    : constant String := "kostal_session";
   Token_Length   : constant := 64;
   Session_TTL_Ms : constant Interfaces.Integer_64 := 2_592_000_000;  --  30 days

   type Login_Result is (Login_OK, Login_Invalid, Login_Rate_Limited);

   procedure Configure (Password : String);

   function Is_Enabled return Boolean;

   function Constant_Time_Equals (Left, Right : String) return Boolean;

   function Verify_Password (Candidate : String) return Boolean;

   procedure Try_Login
     (Password    : String;
      Now_Mono_Ms : Interfaces.Integer_64;
      Result      : out Login_Result;
      Token       : out Unbounded_String);

   function Validate_Token
     (Token       : String;
      Now_Mono_Ms : Interfaces.Integer_64) return Boolean;

   procedure Revoke_Token (Token : String);

   function Extract_Cookie_Value
     (Cookie_Header : String;
      Name          : String) return String;

   function Get_Session_Cookie (Request : AWS.Status.Data) return String;

   function Is_Request_Authorized (Request : AWS.Status.Data) return Boolean;

   function Is_HTTPS_Request (Request : AWS.Status.Data) return Boolean;

end Monitor.Auth;
