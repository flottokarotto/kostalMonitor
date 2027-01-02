--  Monitor.Auth - Implementation
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Ada.Characters.Handling;
with Ada.Streams;
with Ada.Streams.Stream_IO;
with Ada.Strings;
with Ada.Strings.Fixed;
with Ada.Text_IO;
with Ada.Exceptions;
with AWS.Headers;

with Monitor.Time;

package body Monitor.Auth is

   use type Interfaces.Integer_64;
   use type Interfaces.Unsigned_8;

   Max_Sessions   : constant := 32;
   Max_Fail_Burst : constant Natural := 5;
   Lockout_Ms     : constant Interfaces.Integer_64 := 10_000;

   subtype Token_String is String (1 .. Token_Length);

   type Session_Slot is record
      Token           : Token_String := [others => '0'];
      Expires_Mono_Ms : Interfaces.Integer_64 := 0;
      Valid           : Boolean := False;
   end record;

   type Session_Array is array (0 .. Max_Sessions - 1) of Session_Slot;

   Hex_Chars : constant String (1 .. 16) := "0123456789abcdef";

   function Generate_Token return Token_String is
      use Ada.Streams;
      use Ada.Streams.Stream_IO;
      F     : File_Type;
      Bytes : Stream_Element_Array (1 .. 32);
      Last  : Stream_Element_Offset;
      Out_T : Token_String := [others => '0'];
   begin
      Open (F, In_File, "/dev/urandom");
      Read (F, Bytes, Last);
      Close (F);
      if Last /= Bytes'Last then
         raise Program_Error with "Short read from /dev/urandom";
      end if;
      for I in Bytes'Range loop
         declare
            B   : constant Natural := Natural (Bytes (I));
            Pos : constant Positive := Natural (I - Bytes'First) * 2 + 1;
         begin
            Out_T (Pos)     := Hex_Chars (B / 16 + 1);
            Out_T (Pos + 1) := Hex_Chars (B mod 16 + 1);
         end;
      end loop;
      return Out_T;
   exception
      when E : others =>
         if Is_Open (F) then
            Close (F);
         end if;
         Ada.Text_IO.Put_Line
           (Ada.Text_IO.Standard_Error,
            "[auth] token generation failed: " & Ada.Exceptions.Exception_Message (E));
         raise;
   end Generate_Token;

   protected Auth_Store is
      procedure Set_Password (Pwd : String);
      function Enabled return Boolean;
      function Check_Password (Candidate : String) return Boolean;
      procedure Attempt_Login
        (Candidate   : String;
         Now_Mono_Ms : Interfaces.Integer_64;
         New_Token   : Token_String;
         Result      : out Login_Result;
         Issued      : out Unbounded_String);
      function Check_Token
        (Token       : String;
         Now_Mono_Ms : Interfaces.Integer_64) return Boolean;
      procedure Remove_Token (Token : String);
   private
      Password        : Unbounded_String;
      Sessions        : Session_Array;
      Next_Slot       : Natural := 0;
      Failed_Attempts : Natural := 0;
      Lockout_Until   : Interfaces.Integer_64 := 0;
   end Auth_Store;

   protected body Auth_Store is

      procedure Set_Password (Pwd : String) is
      begin
         Password        := To_Unbounded_String (Pwd);
         Sessions        := [others => <>];
         Next_Slot       := 0;
         Failed_Attempts := 0;
         Lockout_Until   := 0;
      end Set_Password;

      function Enabled return Boolean is
      begin
         return Length (Password) > 0;
      end Enabled;

      function Check_Password (Candidate : String) return Boolean is
      begin
         if Length (Password) = 0 then
            return True;
         end if;
         return Constant_Time_Equals (Candidate, To_String (Password));
      end Check_Password;

      procedure Attempt_Login
        (Candidate   : String;
         Now_Mono_Ms : Interfaces.Integer_64;
         New_Token   : Token_String;
         Result      : out Login_Result;
         Issued      : out Unbounded_String)
      is
      begin
         Issued := Null_Unbounded_String;

         if Length (Password) = 0 then
            Result := Login_OK;
            return;
         end if;

         if Now_Mono_Ms < Lockout_Until then
            Result := Login_Rate_Limited;
            return;
         end if;

         if Constant_Time_Equals (Candidate, To_String (Password)) then
            Failed_Attempts := 0;
            Lockout_Until   := 0;
            Sessions (Next_Slot) :=
              (Token           => New_Token,
               Expires_Mono_Ms => Now_Mono_Ms + Session_TTL_Ms,
               Valid           => True);
            Next_Slot := (Next_Slot + 1) mod Max_Sessions;
            Issued    := To_Unbounded_String (New_Token);
            Result    := Login_OK;
         else
            Failed_Attempts := Failed_Attempts + 1;
            if Failed_Attempts >= Max_Fail_Burst then
               Lockout_Until   := Now_Mono_Ms + Lockout_Ms;
               Failed_Attempts := 0;
               Result          := Login_Rate_Limited;
            else
               Result := Login_Invalid;
            end if;
         end if;
      end Attempt_Login;

      function Check_Token
        (Token       : String;
         Now_Mono_Ms : Interfaces.Integer_64) return Boolean
      is
         Matched : Boolean := False;
      begin
         if Token'Length /= Token_Length then
            return False;
         end if;

         for S of Sessions loop
            if S.Valid
              and then Now_Mono_Ms <= S.Expires_Mono_Ms
              and then Constant_Time_Equals (Token, S.Token)
            then
               Matched := True;
            end if;
         end loop;
         return Matched;
      end Check_Token;

      procedure Remove_Token (Token : String) is
      begin
         if Token'Length /= Token_Length then
            return;
         end if;

         for S of Sessions loop
            if S.Valid and then Constant_Time_Equals (Token, S.Token) then
               S.Valid := False;
            end if;
         end loop;
      end Remove_Token;

   end Auth_Store;

   ---------------
   -- Configure --
   ---------------

   procedure Configure (Password : String) is
   begin
      Auth_Store.Set_Password (Password);
   end Configure;

   ----------------
   -- Is_Enabled --
   ----------------

   function Is_Enabled return Boolean is
   begin
      return Auth_Store.Enabled;
   end Is_Enabled;

   --------------------------
   -- Constant_Time_Equals --
   --------------------------

   function Constant_Time_Equals (Left, Right : String) return Boolean is
      Max_Len : constant Natural := Natural'Max (Left'Length, Right'Length);
      Diff    : Interfaces.Unsigned_8 :=
        (if Left'Length = Right'Length then 0 else 1);
   begin
      for I in 0 .. Max_Len - 1 loop
         declare
            L : constant Interfaces.Unsigned_8 :=
              (if I < Left'Length
               then Character'Pos (Left (Left'First + I))
               else 0);
            R : constant Interfaces.Unsigned_8 :=
              (if I < Right'Length
               then Character'Pos (Right (Right'First + I))
               else 0);
         begin
            Diff := Diff or (L xor R);
         end;
      end loop;
      return Diff = 0;
   end Constant_Time_Equals;

   ---------------------
   -- Verify_Password --
   ---------------------

   function Verify_Password (Candidate : String) return Boolean is
   begin
      return Auth_Store.Check_Password (Candidate);
   end Verify_Password;

   ---------------
   -- Try_Login --
   ---------------

   procedure Try_Login
     (Password    : String;
      Now_Mono_Ms : Interfaces.Integer_64;
      Result      : out Login_Result;
      Token       : out Unbounded_String)
   is
      Fresh : constant Token_String := Generate_Token;
   begin
      Auth_Store.Attempt_Login (Password, Now_Mono_Ms, Fresh, Result, Token);
   end Try_Login;

   --------------------
   -- Validate_Token --
   --------------------

   function Validate_Token
     (Token       : String;
      Now_Mono_Ms : Interfaces.Integer_64) return Boolean
   is
   begin
      return Auth_Store.Check_Token (Token, Now_Mono_Ms);
   end Validate_Token;

   ------------------
   -- Revoke_Token --
   ------------------

   procedure Revoke_Token (Token : String) is
   begin
      Auth_Store.Remove_Token (Token);
   end Revoke_Token;

   --------------------------
   -- Extract_Cookie_Value --
   --------------------------

   function Extract_Cookie_Value
     (Cookie_Header : String;
      Name          : String) return String
   is
      Pos  : Positive := Cookie_Header'First;
      Semi : Natural;
      Eq   : Natural;
   begin
      if Cookie_Header'Length = 0 or else Name'Length = 0 then
         return "";
      end if;

      while Pos <= Cookie_Header'Last loop
         Semi := Ada.Strings.Fixed.Index (Cookie_Header, ";", Pos);
         declare
            Stop : constant Natural :=
              (if Semi = 0 then Cookie_Header'Last else Semi - 1);
            Pair : constant String :=
              Ada.Strings.Fixed.Trim (Cookie_Header (Pos .. Stop), Ada.Strings.Both);
         begin
            Eq := Ada.Strings.Fixed.Index (Pair, "=");
            if Eq > Pair'First then
               declare
                  K : constant String :=
                    Ada.Strings.Fixed.Trim (Pair (Pair'First .. Eq - 1), Ada.Strings.Both);
               begin
                  if K = Name then
                     return Ada.Strings.Fixed.Trim
                       (Pair (Eq + 1 .. Pair'Last), Ada.Strings.Both);
                  end if;
               end;
            end if;
         end;
         exit when Semi = 0;
         Pos := Semi + 1;
      end loop;
      return "";
   end Extract_Cookie_Value;

   ------------------------
   -- Get_Session_Cookie --
   ------------------------

   function Get_Session_Cookie (Request : AWS.Status.Data) return String is
      H : constant String :=
        AWS.Headers.Get_Values (AWS.Status.Header (Request), "Cookie");
   begin
      return Extract_Cookie_Value (H, Cookie_Name);
   end Get_Session_Cookie;

   ---------------------------
   -- Is_Request_Authorized --
   ---------------------------

   function Is_Request_Authorized (Request : AWS.Status.Data) return Boolean is
      use type AWS.Status.Authorization_Type;
   begin
      if not Is_Enabled then
         return True;
      end if;

      --  1. Session cookie (browser SPA, CSV downloads, WebSocket /ws)
      declare
         Tok : constant String := Get_Session_Cookie (Request);
      begin
         if Tok'Length > 0
           and then Validate_Token (Tok, Monitor.Time.Monotonic_Ms)
         then
            return True;
         end if;
      end;

      --  2. Authorization: Bearer <password> (Prometheus, Home Assistant, curl)
      declare
         Auth_Hdr : constant String :=
           Ada.Strings.Fixed.Trim
             (AWS.Headers.Get_Values (AWS.Status.Header (Request), "Authorization"),
              Ada.Strings.Both);
      begin
         if Auth_Hdr'Length > 7
           and then Ada.Characters.Handling.To_Lower
                      (Auth_Hdr (Auth_Hdr'First .. Auth_Hdr'First + 6)) = "bearer "
         then
            declare
               Secret : constant String :=
                 Ada.Strings.Fixed.Trim
                   (Auth_Hdr (Auth_Hdr'First + 7 .. Auth_Hdr'Last),
                    Ada.Strings.Both);
            begin
               if Verify_Password (Secret) then
                  return True;
               end if;
            end;
         end if;
      end;

      --  3. HTTP Basic Auth (any username, password = auth_password)
      if AWS.Status.Authorization_Mode (Request) = AWS.Status.Basic then
         if Verify_Password (AWS.Status.Authorization_Password (Request)) then
            return True;
         end if;
      end if;

      return False;
   end Is_Request_Authorized;

   ----------------------
   -- Is_HTTPS_Request --
   ----------------------

   function Is_HTTPS_Request (Request : AWS.Status.Data) return Boolean is
      Proto : constant String :=
        Ada.Characters.Handling.To_Lower
          (Ada.Strings.Fixed.Trim
             (AWS.Headers.Get_Values (AWS.Status.Header (Request), "X-Forwarded-Proto"),
              Ada.Strings.Both));
   begin
      return Proto = "https";
   end Is_HTTPS_Request;

end Monitor.Auth;
