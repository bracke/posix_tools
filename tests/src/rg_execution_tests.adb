with Ada.Directories;
with Ada.Strings.Unbounded;
with AUnit.Assertions;
with Posix_Tools.Arguments;
with Posix_Tools.Commands.Results;
with Posix_Tools.Commands.Rg;
with Posix_Tools.Commands.Rg.Diagnostics;
with Posix_Tools.Commands.Rg.Options;
with Posix_Tools.Exit_Status;
with Posix_Tools.Host_Adapters.Temporary_Storage;
with Project_Tools.Files;
with Test_Contexts;
with Test_Support;
with Zlib;

package body Rg_Execution_Tests is
   use Ada.Strings.Unbounded;
   use type Posix_Tools.Exit_Status.Code;
   use type Zlib.Status_Code;

   package Storage renames Posix_Tools.Host_Adapters.Temporary_Storage;
   package Diagnostics renames Posix_Tools.Commands.Rg.Diagnostics;
   LF : constant Character := ASCII.LF;
   Injected_Failure : exception;

   --  A portable preprocessor double that writes to the actual owned path.
   type Transform_Context is new Test_Contexts.Capturing_Context with record
      Temporary_Path : Unbounded_String;
   end record;

   overriding function Execute_Utility_With_Redirected_Output
     (Self            : in out Transform_Context;
      Utility         : String;
      Arguments       : Posix_Tools.Arguments.Vector;
      Output_Path     : String;
      Redirect_Output : Boolean;
      Redirect_Error  : Boolean;
      Exit_Status     : out Integer) return Boolean;

   overriding function Execute_Utility_With_Redirected_Output
     (Self            : in out Transform_Context;
      Utility         : String;
      Arguments       : Posix_Tools.Arguments.Vector;
      Output_Path     : String;
      Redirect_Output : Boolean;
      Redirect_Error  : Boolean;
      Exit_Status     : out Integer) return Boolean
   is
      pragma Unreferenced (Redirect_Output, Redirect_Error);
   begin
      Self.Temporary_Path := To_Unbounded_String (Output_Path);
      Test_Support.Write_File
        (Output_Path, Project_Tools.Files.Read_Raw_File (Arguments.Element (1)));
      if Utility = "raise" then
         raise Injected_Failure;
      elsif Utility = "block-cleanup" then
         Ada.Directories.Delete_File (Output_Path);
         Ada.Directories.Create_Directory (Output_Path);
      end if;
      Exit_Status := (if Utility = "fail" then 7 else 0);
      return True;
   end Execute_Utility_With_Redirected_Output;

   type Run_Outcome is record
      Output, Errors, Temporary_Path : Unbounded_String;
      Status : Posix_Tools.Exit_Status.Code;
   end record;

   function Run_Rg
     (Arguments : Posix_Tools.Arguments.Vector;
      Input     : String := "";
      Config    : String := "";
      Locale    : String := "en") return Run_Outcome
   is
      Context : Transform_Context;
      Result  : Posix_Tools.Commands.Results.Result;
   begin
      Test_Contexts.Initialize (Test_Contexts.Capturing_Context (Context), "rg", Arguments);
      Test_Contexts.Set_Standard_Input (Test_Contexts.Capturing_Context (Context), Input);
      Test_Contexts.Set_Locale (Test_Contexts.Capturing_Context (Context), Locale);
      Test_Contexts.Set_Physical_Current_Directory
        (Test_Contexts.Capturing_Context (Context), Ada.Directories.Current_Directory);
      if Config /= "" then
         Test_Contexts.Set_Environment_Value
           (Test_Contexts.Capturing_Context (Context), "RIPGREP_CONFIG_PATH", Config);
      end if;
      Posix_Tools.Commands.Rg.Run (Context, Result);
      return
        (Output => To_Unbounded_String (Test_Contexts.Output (Test_Contexts.Capturing_Context (Context))),
         Errors => To_Unbounded_String (Test_Contexts.Error_Output (Test_Contexts.Capturing_Context (Context))),
         Temporary_Path => Context.Temporary_Path,
         Status => Result.Status);
   end Run_Rg;

   procedure Assert_Cleaned (Path : Unbounded_String) is
   begin
      AUnit.Assertions.Assert
        (Length (Path) > 0
         and then not Ada.Directories.Exists (Ada.Directories.Containing_Directory (To_String (Path))),
         "temporary input and its directory are removed");
   end Assert_Cleaned;

   procedure Test_Discovery_Policy (T : in out Fixture) is
      pragma Unreferenced (T);
      Root : constant String := Test_Support.Work_Path ("rg-discovery-policy");
      Binary : constant String := Root & "/binary.dat";
      Compressed : constant String := Root & "/binary.gz";
      Explicit_File : constant String := Test_Support.Work_Path ("rg-explicit-binary.dat");
      Status : Zlib.Status_Code;

      procedure Check (Arguments : Posix_Tools.Arguments.Vector) is
         Actual : constant Run_Outcome := Run_Rg (Arguments);
      begin
         AUnit.Assertions.Assert
           (Actual.Status = Posix_Tools.Commands.Rg.No_Matches
            and then To_String (Actual.Output) = "" and then To_String (Actual.Errors) = "",
            "recursive binary policy survives collection, sorting, and transformation");
      end Check;
   begin
      Ada.Directories.Create_Path (Root);
      Test_Support.Write_File (Binary, "hit" & LF & ASCII.NUL & "tail" & LF);
      Test_Support.Write_File (Explicit_File, "hit" & LF & ASCII.NUL & "tail" & LF);
      Zlib.GZip_File_Streaming (Binary, Compressed, Status => Status);
      AUnit.Assertions.Assert (Status = Zlib.Ok, "binary gzip fixture created");
      Check (["hit", Root]);
      Check (["--sort", "path", "hit", Root]);
      Check (["--sort", "modified", "hit", Root]);
      Check (["--search-zip", "hit", Root]);
      Check (["--search-zip", "--sort", "modified", "hit", Root]);
      Check (["--pre", "copy", "hit", Root]);
      Check (["--pre", "copy", "--sort", "modified", "hit", Root]);
      declare
         Mixed : constant Run_Outcome := Run_Rg (["--sort", "modified", "hit", Root, Explicit_File]);
         Explicit_Zip : constant Run_Outcome := Run_Rg (["--search-zip", "hit", Compressed]);
      begin
         AUnit.Assertions.Assert
           (Mixed.Status = Posix_Tools.Exit_Status.Success
            and then Test_Support.Contains (To_String (Mixed.Output), Explicit_File)
            and then not Test_Support.Contains (To_String (Mixed.Output), Binary)
            and then Explicit_Zip.Status = Posix_Tools.Exit_Status.Success,
            "explicit binary operands retain their different policy in mixed and compressed searches");
      end;
      Test_Support.Delete_If_Exists (Root);
      Test_Support.Delete_If_Exists (Explicit_File);
   end Test_Discovery_Policy;

   procedure Test_Configuration_Context (T : in out Fixture) is
      pragma Unreferenced (T);
      Config : constant String := Test_Support.Work_Path ("rg-context-config");
      Input : constant String := Test_Support.Work_Path ("rg-context-input");
   begin
      Test_Support.Write_File (Config, "--line-number" & LF & "--ignore-case" & LF);
      Test_Support.Write_File (Input, "HIT" & LF);
      declare
         Patterns : constant Run_Outcome := Run_Rg (["-f", "-", Input], "hit" & LF, Config);
         Danish : constant Run_Outcome := Run_Rg (Posix_Tools.Arguments.Empty, Config => Config, Locale => "da");
      begin
         AUnit.Assertions.Assert
           (Patterns.Status = Posix_Tools.Exit_Status.Success
            and then To_String (Patterns.Output) = "1:HIT" & LF,
            "configuration parsing reads pattern stdin from the caller's context");
         AUnit.Assertions.Assert
           (Danish.Status = Posix_Tools.Commands.Rg.Trouble
            and then Test_Support.Contains (To_String (Danish.Errors), "et søgemønster er påkrævet"),
            "configuration parsing retains the caller's diagnostic locale");
      end;
      declare
         Pattern_Value : constant Run_Outcome := Run_Rg (["-e", "--no-config"], "--NO-CONFIG" & LF, Config);
         Operand : constant Run_Outcome := Run_Rg (["--", "--no-config"], "--NO-CONFIG" & LF, Config);
         Glob_Value : constant Run_Outcome := Run_Rg (["--pre-glob", "--no-config", "hit"], "HIT" & LF, Config);
         function Disabled (Args : Posix_Tools.Arguments.Vector) return Boolean
           renames Posix_Tools.Commands.Rg.Options.Configuration_Disabled;
      begin
         AUnit.Assertions.Assert
           (Pattern_Value.Status = Posix_Tools.Exit_Status.Success
            and then To_String (Pattern_Value.Output) = "1:--NO-CONFIG" & LF
            and then Operand.Status = Posix_Tools.Exit_Status.Success
            and then Glob_Value.Status = Posix_Tools.Exit_Status.Success,
            "configuration bootstrap recognizes values and operands instead of treating them as flags");
         AUnit.Assertions.Assert
           (Disabled (["-e", "--no-config", "--no-config"])
            and then not Disabled (["-ie", "--no-config"])
            and then not Disabled (["--regexp=--no-config"])
            and then not Disabled (["--", "--no-config"])
            and then Disabled (["pattern", "--no-config"]),
            "bootstrap respects grouped options, inline values, -- termination, and interspersed flags");
      end;
      Test_Support.Delete_If_Exists (Config);
      Test_Support.Delete_If_Exists (Input);
   end Test_Configuration_Context;

   procedure Test_Result_Interactions (T : in out Fixture) is
      pragma Unreferenced (T);
      Data : constant String := "hit hit" & LF & "no" & LF & "hit" & LF;
      Root : constant String := Test_Support.Work_Path ("rg-result-policy");

      procedure Check_Quiet (Arguments : Posix_Tools.Arguments.Vector; Expected : Posix_Tools.Exit_Status.Code) is
         Actual : constant Run_Outcome := Run_Rg (Arguments, Data);
      begin
         AUnit.Assertions.Assert
           (Actual.Status = Expected and then To_String (Actual.Output) = "" and then To_String (Actual.Errors) = "",
            "quiet rendering preserves the selected result policy");
      end Check_Quiet;
   begin
      Check_Quiet (["--files-without-match", "-q", "hit"], Posix_Tools.Commands.Rg.No_Matches);
      Check_Quiet (["-q", "--files-without-match", "hit"], Posix_Tools.Commands.Rg.No_Matches);
      Check_Quiet (["--files-without-match", "-c", "-q", "hit"], Posix_Tools.Exit_Status.Success);
      Check_Quiet (["-q", "--files-without-match", "-l", "hit"], Posix_Tools.Exit_Status.Success);
      declare
         Fragments : constant Run_Outcome := Run_Rg (["-o", "--passthru", "hit"], Data);
         Multiline : constant Run_Outcome := Run_Rg (["-U", "-o", "--passthru", "hit"], Data);
         Multiline_Miss : constant Run_Outcome := Run_Rg (["-U", "-o", "--passthru", "hit"], "no" & LF);
         Limited_Statistics : constant Run_Outcome := Run_Rg (["--passthru", "-m", "1", "--stats", "hit"], Data);
         Nonmatching : constant Run_Outcome := Run_Rg (["--files-without-match", "--passthru", "hit"], Data);
      begin
         AUnit.Assertions.Assert
           (To_String (Fragments.Output) = "hit" & LF & "hit" & LF & "no" & LF & "hit" & LF
            and then Fragments.Status = Posix_Tools.Exit_Status.Success
            and then Multiline.Output = Fragments.Output and then Multiline.Status = Fragments.Status
            and then To_String (Multiline_Miss.Output) = "no" & LF
            and then Multiline_Miss.Status = Posix_Tools.Commands.Rg.No_Matches
            and then Test_Support.Contains (To_String (Limited_Statistics.Output), LF & "2 matches" & LF)
            and then Test_Support.Contains (To_String (Limited_Statistics.Output), LF & "1 matched lines" & LF)
            and then Nonmatching.Status = Posix_Tools.Commands.Rg.No_Matches
            and then To_String (Nonmatching.Output) = "",
            "passthrough preserves nonmatching records in fragment output and never changes file selection");
      end;
      for Multiline in Boolean loop
         declare
            function Search (Args : Posix_Tools.Arguments.Vector; Input : String) return Run_Outcome is
               Effective : Posix_Tools.Arguments.Vector := Args;
            begin
               if Multiline then
                  Effective.Prepend ("-U");
               end if;
               return Run_Rg (Effective, Input);
            end Search;
            Lines : constant String := "a" & LF & "b" & LF & "hit" & LF & "c" & LF & "d" & LF;
            Limited_Pass : constant Run_Outcome := Search (["--passthru", "-m", "1", "hit"], Lines);
            Zero_Pass : constant Run_Outcome := Search (["--passthru", "-m", "0", "hit"], Lines);
            Passed : constant Run_Outcome := Search (["-C", "1", "--passthru", "hit"], Lines);
            Contextual : constant Run_Outcome := Search (["--passthru", "-C", "1", "hit"], Lines);
            Zero : constant Run_Outcome := Search (["--passthru", "-C", "0", "hit"], Lines);
         begin
            AUnit.Assertions.Assert
              (To_String (Limited_Pass.Output) = Lines
               and then Length (Zero_Pass.Output) = 0 and then Zero_Pass.Status = Posix_Tools.Commands.Rg.No_Matches
               and then To_String (Passed.Output) = Lines
               and then To_String (Contextual.Output) = "b" & LF & "hit" & LF & "c" & LF
               and then To_String (Zero.Output) = "hit" & LF,
               "context and passthrough options override each other in argument order, including zero context");
         end;
      end loop;
      declare
         Input : constant String := "hit" & LF & "no" & LF & "none" & LF & "hit" & LF;
         Stopped : constant Run_Outcome := Run_Rg (["-U", "--stop-on-nonmatch", "hit"], Input);
         Multiline : constant Run_Outcome := Run_Rg (["--stop-on-nonmatch", "-U", "hit"], Input);
         Long_Mode : constant Run_Outcome := Run_Rg (["--stop-on-nonmatch", "--multiline", "hit"], Input);
         Grouped_Mode : constant Run_Outcome := Run_Rg (["--stop-on-nonmatch", "-nU", "hit"], Input);
         Inverted : constant Run_Outcome := Run_Rg (["--stop-on-nonmatch", "-v", "hit"], Input);
      begin
         AUnit.Assertions.Assert
           (To_String (Stopped.Output) = "hit" & LF
            and then To_String (Multiline.Output) = "hit" & LF & "hit" & LF
            and then Long_Mode.Output = Multiline.Output
            and then To_String (Grouped_Mode.Output) = "1:hit" & LF & "4:hit" & LF
            and then To_String (Inverted.Output) = "no" & LF & "none" & LF,
            "stopping and multiline modes follow argument order, while inverted searches retain all selected lines");
      end;
      declare
         Input : constant String := "hit" & LF & "hit hit" & LF & "hit" & LF;
         Expected : constant String := "1:hit" & LF & "2:hit hit" & LF;
         Literal : constant Run_Outcome := Run_Rg (["-U", "-n", "-m1", "-A1", "hit"], Input);
         Classed : constant Run_Outcome := Run_Rg (["-U", "-n", "-m1", "-A1", "h[i]t"], Input);
         Dotted : constant Run_Outcome := Run_Rg (["-U", "-n", "-m1", "-A1", "h.t"], Input);
         Dotall : constant Run_Outcome := Run_Rg (["-U", "-n", "-m1", "-A1", "(?s:h.t)"], Input);
         Stats : constant Run_Outcome := Run_Rg (["-U", "--stats", "-m1", "-A1", "hit"], Input);
      begin
         AUnit.Assertions.Assert
           (To_String (Literal.Output) = Expected and then Classed.Output = Literal.Output
            and then Dotted.Output = Literal.Output
            and then Dotall.Output = Literal.Output,
            "capped trailing context retains per-record matches, including scoped dot-all patterns");
         AUnit.Assertions.Assert
           (Test_Support.Contains (To_String (Stats.Output), LF & "3 matches" & LF)
            and then Test_Support.Contains (To_String (Stats.Output), LF & "2 matched lines" & LF),
            "trailing context matching retains reference match statistics after the selection cap");
      end;
      Ada.Directories.Create_Path (Root);
      Test_Support.Write_File (Root & "/matching", "hit" & LF);
      Test_Support.Write_File (Root & "/nonmatching", "no" & LF);
      declare
         Passed_File : constant Run_Outcome :=
           Run_Rg (["-o", "--passthru", "hit", Root & "/nonmatching"]);
         Parallel : constant Run_Outcome := Run_Rg (["-q", "--files-without-match", "hit", Root]);
         Sequential : constant Run_Outcome := Run_Rg (["--sort", "path", "-q", "--files-without-match", "hit", Root]);
      begin
         AUnit.Assertions.Assert
           (Parallel.Status = Posix_Tools.Exit_Status.Success and then To_String (Parallel.Output) = ""
            and then Sequential.Status = Parallel.Status and then To_String (Sequential.Output) = "",
            "quiet nonmatching-file selection is consistent across sequential and parallel traversal");
         AUnit.Assertions.Assert
           (Passed_File.Status = Posix_Tools.Commands.Rg.No_Matches
            and then To_String (Passed_File.Output) = "no" & LF,
            "file prefilters preserve passthrough records when there are no pattern matches");
      end;
      Test_Support.Delete_If_Exists (Root);
   end Test_Result_Interactions;

   procedure Test_Diagnostic_Policy (T : in out Fixture) is
      pragma Unreferenced (T);
      Bad : constant String := Test_Support.Work_Path ("rg-corrupt.gz");
      Context : Test_Contexts.Capturing_Context;
   begin
      Test_Support.Write_File (Bad, Character'Val (16#1F#) & Character'Val (16#8B#) & "corrupt");
      declare
         Plain : constant Run_Outcome := Run_Rg (["--search-zip", "hit", Bad]);
         Quiet : constant Run_Outcome := Run_Rg (["--no-messages", "--search-zip", "hit", Bad]);
         Restored : constant Run_Outcome :=
           Run_Rg (["--no-messages", "--messages", "--search-zip", "hit", Bad]);
         Pre_Failure : constant Run_Outcome := Run_Rg (["--no-messages", "--pre", "fail", "hit", Bad]);
      begin
         AUnit.Assertions.Assert
           (Plain.Status = Posix_Tools.Commands.Rg.Trouble
            and then Test_Support.Contains (To_String (Plain.Errors), "compressed file")
            and then Quiet.Status = Posix_Tools.Commands.Rg.Trouble
            and then To_String (Quiet.Errors) = ""
            and then Restored.Status = Posix_Tools.Commands.Rg.Trouble
            and then To_String (Restored.Errors) /= ""
            and then Pre_Failure.Status = Posix_Tools.Commands.Rg.Trouble
            and then To_String (Pre_Failure.Errors) = "",
            "transform input errors obey the same suppression and option precedence");
         Assert_Cleaned (Pre_Failure.Temporary_Path);
      end;
      Context.Initialize ("rg", Posix_Tools.Arguments.Empty);
      Diagnostics.Report_Error
        (Context, Diagnostics.Input_Error, "new wording", (others => False));
      Diagnostics.Report_Error
        (Context, Diagnostics.Ignore_Error, "other wording", (others => False));
      AUnit.Assertions.Assert (Test_Contexts.Error_Output (Context) = "", "typed input and ignore errors suppressed");
      Diagnostics.Report_Error
        (Context, Diagnostics.Match_Error, "cannot read this pattern", (others => False));
      AUnit.Assertions.Assert
        (Test_Support.Contains (Test_Contexts.Error_Output (Context), "cannot read this pattern"),
         "message wording cannot change an error category");
      Test_Support.Delete_If_Exists (Bad);
   end Test_Diagnostic_Policy;

   procedure Test_Temporary_Ownership (T : in out Fixture) is
      pragma Unreferenced (T);
      Input : constant String := Test_Support.Work_Path ("rg-temporary-input");
      Context : Transform_Context;
      Result : Posix_Tools.Commands.Results.Result;
      Caught : Boolean;
      Finalized_Path : Unbounded_String;
   begin
      Test_Support.Write_File (Input, "hit" & LF);
      declare
         Normal : constant Run_Outcome := Run_Rg (["--pre", "copy", "hit", Input]);
         Failure : constant Run_Outcome := Run_Rg (["--pre", "fail", "hit", Input]);
      begin
         AUnit.Assertions.Assert
           (Normal.Status = Posix_Tools.Exit_Status.Success and then To_String (Normal.Output) = "hit" & LF
            and then Failure.Status = Posix_Tools.Commands.Rg.Trouble,
            "preprocessor success and failure are retained");
         Assert_Cleaned (Normal.Temporary_Path);
         Assert_Cleaned (Failure.Temporary_Path);
      end;
      Test_Contexts.Initialize
        (Test_Contexts.Capturing_Context (Context), "rg", ["--pre", "raise", "hit", Input]);
      Caught := False;
      begin
         Posix_Tools.Commands.Rg.Run (Context, Result);
      exception
         when Injected_Failure =>
            Caught := True;
      end;
      AUnit.Assertions.Assert (Caught, "preprocessor exception was exercised");
      Assert_Cleaned (Context.Temporary_Path);

      Test_Contexts.Initialize
        (Test_Contexts.Capturing_Context (Context), "rg", ["--pre", "copy", "hit", Input]);
      Test_Contexts.Set_Output_Exception (Test_Contexts.Capturing_Context (Context));
      Caught := False;
      begin
         Posix_Tools.Commands.Rg.Run (Context, Result);
      exception
         when Constraint_Error =>
            Caught := True;
      end;
      AUnit.Assertions.Assert (Caught, "search output exception was exercised");
      Assert_Cleaned (Context.Temporary_Path);

      begin
         declare
            Owner : Storage.Store;
         begin
            AUnit.Assertions.Assert (Storage.Create_External_File (Owner), "external decoder input allocated");
            Finalized_Path := To_Unbounded_String (Storage.External_Path (Owner));
            Test_Support.Write_File (To_String (Finalized_Path), "decoded data");
            raise Injected_Failure;
         end;
      exception
         when Injected_Failure =>
            Assert_Cleaned (Finalized_Path);
      end;

      declare
         Blocked : constant Run_Outcome := Run_Rg (["--pre", "block-cleanup", "hit", Input]);
         Directory : constant String := Ada.Directories.Containing_Directory (To_String (Blocked.Temporary_Path));
         Retry : Storage.Store;
      begin
         AUnit.Assertions.Assert
           (Blocked.Status = Posix_Tools.Commands.Rg.Trouble
            and then Test_Support.Contains (To_String (Blocked.Errors), "cleanup deferred"),
            "cleanup failure is reported and changes the command status");
         Ada.Directories.Delete_Directory (To_String (Blocked.Temporary_Path));
         AUnit.Assertions.Assert (Storage.Create_External_File (Retry), "deferred cleanup retried");
         AUnit.Assertions.Assert (not Ada.Directories.Exists (Directory), "deferred temporary directory removed");
         AUnit.Assertions.Assert (Storage.Try_Cleanup (Retry), "retry fixture removed");
      end;
      Test_Support.Delete_If_Exists (Input);
   end Test_Temporary_Ownership;
end Rg_Execution_Tests;
