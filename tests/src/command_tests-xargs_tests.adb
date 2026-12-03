with AUnit.Assertions;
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
   end Test_Typed_Process_Outcomes;

   procedure Test_Xargs_Continues_After_Failure (T : in out Fixture) is separate;
end Command_Tests.Xargs_Tests;
