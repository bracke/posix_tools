with AUnit.Assertions;
with Ada.Environment_Variables;
with Ada.Directories;
with Posix_Tools.Host_Adapters.File_System;
with Posix_Tools.Commands.Results;
with Posix_Tools.Commands.Xargs;
with Posix_Tools.Exit_Status;
with Test_Contexts;
with Test_Support;
with Posix_Tools.Arguments;
with Posix_Tools.Host_Adapters.Host;
with Posix_Tools.Host_Adapters.Processes;
with Posix_Tools.Process_Results;
with Command_Tests.Support;

package body Command_Tests.Xargs_Tests is
   use type Posix_Tools.Exit_Status.Code;
   use Command_Tests.Support;

   procedure Test_Typed_Process_Outcomes (T : in out Fixture) is
      pragma Unreferenced (T);
      package P renames Posix_Tools.Process_Results;
      package Host renames Posix_Tools.Host_Adapters.Host;
      use type P.Result_Kind;
      use type Host.Host_Kind;
      type Status_List is array (Positive range <>) of Integer;
      Codes : constant Status_List := [0, 126, 127, 143, 254, 255];
   begin
      --  Signal termination is a POSIX host boundary; the portable classifier
      --  is separately tested for every child exit code on all hosts.
      if Host.Current = Host.Windows then
         return;
      end if;
      for Code of Codes loop
         declare
            Result : constant P.Outcome := Posix_Tools.Host_Adapters.Processes.Run
              ("/bin/sh", ["-c", "exit" & Integer'Image (Code)]);
         begin
            AUnit.Assertions.Assert
              (Result.Kind = P.Exited and then Result.Exit_Code = Code,
               "real host termination preserves an ordinary child exit code");
         end;
      end loop;
      declare
         Signal : constant P.Outcome := Posix_Tools.Host_Adapters.Processes.Run
           ("/bin/sh", ["-c", "kill -TERM $$"]);
         Missing : constant P.Outcome := Posix_Tools.Host_Adapters.Processes.Run
           (Test_Support.Work_Path ("missing-typed-process"), Posix_Tools.Arguments.Empty);
      begin
         AUnit.Assertions.Assert
           (Signal.Kind = P.Signalled and then Signal.Signal_Number = 15
            and then Missing.Kind = P.Not_Found,
            "real host signal and failed launch remain distinguishable");
      end;
      declare
         Continued : constant P.Outcome := Posix_Tools.Host_Adapters.Processes.Run
           ("/bin/sh", ["-c", "for n in 1 2; do (/bin/sleep 0.1; kill -CONT $$) & kill -STOP $$; done; exit 37"]);
      begin
         AUnit.Assertions.Assert
           (Continued.Kind = P.Exited and then Continued.Exit_Code = 37,
            "stops and continuations do not finish a utility or discard its eventual exit code");
      end;
      declare
         Root : constant String := Test_Support.Work_Path ("process-lookup-permissions");
         Blocked : constant String := Root & "/blocked-command";
         Path_Defined : constant Boolean := Ada.Environment_Variables.Exists ("PATH");
         Original_Path : constant String := Ada.Environment_Variables.Value ("PATH", "");
         Explicit, Redirected, On_Path, Missing, Fallback : P.Outcome;
         Timed_Ran, Timed_Out : Boolean;
         Timed_Status : Integer;

         procedure Restore_Path is
         begin
            if Path_Defined then
               Ada.Environment_Variables.Set ("PATH", Original_Path);
            else
               Ada.Environment_Variables.Clear ("PATH");
            end if;
         end Restore_Path;
      begin
         Ada.Directories.Create_Path (Root & "/later");
         Test_Support.Write_File (Blocked, "#!/bin/sh" & ASCII.LF & "exit 0" & ASCII.LF);
         Test_Support.Write_File (Root & "/later/blocked-command", "#!/bin/sh" & ASCII.LF & "exit 17" & ASCII.LF);
         AUnit.Assertions.Assert
           (Posix_Tools.Host_Adapters.File_System.Set_Permissions (Blocked, 8#644#)
            and then Posix_Tools.Host_Adapters.File_System.Set_Permissions (Root & "/later/blocked-command", 8#755#),
            "prepare executable lookup permissions");
         Explicit := Posix_Tools.Host_Adapters.Processes.Run (Blocked, Posix_Tools.Arguments.Empty);
         Redirected := Posix_Tools.Host_Adapters.Processes.Run_With_Redirected_Output
           (Blocked, Posix_Tools.Arguments.Empty, Root & "/output", True, False);
         Timed_Ran := Posix_Tools.Host_Adapters.Processes.Run_With_Timeout
           (Blocked, Posix_Tools.Arguments.Empty, 100, Timed_Status, Timed_Out);
         AUnit.Assertions.Assert
           (not Timed_Ran and then Timed_Status = 126 and then not Timed_Out,
            "timed explicit launch preserves permission failure");
         Ada.Environment_Variables.Set ("PATH", Root);
         On_Path := Posix_Tools.Host_Adapters.Processes.Run ("blocked-command", Posix_Tools.Arguments.Empty);
         Timed_Ran := Posix_Tools.Host_Adapters.Processes.Run_With_Timeout
           ("blocked-command", Posix_Tools.Arguments.Empty, 100, Timed_Status, Timed_Out);
         AUnit.Assertions.Assert
           (not Timed_Ran and then Timed_Status = 126 and then not Timed_Out,
            "timed PATH launch preserves permission failure");
         Missing := Posix_Tools.Host_Adapters.Processes.Run ("absent-command", Posix_Tools.Arguments.Empty);
         Ada.Environment_Variables.Set ("PATH", Root & ":" & Root & "/later");
         Fallback := Posix_Tools.Host_Adapters.Processes.Run ("blocked-command", Posix_Tools.Arguments.Empty);
         Restore_Path;
         Test_Support.Delete_If_Exists (Root);
         AUnit.Assertions.Assert
           (Explicit.Kind = P.Not_Executable and then Redirected.Kind = P.Not_Executable
            and then On_Path.Kind = P.Not_Executable and then Missing.Kind = P.Not_Found
            and then Fallback.Kind = P.Exited and then Fallback.Exit_Code = 17,
            "all launch entry points preserve permission failures and continue PATH search for executable candidates");
      exception
         when others =>
            Restore_Path;
            Test_Support.Delete_If_Exists (Root);
            raise;
      end;
      declare
         Code : Integer;
         Expired, Ran : Boolean;
      begin
         Ran := Posix_Tools.Host_Adapters.Processes.Run_With_Timeout
           ("/bin/sh", ["-c", "exit 19"], 0, Code, Expired);
         AUnit.Assertions.Assert (Ran and then Code = 19 and then not Expired, "zero timeout permits normal exit");
         Ran := Posix_Tools.Host_Adapters.Processes.Run_With_Timeout
           ("/bin/sh", ["-c", "trap 'exit 23' TERM; while :; do :; done"], 100, Code, Expired);
         AUnit.Assertions.Assert (Ran and then Expired and then Code = 23, "timeout preserves a TERM handler's exit");
         Ran := Posix_Tools.Host_Adapters.Processes.Run_With_Timeout
           ("/bin/sh", ["-c", "trap '' TERM; while :; do :; done"], 100, Code, Expired);
         AUnit.Assertions.Assert (Ran and then Expired and then Code = 137, "timeout escalates when TERM is ignored");
      end;
   end Test_Typed_Process_Outcomes;

   procedure Test_Xargs_Continues_After_Failure (T : in out Fixture) is separate;
end Command_Tests.Xargs_Tests;
