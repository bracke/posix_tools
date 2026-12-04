with Ada.Directories;
with Ada.Strings.Unbounded;
with AUnit.Assertions;
with Metadata_Checks.Ada_Lexing;
with Metadata_Checks.Catalog_Defaults;
with Metadata_Checks.Catalog_Defaults.Tests;
with Metadata_Checks.Continuous_Integration.Tests;
with Metadata_Checks.Source_Rules.Tests;
with Metadata_Checks.Warning_Policy.Tests;
with Regression_Registry.Tests;
with Test_Support;
with Ada.Real_Time;
with Ada.Command_Line;
with Hostkit.Process;
with Posix_Tools.Host_Adapters.Host;
with Project_Tools.Files;
with Project_Tools.Processes;
with Tooling_Support;

package body Basic_Tests.Tooling_Regressions is
   procedure Test_Catalog_Default_Parser (T : in out Fixture) is
      pragma Unreferenced (T);
   begin
      Metadata_Checks.Catalog_Defaults.Tests.Run;
   end Test_Catalog_Default_Parser;

   procedure Test_Warning_Policy_Parser (T : in out Fixture) is
      pragma Unreferenced (T);
   begin
      Metadata_Checks.Warning_Policy.Tests.Run;
   end Test_Warning_Policy_Parser;

   procedure Test_Source_Rules_Parser (T : in out Fixture) is
      pragma Unreferenced (T);
   begin
      Metadata_Checks.Source_Rules.Tests.Run;
   end Test_Source_Rules_Parser;

   procedure Test_Continuous_Integration_Paths (T : in out Fixture) is
      pragma Unreferenced (T);
   begin
      Metadata_Checks.Continuous_Integration.Tests.Run;
   end Test_Continuous_Integration_Paths;

   procedure Test_Ada_Lexing (T : in out Fixture) is
      pragma Unreferenced (T);
      Raw : constant String :=
        "Quote := '""'; After := 1; -- hidden" & Character'Val (10)
        & "Visible := 2;";
      View : constant String :=
        Metadata_Checks.Ada_Lexing.Code_View
          (Raw, Keep_String_Delimiters => False);
   begin
      AUnit.Assertions.Assert
        (Test_Support.Contains (View, "After := 1;"),
         "a double-quote character literal does not start a string");
      AUnit.Assertions.Assert
        (not Test_Support.Contains (View, "hidden"),
         "an Ada comment remains hidden after a character literal");
      AUnit.Assertions.Assert
        (Test_Support.Contains (View, "Visible := 2;"),
         "code after a character literal remains visible");
   end Test_Ada_Lexing;

   procedure Test_Bounded_Process_Capture (T : in out Fixture) is
      pragma Unreferenced (T);
      package Host renames Posix_Tools.Host_Adapters.Host;
      package Processes renames Project_Tools.Processes;
      use Ada.Strings.Unbounded;
      use type Host.Host_Kind;
      use type Hostkit.Process.Presence;
      use type Ada.Real_Time.Time;
      use type Ada.Real_Time.Time_Span;
      Root : constant String := Test_Support.Work_Path ("bounded-process-capture");
      Pid_Path : constant String := Root & "/pid";
      Marker : constant String := Root & "/leaked-descendant";
      Data : constant String := "a" & ASCII.NUL & "b" & ASCII.LF;
      Result : Processes.Captured_Process;
      Started, Timed_Out : Boolean;
      Began : Ada.Real_Time.Time;
   begin
      if Host.Current = Host.Windows then
         return;
      end if;
      declare
         Captured : constant Processes.Captured_Process := Tooling_Support.Capture_Within
           ("raw byte capture", "/bin/sh",
            Processes.Arguments ([Processes.Argument ("-c"), Processes.Argument ("cat; printf '\000\n'")]),
            Data, Timeout => 2.0);
      begin
         AUnit.Assertions.Assert
           (Captured.Status = 0 and then To_String (Captured.Output) = Data & ASCII.NUL & ASCII.LF,
            "bounded capture preserves input and output NUL bytes and final newlines");
      end;
      Test_Support.Delete_If_Exists (Root);
      Ada.Directories.Create_Path (Root);
      Began := Ada.Real_Time.Clock;
      Tooling_Support.Run_Within
        ("/bin/sh",
         Processes.Arguments
           ([Processes.Argument ("-c"),
             Processes.Argument
               ("printf '%s' $$ > ""$1""; (sleep 0.3; printf leaked > ""$2"") & kill -STOP $$"),
             Processes.Argument ("sh"), Processes.Argument (Pid_Path), Processes.Argument (Marker)]),
         0.1, Result, Started, Timed_Out);
      AUnit.Assertions.Assert
        (Started and then Timed_Out
         and then Ada.Real_Time.Clock - Began < Ada.Real_Time.To_Time_Span (3.0),
         "a stopped helper reaches its deadline instead of blocking the tooling driver");
      declare
         Pid : constant Integer := Integer'Value (Project_Tools.Files.Read_Raw_File (Pid_Path));
      begin
         AUnit.Assertions.Assert
           (Hostkit.Process.Presence_Of (Pid) = Hostkit.Process.Absent, "timed-out helper is reaped");
      end;
      delay 0.4;
      AUnit.Assertions.Assert
        (not Ada.Directories.Exists (Marker), "timeout ends descendants in the owned process group");
      Tooling_Support.Run_Within
        ("/bin/sh",
         Processes.Arguments
           ([Processes.Argument ("-c"), Processes.Argument ("(sleep 0.3; printf leaked > ""$1"") & exit 7"),
             Processes.Argument ("sh"), Processes.Argument (Marker)]),
         2.0, Result, Started, Timed_Out);
      AUnit.Assertions.Assert
        (Started and then not Timed_Out and then Result.Status = 7, "group cleanup preserves normal leader status");
      delay 0.4;
      AUnit.Assertions.Assert
        (not Ada.Directories.Exists (Marker), "a normally exiting leader does not leave descendants running");
      Began := Ada.Real_Time.Clock;
      Tooling_Support.Run_Within
        (Ada.Directories.Containing_Directory (Ada.Directories.Full_Name (Ada.Command_Line.Command_Name))
         & "/process_group_helper",
         Processes.Arguments ([Processes.Argument (Root & "/ready"), Processes.Argument (Marker)]),
         0.25, Result, Started, Timed_Out);
      AUnit.Assertions.Assert
        (Started and then Timed_Out and then To_String (Result.Output) = "moved" & ASCII.LF
         and then Ada.Real_Time.Clock - Began < Ada.Real_Time.To_Time_Span (1.5),
         "group cleanup also stops a leader that moved to another process group");
      delay 0.8;
      AUnit.Assertions.Assert
        (not Ada.Directories.Exists (Marker), "group cleanup still ends the moved leader's original descendants");
      Test_Support.Delete_If_Exists (Root);
   exception
      when others =>
         Test_Support.Delete_If_Exists (Root);
         raise;
   end Test_Bounded_Process_Capture;

   procedure Test_Work_Directory_Lifecycle (T : in out Fixture) is
      pragma Unreferenced (T);
      Directory : Test_Support.Work_Directory;
      First  : Ada.Strings.Unbounded.Unbounded_String;
      Second : Ada.Strings.Unbounded.Unbounded_String;
   begin
      First := Ada.Strings.Unbounded.To_Unbounded_String
        (Ada.Directories.Containing_Directory
           (Test_Support.Work_Path (Directory, "lifecycle-first")));
      Test_Support.Remove_Work_Directory (Directory);
      AUnit.Assertions.Assert
        (not Ada.Directories.Exists
           (Ada.Strings.Unbounded.To_String (First)),
         "test work directory is removed");
      Test_Support.Prepare_Work_Directory (Directory);
      Second := Ada.Strings.Unbounded.To_Unbounded_String
        (Ada.Directories.Containing_Directory
           (Test_Support.Work_Path (Directory, "lifecycle-second")));
      AUnit.Assertions.Assert
        (Ada.Directories.Exists
           (Ada.Strings.Unbounded.To_String (Second)),
         "test work directory can be removed and prepared again");
      Test_Support.Remove_Work_Directory (Directory);
   exception
      when others =>
         Test_Support.Remove_Work_Directory_Safely (Directory);
         raise;
   end Test_Work_Directory_Lifecycle;

   procedure Test_Regression_Registry_Parser (T : in out Fixture) is
      pragma Unreferenced (T);
   begin
      Regression_Registry.Tests.Run;
   end Test_Regression_Registry_Parser;

   procedure Test_Sed_Catalog_Defaults (T : in out Fixture) is
      pragma Unreferenced (T);
   begin
      Metadata_Checks.Catalog_Defaults.Require_Matching_Defaults
        ("tools/sed/share/sed/messages/catalog.txt",
         "tools/sed/src/library/sed-localization-defaults.adb");
   end Test_Sed_Catalog_Defaults;

   procedure Test_Awk_Catalog_Defaults (T : in out Fixture) is
      pragma Unreferenced (T);
   begin
      Metadata_Checks.Catalog_Defaults.Require_Matching_Defaults
        ("tools/awk/resources/messages/catalog.txt",
         "tools/awk/src/library/awk_cli-localization-defaults.adb");
   end Test_Awk_Catalog_Defaults;
end Basic_Tests.Tooling_Regressions;
