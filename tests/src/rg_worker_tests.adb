with Ada.Directories;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded;
with AUnit.Assertions;
with Posix_Tools.Arguments;
with Posix_Tools.Commands.Results;
with Posix_Tools.Commands.Rg;
with Posix_Tools.Exit_Status;
with Test_Contexts;
with Test_Support;

package body Rg_Worker_Tests is
   use Ada.Strings.Unbounded;
   use type Posix_Tools.Exit_Status.Code;

   type Run_Outcome is record
      Output : Unbounded_String;
      Errors : Unbounded_String;
      Status : Posix_Tools.Exit_Status.Code := Posix_Tools.Exit_Status.Success;
   end record;

   function Run_Rg (Args : Posix_Tools.Arguments.Vector) return Run_Outcome;

   function Run_Rg (Args : Posix_Tools.Arguments.Vector) return Run_Outcome is
      Context : Test_Contexts.Capturing_Context;
      Result  : Posix_Tools.Commands.Results.Result;
   begin
      Context.Initialize ("rg", Args);
      Posix_Tools.Commands.Rg.Run (Context, Result);
      return
        (Output => To_Unbounded_String (Test_Contexts.Output (Context)),
         Errors => To_Unbounded_String (Test_Contexts.Error_Output (Context)),
         Status => Result.Status);
   end Run_Rg;

   procedure Test_Parallel_Search (T : in out Fixture) is
      pragma Unreferenced (T);
      ESC  : constant Character := Character'Val (16#1B#);
      LF   : constant Character := ASCII.LF;
      Root : constant String := Test_Support.Work_Path ("rg-workers");
      Other_Root : constant String := Test_Support.Work_Path ("rg-workers-other");
      Partitioned_Root : constant String := Test_Support.Work_Path ("rg-workers-partitioned");
      A    : constant String := Root & "/a.txt";
      B    : constant String := Root & "/b.txt";
      C    : constant String := Root & "/c.txt";
      D    : constant String := Other_Root & "/d.txt";
      Binary : constant String := Other_Root & "/binary.dat";
   begin
      Test_Support.Delete_If_Exists (Root);
      Test_Support.Delete_If_Exists (Other_Root);
      Test_Support.Delete_If_Exists (Partitioned_Root);
      Ada.Directories.Create_Path (Root);
      Ada.Directories.Create_Path (Other_Root);
      Ada.Directories.Create_Path (Partitioned_Root & "/alpha");
      Ada.Directories.Create_Path (Partitioned_Root & "/beta");
      Ada.Directories.Create_Path (Partitioned_Root & "/skip");
      Test_Support.Write_File (A, "needle a" & LF & "other" & LF);
      Test_Support.Write_File (B, "needle b" & LF);
      Test_Support.Write_File (C, "needle c" & LF);
      Test_Support.Write_File (D, "needle d" & LF);
      Test_Support.Write_File (Binary, ASCII.NUL & "needle binary" & LF);
      Test_Support.Write_File
        (Partitioned_Root & "/.ignore", "*.tmp" & LF & "skip/" & LF);
      Test_Support.Write_File
        (Partitioned_Root & "/alpha/.ignore", "!keep.tmp" & LF);
      Test_Support.Write_File
        (Partitioned_Root & "/alpha/keep.tmp", "needle kept" & LF);
      Test_Support.Write_File
        (Partitioned_Root & "/alpha/drop.tmp", "needle dropped" & LF);
      Test_Support.Write_File
        (Partitioned_Root & "/beta/hit.txt", "needle hit" & LF);
      Test_Support.Write_File
        (Partitioned_Root & "/skip/hidden.txt", "needle hidden" & LF);

      declare
         Parallel : constant Run_Outcome := Run_Rg (["-j4", "-n", "needle", Root]);
         Automatic : constant Run_Outcome := Run_Rg (["--debug", "-j0", "needle", Root]);
         Automatic_Fixed_List : constant Run_Outcome :=
           Run_Rg (["--debug", "-F", "-l", "needle", Root]);
         Explicit_Fixed_List : constant Run_Outcome :=
           Run_Rg (["--debug", "-j8", "-F", "-l", "needle", Root]);
         Sorted : constant Run_Outcome :=
           Run_Rg (["--debug", "-j4", "--sort", "path", "needle", Root]);
         Json : constant Run_Outcome :=
           Run_Rg (["--json", "--threads=4", "needle", Root]);
         Colored : constant Run_Outcome :=
           Run_Rg
             (["--color", "always", "--colors", "match:fg:0,128,255", "-j4", "needle", Root]);
         Quiet : constant Run_Outcome := Run_Rg (["-j4", "-q", "needle", Root]);
         Invalid : constant Run_Outcome :=
           Run_Rg (["--threads=bad", "needle", Root]);
         Explicit : constant Run_Outcome :=
           Run_Rg (["--debug", "-j4", "needle", C, A, B]);
         Roots : constant Run_Outcome :=
           Run_Rg (["--debug", "-j4", "needle", Other_Root, Root]);
         Explicit_Binary : constant Run_Outcome :=
           Run_Rg (["-j4", "needle", A, Binary]);
         Partitioned : constant Run_Outcome :=
           Run_Rg (["-j4", "-l", "needle", Partitioned_Root]);
         Pipelined : constant Run_Outcome :=
           Run_Rg (["--debug", "-j4", "-n", "needle", Partitioned_Root]);
         Pipelined_Json : constant Run_Outcome :=
           Run_Rg (["--json", "-j4", "needle", Partitioned_Root]);
         Pipelined_Quiet : constant Run_Outcome :=
           Run_Rg (["-q", "-j4", "needle", Partitioned_Root]);
         Sorted_Text : constant String := To_String (Sorted.Output);
         Explicit_Text : constant String := To_String (Explicit.Output);
         Roots_Text : constant String := To_String (Roots.Output);
      begin
         AUnit.Assertions.Assert
           (Parallel.Status = Posix_Tools.Exit_Status.Success
            and then To_String (Parallel.Errors) = ""
            and then Test_Support.Occurrences (To_String (Parallel.Output), "needle") = 3
            and then Test_Support.Occurrences (To_String (Parallel.Output), A) = 1
            and then Test_Support.Occurrences (To_String (Parallel.Output), B) = 1
            and then Test_Support.Occurrences (To_String (Parallel.Output), C) = 1,
            "four native workers search each discovered file exactly once");
         AUnit.Assertions.Assert
           (Automatic.Status = Posix_Tools.Exit_Status.Success
            and then Test_Support.Contains (To_String (Automatic.Errors), "rg::workers|using")
            and then not Test_Support.Contains (To_String (Automatic.Errors), "using 0 worker"),
            "zero selects a nonzero automatic worker count");
         AUnit.Assertions.Assert
           (Automatic_Fixed_List.Status = Posix_Tools.Exit_Status.Success
            and then
              (Test_Support.Contains
                 (To_String (Automatic_Fixed_List.Errors), "using 1 worker thread(s)")
               or else Test_Support.Contains
                 (To_String (Automatic_Fixed_List.Errors), "using 2 worker thread(s)")
               or else Test_Support.Contains
                 (To_String (Automatic_Fixed_List.Errors), "using 3 worker thread(s)")
               or else Test_Support.Contains
                 (To_String (Automatic_Fixed_List.Errors), "using 4 worker thread(s)")
               or else Test_Support.Contains
                 (To_String (Automatic_Fixed_List.Errors), "using 5 worker thread(s)")
               or else Test_Support.Contains
                 (To_String (Automatic_Fixed_List.Errors), "using 6 worker thread(s)"))
            and then Test_Support.Contains
              (To_String (Explicit_Fixed_List.Errors), "using 8 worker thread(s)"),
            "cheap fixed file probes cap only the automatic worker count");
         AUnit.Assertions.Assert
           (Sorted.Status = Posix_Tools.Exit_Status.Success
            and then Test_Support.Contains
              (To_String (Sorted.Errors), "using 1 worker thread(s)")
            and then Ada.Strings.Fixed.Index (Sorted_Text, A) > 0
            and then Ada.Strings.Fixed.Index (Sorted_Text, A)
              < Ada.Strings.Fixed.Index (Sorted_Text, B)
            and then Ada.Strings.Fixed.Index (Sorted_Text, B)
              < Ada.Strings.Fixed.Index (Sorted_Text, C),
            "sorting forces one worker and preserves the requested order");
         AUnit.Assertions.Assert
           (Json.Status = Posix_Tools.Exit_Status.Success
            and then Test_Support.Occurrences
              (To_String (Json.Output), """type"":""begin""") = 3
            and then Test_Support.Occurrences
              (To_String (Json.Output), """type"":""match""") = 3
            and then Test_Support.Occurrences
              (To_String (Json.Output), """type"":""end""") = 3
            and then Test_Support.Occurrences
              (To_String (Json.Output), """type"":""summary""") = 1,
            "parallel JSON emits complete per-file event groups and one summary");
         AUnit.Assertions.Assert
           (Colored.Status = Posix_Tools.Exit_Status.Success
            and then Test_Support.Occurrences
              (To_String (Colored.Output), ESC & "[38;2;0;128;255m") = 3,
            "parallel color rendering emits one intact truecolor prefix per match");
         AUnit.Assertions.Assert
           (Quiet.Status = Posix_Tools.Exit_Status.Success
            and then To_String (Quiet.Output) = "",
            "quiet parallel search cancels queued work after success");
         AUnit.Assertions.Assert
           (Invalid.Status = Posix_Tools.Commands.Rg.Trouble
            and then Test_Support.Contains
              (To_String (Invalid.Errors), "invalid value for --threads"),
            "invalid worker counts are rejected explicitly");
         AUnit.Assertions.Assert
           (Explicit.Status = Posix_Tools.Exit_Status.Success
            and then Test_Support.Occurrences
              (To_String (Explicit.Errors), "rg::workers|using 4 worker thread(s)") = 1
            and then Ada.Strings.Fixed.Index (Explicit_Text, C) > 0
            and then Ada.Strings.Fixed.Index (Explicit_Text, C)
              < Ada.Strings.Fixed.Index (Explicit_Text, A)
            and then Ada.Strings.Fixed.Index (Explicit_Text, A)
              < Ada.Strings.Fixed.Index (Explicit_Text, B),
            "explicit files share one worker pool and retain operand-order output");
         AUnit.Assertions.Assert
           (Roots.Status = Posix_Tools.Exit_Status.Success
            and then Test_Support.Occurrences
              (To_String (Roots.Errors), "rg::workers|using 4 worker thread(s)") = 1
            and then Ada.Strings.Fixed.Index (Roots_Text, D) > 0
            and then Ada.Strings.Fixed.Index (Roots_Text, D)
              < Ada.Strings.Fixed.Index (Roots_Text, A),
            "independent roots share one worker pool and retain root order");
         AUnit.Assertions.Assert
           (Explicit_Binary.Status = Posix_Tools.Exit_Status.Success
            and then Test_Support.Contains (To_String (Explicit_Binary.Output), Binary),
            "explicit files retain binary-search defaults in a mixed worker batch");
         AUnit.Assertions.Assert
           (Partitioned.Status = Posix_Tools.Exit_Status.Success
            and then To_String (Partitioned.Errors) = ""
            and then Test_Support.Occurrences
              (To_String (Partitioned.Output), Partitioned_Root & "/alpha/keep.tmp") = 1
            and then Test_Support.Occurrences
              (To_String (Partitioned.Output), Partitioned_Root & "/beta/hit.txt") = 1
            and then not Test_Support.Contains
              (To_String (Partitioned.Output), Partitioned_Root & "/alpha/drop.tmp")
            and then not Test_Support.Contains
              (To_String (Partitioned.Output), Partitioned_Root & "/skip/hidden.txt"),
            "parallel discovery preserves root and nested ignore precedence");
         AUnit.Assertions.Assert
           (Pipelined.Status = Posix_Tools.Exit_Status.Success
            and then Test_Support.Contains
              (To_String (Pipelined.Errors),
               "pipelining discovery and search across 2 root subtree(s)")
            and then Test_Support.Occurrences (To_String (Pipelined.Output), "needle") = 2,
            "balanced trees overlap discovery and search without losing results");
         AUnit.Assertions.Assert
           (Pipelined_Json.Status = Posix_Tools.Exit_Status.Success
            and then Test_Support.Occurrences
              (To_String (Pipelined_Json.Output), """type"":""begin""") = 2
            and then Test_Support.Occurrences
              (To_String (Pipelined_Json.Output), """type"":""match""") = 2
            and then Test_Support.Occurrences
              (To_String (Pipelined_Json.Output), """type"":""end""") = 2
            and then Test_Support.Occurrences
              (To_String (Pipelined_Json.Output), """type"":""summary""") = 1,
            "pipelined JSON keeps complete file events and one summary");
         AUnit.Assertions.Assert
           (Pipelined_Quiet.Status = Posix_Tools.Exit_Status.Success
            and then To_String (Pipelined_Quiet.Output) = ""
            and then To_String (Pipelined_Quiet.Errors) = "",
            "pipelined quiet search cancels discovery and queued searches cleanly");
      end;

      for Iteration in 1 .. 8 loop
         declare
            Result : constant Run_Outcome := Run_Rg (["-j4", "-c", "needle", Root]);
         begin
            AUnit.Assertions.Assert
              (Result.Status = Posix_Tools.Exit_Status.Success
               and then Test_Support.Occurrences (To_String (Result.Output), ":1" & LF) = 3,
               "repeated parallel count run" & Positive'Image (Iteration) & " remains complete");
         end;
      end loop;

      declare
         Stress_Root : constant String := Root & "/stress";
         Window_Root : constant String := Root & "/window";
         Skewed_Root : constant String := Root & "/skewed";
         Payload     : constant String (1 .. 16 * 1024) := [others => 'a'];
      begin
         Ada.Directories.Create_Path (Stress_Root);
         Ada.Directories.Create_Path (Window_Root);
         Ada.Directories.Create_Path (Skewed_Root & "/large");
         Ada.Directories.Create_Path (Skewed_Root & "/tiny-a");
         Ada.Directories.Create_Path (Skewed_Root & "/tiny-b");
         for Index in 1 .. 96 loop
            Test_Support.Write_File
              (Stress_Root & "/item-"
               & Ada.Strings.Fixed.Trim (Positive'Image (Index), Ada.Strings.Both)
               & ".txt",
               "needle" & LF & Payload & LF);
         end loop;

         for Iteration in 1 .. 12 loop
            declare
               Result : constant Run_Outcome :=
                 Run_Rg (["-j8", "-c", "needle", Stress_Root]);
            begin
               AUnit.Assertions.Assert
                 (Result.Status = Posix_Tools.Exit_Status.Success
                  and then Test_Support.Occurrences (To_String (Result.Output), ":1" & LF) = 96
                  and then To_String (Result.Errors) = "",
                  "large-directory worker stress run"
                  & Positive'Image (Iteration) & " remains race-free");
            end;
         end loop;

         for Index in 1 .. 1_032 loop
            Test_Support.Write_File
              (Window_Root & "/item-"
               & Ada.Strings.Fixed.Trim (Positive'Image (Index), Ada.Strings.Both)
               & ".txt",
               "needle" & LF);
         end loop;

         for Index in 1 .. 96 loop
            Test_Support.Write_File
              (Skewed_Root & "/large/item-"
               & Ada.Strings.Fixed.Trim (Positive'Image (Index), Ada.Strings.Both)
               & ".txt",
               "needle" & LF);
         end loop;
         Test_Support.Write_File (Skewed_Root & "/tiny-a/item.txt", "needle" & LF);
         Test_Support.Write_File (Skewed_Root & "/tiny-b/item.txt", "needle" & LF);

         declare
            Skewed : constant Run_Outcome :=
              Run_Rg (["--debug", "-j8", "-c", "needle", Skewed_Root]);
         begin
            AUnit.Assertions.Assert
              (Skewed.Status = Posix_Tools.Exit_Status.Success
               and then Test_Support.Contains
                 (To_String (Skewed.Errors),
                  "pipelining discovery and search across 3 root subtree(s)")
               and then Test_Support.Occurrences
                 (To_String (Skewed.Output), ":1" & LF) = 98,
               "work stealing completes every file in a skewed directory partition");
         end;

         declare
            Windowed : constant Run_Outcome :=
              Run_Rg (["-j8", "-c", "needle", Window_Root]);
         begin
            AUnit.Assertions.Assert
              (Windowed.Status = Posix_Tools.Exit_Status.Success
               and then Test_Support.Occurrences
                 (To_String (Windowed.Output), ":1" & LF) = 1_032
               and then To_String (Windowed.Errors) = "",
               "parallel completion backpressure crosses the circular window without loss");
         end;

         declare
            Cancelled : constant Run_Outcome :=
              Run_Rg (["-j8", "-q", "needle|a+a+a+a+a+a+a+a+z", A, Stress_Root]);
         begin
            AUnit.Assertions.Assert
              (Cancelled.Status = Posix_Tools.Exit_Status.Success
               and then To_String (Cancelled.Output) = ""
               and then To_String (Cancelled.Errors) = "",
               "quiet cancellation stops active parallel regular expressions cleanly");
         end;
      end;

      Test_Support.Delete_If_Exists (Root);
      Test_Support.Delete_If_Exists (Other_Root);
      Test_Support.Delete_If_Exists (Partitioned_Root);
   end Test_Parallel_Search;
end Rg_Worker_Tests;
