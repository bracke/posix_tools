with Ada.Environment_Variables;
with Ada.Strings.Unbounded;
with Hostkit;
with Hostkit.Descriptors;
with Hostkit.Spawn;
with Hostkit.Spawn.Supervision;
with Hostkit.Signals;
with Ada.Real_Time;
with Posix_Tools.Host_Adapters.Environment;
with Posix_Tools.Text.Numeric_Images;

package body Posix_Tools.Host_Adapters.Processes is
   function Equal_Position (Text : String) return Natural is
   begin
      for I in Text'Range loop
         if Text (I) = '=' then
            return I;
         end if;
      end loop;
      return 0;
   end Equal_Position;

   function To_Host_Arguments (Arguments : Posix_Tools.Arguments.Vector) return Hostkit.String_Vectors.Vector is
      use Ada.Strings.Unbounded;
      Result : Hostkit.String_Vectors.Vector;
   begin
      for I in 1 .. Natural (Arguments.Length) loop
         Result.Append (To_Unbounded_String (Arguments.Element (I)));
      end loop;
      return Result;
   end To_Host_Arguments;

   procedure Clear_Pairs (Pairs : Posix_Tools.Arguments.Vector) is
   begin
      for I in 1 .. Natural (Pairs.Length) loop
         declare
            Pair  : constant String := Pairs.Element (I);
            Equal : constant Natural := Equal_Position (Pair);
         begin
            if Equal > Pair'First then
               Ada.Environment_Variables.Clear (Pair (Pair'First .. Equal - 1));
            end if;
         end;
      end loop;
   end Clear_Pairs;

   procedure Set_Pairs (Pairs : Posix_Tools.Arguments.Vector) is
   begin
      for I in 1 .. Natural (Pairs.Length) loop
         declare
            Pair  : constant String := Pairs.Element (I);
            Equal : constant Natural := Equal_Position (Pair);
         begin
            if Equal > Pair'First then
               Ada.Environment_Variables.Set (Pair (Pair'First .. Equal - 1), Pair (Equal + 1 .. Pair'Last));
            end if;
         end;
      end loop;
   end Set_Pairs;

   function Execute_Child
     (Utility : String;
      Arguments : Posix_Tools.Arguments.Vector;
      Output_Path : String;
      Redirect_Output, Redirect_Error : Boolean;
      Timeout_Ms : Natural;
      Cancelled : Cancel_Check;
      Timed_Out : out Boolean) return Posix_Tools.Process_Results.Outcome;

   function Run
     (Utility   : String;
      Arguments : Posix_Tools.Arguments.Vector) return Posix_Tools.Process_Results.Outcome
   is
   begin
      return Run_With_Redirected_Output (Utility, Arguments, "", False, False);
   exception
      when others =>
         --  intentional terminal exception barrier
         return (Kind => Posix_Tools.Process_Results.Host_Error);
   end Run;

   function Run
     (Utility     : String;
      Arguments   : Posix_Tools.Arguments.Vector;
      Exit_Status : out Integer) return Boolean
   is
      Result : constant Posix_Tools.Process_Results.Outcome := Run (Utility, Arguments);
   begin
      Exit_Status := Posix_Tools.Process_Results.Shell_Status (Result);
      return Posix_Tools.Process_Results.Started (Result);
   end Run;

   function Run_With_Environment
     (Utility     : String;
      Arguments   : Posix_Tools.Arguments.Vector;
      Environment : Posix_Tools.Arguments.Vector;
      Exit_Status : out Integer) return Boolean
   is
      Original : constant Posix_Tools.Arguments.Vector := Posix_Tools.Host_Adapters.Environment.Pairs;
      Started  : Boolean := False;
   begin
      Clear_Pairs (Original);
      Set_Pairs (Environment);
      Started := Run (Utility, Arguments, Exit_Status);
      Clear_Pairs (Environment);
      Set_Pairs (Original);
      return Started;
   exception
      when others =>
         Clear_Pairs (Environment);
         Set_Pairs (Original);
         Exit_Status := 125;
      return False;
   end Run_With_Environment;

   function Run_With_Nice_Adjustment
     (Utility     : String;
      Arguments   : Posix_Tools.Arguments.Vector;
      Adjustment  : Integer;
      Exit_Status : out Integer) return Boolean
   is
      Effective : Posix_Tools.Arguments.Vector :=
        ["-n", Posix_Tools.Text.Numeric_Images.Integer_Image (Adjustment), Utility];
   begin
      for Argument of Arguments loop
         Effective.Append (Argument);
      end loop;
      return Run ("nice", Effective, Exit_Status);
   end Run_With_Nice_Adjustment;

   function Run_With_Timeout
     (Utility     : String;
      Arguments   : Posix_Tools.Arguments.Vector;
      Timeout_Ms  : Natural;
      Exit_Status : out Integer;
      Timed_Out   : out Boolean;
      Cancelled   : Cancel_Check := null) return Boolean
   is
      Result : constant Posix_Tools.Process_Results.Outcome :=
        Execute_Child (Utility, Arguments, "", False, False, Timeout_Ms, Cancelled, Timed_Out);
   begin
      Exit_Status := Posix_Tools.Process_Results.Shell_Status (Result);
      return Posix_Tools.Process_Results.Started (Result);
   end Run_With_Timeout;

   function Execute_Child
     (Utility : String;
      Arguments : Posix_Tools.Arguments.Vector;
      Output_Path : String;
      Redirect_Output, Redirect_Error : Boolean;
      Timeout_Ms : Natural;
      Cancelled : Cancel_Check;
      Timed_Out : out Boolean) return Posix_Tools.Process_Results.Outcome
   is
      package Descriptors renames Hostkit.Descriptors;
      package Spawn renames Hostkit.Spawn;
      use type Ada.Real_Time.Time;

      Host_Arguments : constant Hostkit.String_Vectors.Vector := To_Host_Arguments (Arguments);
      Output_File    : Descriptors.Descriptor := Descriptors.Invalid;
      Options        : Spawn.Options;
      Child          : Spawn.Process_Handle;
      Started        : Spawn.Spawn_Outcome;
      Status         : Spawn.Status;

      procedure Stop_Child (Graceful : Boolean) is
      begin
         if Spawn.Is_Valid (Child) then
            declare
               Stopped : Boolean := False;
               Exited : Boolean := False;
            begin
               if Graceful then
                  Stopped := Hostkit.Signals.Send_To_Process
                    (Spawn.Process_Id (Child), Hostkit.Signals.Signal_Terminate);
                  declare
                     Deadline : constant Ada.Real_Time.Time :=
                       Ada.Real_Time.Clock + Ada.Real_Time.Milliseconds (50);
                  begin
                     loop
                        if not Spawn.Observe_Exit (Child, Exited) then
                           Status.State := Spawn.Wait_Lost;
                           return;
                        end if;
                        exit when Exited or else Ada.Real_Time.Clock >= Deadline;
                        delay 0.005;
                     end loop;
                  end;
               end if;
               if not Exited then
                  Stopped := Spawn.Supervision.Stop_Now (Child);
               end if;
               if Stopped or else Exited then
                  while Spawn.Wait (Child, Spawn.Wait_Block, Status) loop
                     exit when Status.State in Spawn.Wait_Exited | Spawn.Wait_Signalled | Spawn.Wait_Lost;
                  end loop;
               end if;
            end;
         end if;
      end Stop_Child;
   begin
      Timed_Out := False;
      if Redirect_Output then
         if Output_Path = ""
           or else not Descriptors.Open_File (Output_Path, Descriptors.Open_Write_Append, Output_File)
         then
            return (Kind => Posix_Tools.Process_Results.Not_Executable);
         end if;
      end if;

      if Redirect_Output then
         Options.Output := Output_File;
      end if;

      if Redirect_Error then
         Options.Error_Output := (if Redirect_Output then Output_File else Descriptors.Standard_Output);
      end if;

      Options.Reset_Signals := False;
      Started := Spawn.Start (Utility, Host_Arguments, Options, Child);
      Descriptors.Close (Output_File);

      case Started is
         when Spawn.Spawn_Ok =>
            null;
         when Spawn.Spawn_Not_Found =>
            return (Kind => Posix_Tools.Process_Results.Not_Found);
         when Spawn.Spawn_Denied | Spawn.Spawn_Not_Executable =>
            return (Kind => Posix_Tools.Process_Results.Not_Executable);
         when Spawn.Spawn_Failed =>
            return (Kind => Posix_Tools.Process_Results.Host_Error);
      end case;

      --  Every entry point shares lookup, launch classification, and terminal
      --  waiting. Timed runs poll the same child and preserve its actual status.
      declare
         Polling : constant Boolean := Timeout_Ms > 0 or else Cancelled /= null;
         Deadline : constant Ada.Real_Time.Time :=
           Ada.Real_Time.Clock + Ada.Real_Time.Milliseconds (Timeout_Ms);
      begin
         loop
            if not Spawn.Wait (Child, (if Polling then Spawn.Wait_Poll else Spawn.Wait_Block), Status) then
               Stop_Child (Graceful => False);
               Spawn.Release (Child);
               return (Kind => Posix_Tools.Process_Results.Host_Error);
            end if;
            exit when Status.State in Spawn.Wait_Exited | Spawn.Wait_Signalled | Spawn.Wait_Lost;
            if Polling then
               if (Timeout_Ms > 0 and then Ada.Real_Time.Clock >= Deadline)
                 or else (Cancelled /= null and then Cancelled.all)
               then
                  Timed_Out := True;
                  Stop_Child (Graceful => True);
                  exit;
               end if;
               delay 0.005;
            end if;
         end loop;
      end;
      Spawn.Release (Child);

      case Status.State is
         when Spawn.Wait_Exited =>
            return (Kind => Posix_Tools.Process_Results.Exited, Exit_Code => Status.Exit_Code);
         when Spawn.Wait_Signalled =>
            return (Kind => Posix_Tools.Process_Results.Signalled, Signal_Number => Status.Raw_Signal_Number);
         when others =>
            return (Kind => Posix_Tools.Process_Results.Host_Error);
      end case;

   exception
      when others =>
         Hostkit.Descriptors.Close (Output_File);
         Timed_Out := False;
         Stop_Child (Graceful => False);
         Spawn.Release (Child);
         return (Kind => Posix_Tools.Process_Results.Host_Error);
   end Execute_Child;

   function Run_With_Redirected_Output
     (Utility         : String;
      Arguments       : Posix_Tools.Arguments.Vector;
      Output_Path     : String;
      Redirect_Output : Boolean;
      Redirect_Error  : Boolean) return Posix_Tools.Process_Results.Outcome
   is
      Timed_Out : Boolean;
   begin
      return Execute_Child (Utility, Arguments, Output_Path, Redirect_Output, Redirect_Error, 0, null, Timed_Out);
   end Run_With_Redirected_Output;

   function Run_With_Redirected_Output
     (Utility         : String;
      Arguments       : Posix_Tools.Arguments.Vector;
      Output_Path     : String;
      Redirect_Output : Boolean;
      Redirect_Error  : Boolean;
      Exit_Status     : out Integer) return Boolean
   is
      Result : constant Posix_Tools.Process_Results.Outcome :=
        Run_With_Redirected_Output (Utility, Arguments, Output_Path, Redirect_Output, Redirect_Error);
   begin
      Exit_Status := Posix_Tools.Process_Results.Shell_Status (Result);
      return Posix_Tools.Process_Results.Started (Result);
   end Run_With_Redirected_Output;
end Posix_Tools.Host_Adapters.Processes;
