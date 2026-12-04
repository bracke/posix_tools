with Ada.Directories;
with Ada.Strings.Unbounded;
with AUnit.Assertions;
with Posix_Tools.Arguments;
with Posix_Tools.Commands.Results;
with Posix_Tools.Commands.Rg;
with Posix_Tools.Commands.Rg.Json;
with Posix_Tools.Exit_Status;
with Test_Contexts;
with Test_Support;

package body Rg_Multiline_Tests is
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

   procedure Test_Multiline_Search (T : in out Fixture) is
      pragma Unreferenced (T);
      LF   : constant Character := ASCII.LF;
      Path : constant String := Test_Support.Work_Path ("rg-multiline.txt");
   begin
      Test_Support.Write_File
        (Path,
         "zero" & LF
         & "start" & LF
         & "middle" & LF
         & "end" & LF
         & "tail" & LF
         & "start middle" & LF);

      declare
         Basic : constant Run_Outcome := Run_Rg (["-U", "-n", "start\nmiddle", Path]);
         Fragments : constant Run_Outcome :=
           Run_Rg (["-U", "-n", "--column", "-o", "art\nmid", Path]);
         Count_Lines : constant Run_Outcome := Run_Rg (["-U", "-c", "start\nmiddle", Path]);
         Count_Matches : constant Run_Outcome :=
           Run_Rg (["-U", "--count-matches", "start\nmiddle", Path]);
         Context : constant Run_Outcome :=
           Run_Rg (["-U", "-n", "-A1", "-B1", "start\nmiddle", Path]);
         Inverted : constant Run_Outcome := Run_Rg (["-U", "-n", "-v", "start\nmiddle", Path]);
         Dot : constant Run_Outcome := Run_Rg (["-U", "-n", "start.middle", Path]);
         Dotall : constant Run_Outcome :=
           Run_Rg (["-U", "--multiline-dotall", "-n", "start.middle", Path]);
         Bounded : constant Run_Outcome := Run_Rg (["-U", "-n", "-m1", "start|middle", Path]);
         Newlines : constant Run_Outcome := Run_Rg (["-U", "-n", "\n", Path]);
         Newline_Fragments : constant Run_Outcome := Run_Rg (["-U", "-n", "-o", "\n", Path]);
         Nul_Path : constant String := Test_Support.Work_Path ("rg-multiline-nul.bin");
      begin
         AUnit.Assertions.Assert
           (Basic.Status = Posix_Tools.Exit_Status.Success
            and then To_String (Basic.Output) = "2:start" & LF & "3:middle" & LF,
            "-U selects every line touched by a spanning match");
         AUnit.Assertions.Assert
           (To_String (Fragments.Output) = "2:3:art" & LF & "3:3:mid" & LF,
            "multiline match-only output splits fragments and preserves the start column");
         AUnit.Assertions.Assert
           (To_String (Count_Lines.Output) = "1" & LF
            and then To_String (Count_Matches.Output) = "1" & LF,
            "multiline count modes report matches for spanning patterns");
         AUnit.Assertions.Assert
           (To_String (Context.Output) =
              "1-zero" & LF & "2:start" & LF & "3:middle" & LF & "4-end" & LF,
            "multiline context surrounds the complete touched range");
         AUnit.Assertions.Assert
           (To_String (Inverted.Output) =
              "1:zero" & LF & "4:end" & LF & "5:tail" & LF & "6:start middle" & LF,
            "multiline inversion excludes every line touched by a match");
         AUnit.Assertions.Assert
           (To_String (Dot.Output) = "6:start middle" & LF
            and then To_String (Dotall.Output) =
              "2:start" & LF & "3:middle" & LF & "6:start middle" & LF,
            "--multiline-dotall controls whether dot crosses a line terminator");
         AUnit.Assertions.Assert
           (To_String (Bounded.Output) = "2:start" & LF,
            "multiline max-count limits distinct match-start lines");
         AUnit.Assertions.Assert
           (To_String (Newlines.Output) =
              "1:zero" & LF & "2:start" & LF & "3:middle" & LF
              & "4:end" & LF & "5:tail" & LF & "6:start middle" & LF
            and then Length (Newline_Fragments.Output) = 0
            and then Newline_Fragments.Status = Posix_Tools.Exit_Status.Success,
            "newline-only matches select preceding records without match-only fragments");
         Test_Support.Write_File
           (Nul_Path, "zero" & ASCII.NUL & "start" & ASCII.NUL & "middle" & ASCII.NUL);
         declare
            Nul_Multiline : constant Run_Outcome :=
              Run_Rg (["-U", "--null-data", "-n", "start.middle", Nul_Path]);
         begin
            AUnit.Assertions.Assert
              (Nul_Multiline.Status = Posix_Tools.Exit_Status.Success
               and then To_String (Nul_Multiline.Output) =
                 "2:start" & ASCII.NUL & "3:middle" & ASCII.NUL,
               "multiline mode searches and renders NUL-delimited records, output="""
               & To_String (Nul_Multiline.Output) & """");
         end;
         Test_Support.Delete_If_Exists (Nul_Path);
      end;

      declare
         Dense : Unbounded_String;
      begin
         for Index in 1 .. 4_000 loop
            Append (Dense, "hit" & LF);
         end loop;
         Test_Support.Write_File (Path, To_String (Dense));
         declare
            Counted : constant Run_Outcome := Run_Rg (["-U", "-c", "hit\nhit", Path]);
            Fragments : constant Run_Outcome := Run_Rg (["-U", "-o", "hit\nhit", Path]);
            Replaced : constant Run_Outcome := Run_Rg (["-U", "-r", "X", "hit\nhit", Path]);
            After : constant Run_Outcome := Run_Rg (["-U", "-A4000", "hit\nhit", Path]);
            Before : constant Run_Outcome := Run_Rg (["-U", "-B4000", "hit\nhit", Path]);
         begin
            AUnit.Assertions.Assert
              (Counted.Status = Posix_Tools.Exit_Status.Success and then To_String (Counted.Output) = "2000" & LF
               and then Fragments.Output = Dense and then Length (Replaced.Output) = 4_000,
               "dense multiline matches retain exact counts, fragments, and replacement groups");
            AUnit.Assertions.Assert
              (After.Status = Posix_Tools.Exit_Status.Success and then After.Output = Dense
               and then Before.Status = Posix_Tools.Exit_Status.Success and then Before.Output = Dense,
               "large overlapping context windows emit each dense multiline record once");
         end;
      end;
      Test_Support.Write_File (Path, "hit" & LF & "hit hit" & LF & "hit" & LF);
      declare
         Fragments : constant Run_Outcome := Run_Rg (["-U", "-n", "-o", "-m1", "-A1", "(?s:hit.)", Path]);
         Replaced : constant Run_Outcome := Run_Rg (["-U", "-n", "-r", "X", "-m1", "-A1", "(?s:hit.)", Path]);
         Json : constant Run_Outcome := Run_Rg (["--json", "-U", "-m1", "-A1", "(?s:hit.)", Path]);
         Empty_Json : constant Run_Outcome := Run_Rg (["--json", "-U", "-m1", "-A1", "^", Path]);
      begin
         AUnit.Assertions.Assert
           (To_String (Fragments.Output) = "1:hit" & LF & "2:hit " & LF & "2:hit" & LF
            and then To_String (Replaced.Output) = "1:X" & LF & "2:XX" & LF,
            "matching context enumerates delimiter-consuming submatches in its own replacement block");
         AUnit.Assertions.Assert
           (Test_Support.Contains (To_String (Json.Output), """matches"":3")
            and then Test_Support.Contains (To_String (Json.Output), """match"":{""text"":""hit\n""},""start"":4")
            and then Test_Support.Occurrences (To_String (Empty_Json.Output), """type"":""match""") = 2,
            "context JSON retains trailing submatches and separates independent empty-match events");
      end;
      Test_Support.Write_File (Path, "hit" & LF & "hit" & LF & "hit" & LF);
      declare
         Replaced : constant Run_Outcome := Run_Rg (["-U", "-n", "-r", "X", "-m1", "-A2", "hit\n|hit", Path]);
         Fragments : constant Run_Outcome :=
           Run_Rg (["-U", "-n", "-o", "-r", "X", "-m1", "-A2", "hit\n|hit", Path]);
      begin
         AUnit.Assertions.Assert
           (To_String (Replaced.Output) = "1:X" & LF & "2:X" & LF & "3:X" & LF
            and then Fragments.Output = Replaced.Output,
            "context replacement grouping and numbering do not inherit removed multiline delimiters");
      end;
      Test_Support.Write_File (Path, "hit");
      declare
         Ending : constant Run_Outcome := Run_Rg (["-U", "-n", "$", Path]);
         Json : constant Run_Outcome := Run_Rg (["--json", "-U", "$", Path]);
         Replaced : constant Run_Outcome := Run_Rg (["-U", "-n", "-r", "X", "$", Path]);
         Fragments : constant Run_Outcome := Run_Rg (["-U", "-n", "-o", "$", Path]);
         Counted : constant Run_Outcome := Run_Rg (["-U", "--count-matches", "$", Path]);
      begin
         AUnit.Assertions.Assert
           (Ending.Status = Posix_Tools.Exit_Status.Success and then To_String (Ending.Output) = "1:hit" & LF
            and then Replaced.Output = Ending.Output and then Fragments.Output = Ending.Output
            and then To_String (Counted.Output) = "1" & LF
            and then Test_Support.Contains (To_String (Json.Output), """submatches"":[]")
            and then Test_Support.Contains (To_String (Json.Output), """matches"":0"),
            "empty EOF matches belong to the final unterminated record");
      end;
      Test_Support.Write_File (Path, "start" & LF & "hit" & LF & "other" & LF);
      declare
         Pattern : constant String := "(?-m:hit$)|start";
         Contextual : constant Run_Outcome := Run_Rg (["-U", "-n", "-m1", "-A1", Pattern, Path]);
         CRLF_Context : constant Run_Outcome := Run_Rg (["-U", "--crlf", "-n", "-m1", "-A1", Pattern, Path]);
         Json : constant Run_Outcome := Run_Rg (["--json", "-U", "-m1", "-A1", Pattern, Path]);
         Replaced : constant Run_Outcome := Run_Rg (["-U", "-n", "-r", "X", "-m1", "-A1", Pattern, Path]);
      begin
         AUnit.Assertions.Assert
           (To_String (Contextual.Output) = "1:start" & LF & "2:hit" & LF
            and then To_String (CRLF_Context.Output) = "1:start" & LF & "2-hit" & LF
            and then To_String (Replaced.Output) = "1:X" & LF & "2:hit" & LF
            and then Test_Support.Occurrences (To_String (Json.Output), """type"":""match""") = 2
            and then Test_Support.Contains (To_String (Json.Output), """matched_lines"":2")
            and then Test_Support.Contains (To_String (Json.Output), """submatches"":[]"),
            "classified matching context remains selected when full-record enumeration has no submatches");
      end;
      Test_Support.Write_File (Path, "hit" & ASCII.CR & LF);
      declare
         Ordinary : constant Run_Outcome := Run_Rg (["-U", "-n", "hit$", Path]);
         CRLF : constant Run_Outcome := Run_Rg (["-U", "--crlf", "-n", "hit$", Path]);
         Contextual : constant Run_Outcome := Run_Rg (["-U", "--crlf", "-n", "hit$|miss\nend", Path]);
      begin
         AUnit.Assertions.Assert
           (Ordinary.Status = Posix_Tools.Commands.Rg.No_Matches and then Length (Ordinary.Output) = 0
            and then CRLF.Status = Posix_Tools.Exit_Status.Success
            and then To_String (CRLF.Output) = "1:hit" & ASCII.CR & LF
            and then Contextual.Output = CRLF.Output,
            "LF and CRLF anchor policies agree across streaming and full-input strategies");
      end;
      Test_Support.Write_File (Path, "start" & LF & "hit" & ASCII.CR & LF);
      declare
         Contextual : constant Run_Outcome :=
           Run_Rg (["-U", "--crlf", "-n", "-m1", "-A1", "(?-m:hit$)|start", Path]);
      begin
         AUnit.Assertions.Assert
           (To_String (Contextual.Output) = "1:start" & LF & "2:hit" & ASCII.CR & LF,
            "CRLF classification excludes the paired terminator even with scoped non-multiline anchors");
      end;
      Test_Support.Write_File (Path, "left" & ASCII.CR & "hit" & LF);
      declare
         Ordinary : constant Run_Outcome := Run_Rg (["-U", "-n", "^hit$", Path]);
         CRLF : constant Run_Outcome := Run_Rg (["-U", "--crlf", "-n", "^hit$", Path]);
      begin
         AUnit.Assertions.Assert
           (Ordinary.Status = Posix_Tools.Commands.Rg.No_Matches
            and then To_String (CRLF.Output) = "1:left" & ASCII.CR & "hit" & LF,
            "CR anchors are enabled only by CRLF policy, including lone CR boundaries");
      end;
      Test_Support.Delete_If_Exists (Path);
   end Test_Multiline_Search;
   procedure Test_Match_Progression (T : in out Fixture) is
      pragma Unreferenced (T);
      LF : constant Character := ASCII.LF;
      Path : constant String := Test_Support.Work_Path ("rg-match-progression.txt");
      Accent : constant String := Character'Val (16#C3#) & Character'Val (16#A9#);
   begin
      for Multiline in Boolean loop
         declare
            function Search (Args : Posix_Tools.Arguments.Vector) return Run_Outcome is
               Effective : Posix_Tools.Arguments.Vector := Args;
            begin
               if Multiline then
                  Effective.Prepend ("-U");
               end if;
               Effective.Append (Path);
               return Run_Rg (Effective);
            end Search;
         begin
            Test_Support.Write_File (Path, "ab" & LF);
            declare
               Replaced : constant Run_Outcome := Search (["-r", "X", "a*"]);
               Stats : constant Run_Outcome := Search (["--stats", "a*"]);
               First_Empty : constant Run_Outcome := Search (["-r", "X", "-e", "a*", "-e", "b"]);
               First_Nonempty : constant Run_Outcome := Search (["-r", "X", "-e", "b", "-e", "a*"]);
               Fragments : constant Run_Outcome := Search (["-n", "--column", "--byte-offset", "-o", "a*"]);
            begin
               AUnit.Assertions.Assert
                 (To_String (Replaced.Output) = "XbX" & LF
                  and then Test_Support.Contains (To_String (Stats.Output), LF & "2 matches" & LF)
                  and then First_Empty.Output = Replaced.Output
                  and then To_String (First_Nonempty.Output) = "XX" & LF,
                  "empty adjacency suppression respects merged pattern priority in both search strategies");
               AUnit.Assertions.Assert
                 (To_String (Fragments.Output) = "1:1:0:a" & LF & "1:3:2:" & LF,
                  "match-only empty positions, multiline=" & Boolean'Image (Multiline)
                  & ", output=" & To_String (Fragments.Output));
            end;
            Test_Support.Write_File (Path, "a" & Accent & LF);
            declare
               Replaced : constant Run_Outcome := Search (["-r", "X", "a*"]);
            begin
               AUnit.Assertions.Assert
                 (To_String (Replaced.Output) = "X" & Accent & "X" & LF,
                  "skipping an adjacent empty match preserves the following UTF-8 character");
            end;
         end;
      end loop;
      Test_Support.Write_File (Path, LF & "ab" & LF);
      declare
         Empty : constant Run_Outcome := Run_Rg (["-U", "-n", "-o", "z*", Path]);
         Anchors : constant Run_Outcome := Run_Rg (["-U", "-n", "-o", "^|$", Path]);
         Spanning : constant Run_Outcome := Run_Rg (["-U", "-n", "-o", "a*|x\ny", Path]);
      begin
         AUnit.Assertions.Assert
           (To_String (Empty.Output) = "1:" & LF & "2:" & LF & "2:" & LF & "2:" & LF
            and then Length (Anchors.Output) = 0
            and then To_String (Spanning.Output) = "2:a" & LF,
            "record-local empty fragments include blank records without changing full-input printer scope");
      end;
      Test_Support.Delete_If_Exists (Path);
   end Test_Match_Progression;

   procedure Test_Record_Endings (T : in out Fixture) is
      pragma Unreferenced (T);
      LF : constant Character := ASCII.LF;
      CRLF : constant String := ASCII.CR & LF;
      Path : constant String := Test_Support.Work_Path ("rg-record-endings.txt");
   begin
      for Multiline in Boolean loop
         for Ending of Posix_Tools.Arguments.Vector'([String'(1 => LF), CRLF, ""]) loop
            Test_Support.Write_File (Path, "hit" & Ending);
            declare
               function Search (Args : Posix_Tools.Arguments.Vector) return Run_Outcome is
                  Effective : Posix_Tools.Arguments.Vector := ["--crlf", "-n"];
               begin
                  if Multiline then
                     Effective.Append ("-U");
                  end if;
                  for Arg of Args loop
                     Effective.Append (Arg);
                  end loop;
                  Effective.Append (Path);
                  return Run_Rg (Effective);
               end Search;
               Whole : constant Run_Outcome := Search (["hit$"]);
               Fragments : constant Run_Outcome := Search (["-o", "hit$"]);
               Replaced : constant Run_Outcome := Search (["-r", "X", "hit$"]);
               Literal : constant Run_Outcome := Search (["-r", "X", "hit"]);
               Preserved : constant String := (if Ending = "" then CRLF else Ending);
            begin
               AUnit.Assertions.Assert
                 (To_String (Whole.Output) = "1:hit" & Preserved
                  and then To_String (Fragments.Output) = "1:hit" & CRLF
                  and then To_String (Literal.Output) = "1:X" & Preserved
                  and then To_String (Replaced.Output) = "1:X" & (if Multiline then CRLF else Preserved),
                  "CRLF output preserves source endings and terminates new fragments explicitly");
            end;
         end loop;
      end loop;
      Test_Support.Write_File (Path, "left" & ASCII.CR & "hit" & LF & "tail");
      declare
         Replaced : constant Run_Outcome := Run_Rg (["-U", "--crlf", "-n", "-r", "X", "hit$", Path]);
         Contextual : constant Run_Outcome := Run_Rg (["-U", "--crlf", "-n", "-A1", "hit$", Path]);
      begin
         AUnit.Assertions.Assert
           (To_String (Replaced.Output) = "1:left" & ASCII.CR & "X" & CRLF
            and then To_String (Contextual.Output) = "1:left" & ASCII.CR & "hit" & LF & "2-tail" & CRLF,
            "rewritten records and unterminated context use CRLF without changing embedded carriage returns");
      end;
      Test_Support.Write_File (Path, "hit");
      declare
         Stats : constant Run_Outcome := Run_Rg (["-U", "--crlf", "--stats", "hit$", Path]);
         Null_Data : constant Run_Outcome := Run_Rg (["-U", "--crlf", "--null-data", "-o", "hit", Path]);
      begin
         AUnit.Assertions.Assert
           (Test_Support.Contains (To_String (Stats.Output), LF & "5 bytes printed" & LF)
            and then To_String (Null_Data.Output) = "hit" & ASCII.NUL,
            "CRLF byte accounting includes both bytes while NUL output retains precedence");
      end;
      Test_Support.Delete_If_Exists (Path);
   end Test_Record_Endings;

   procedure Test_Null_Anchor_Scope (T : in out Fixture) is
      pragma Unreferenced (T);
      NUL : constant Character := ASCII.NUL;
      Path : constant String := Test_Support.Work_Path ("rg-null-anchor-scope.txt");
   begin
      for Terminated in Boolean loop
         Test_Support.Write_File (Path, "a" & NUL & "b" & (if Terminated then String'(1 => NUL) else ""));
         for Pattern of Posix_Tools.Arguments.Vector'(["^", "(?-m:^)"]) loop
            declare
               Selected : constant Run_Outcome := Run_Rg (["-U", "--null-data", "-n", Pattern, Path]);
               Capped : constant Run_Outcome := Run_Rg (["-U", "--null-data", "-n", "-m1", Pattern, Path]);
               Counted : constant Run_Outcome := Run_Rg (["-U", "--null-data", "-c", "--stats", Pattern, Path]);
               Fragments : constant Run_Outcome := Run_Rg (["-U", "--null-data", "-n", "-o", Pattern, Path]);
               Replaced : constant Run_Outcome := Run_Rg (["-U", "--null-data", "-n", "-r", "X", Pattern, Path]);
               Json : constant Run_Outcome := Run_Rg (["-U", "--null-data", "--json", Pattern, Path]);
            begin
               AUnit.Assertions.Assert
                 (To_String (Selected.Output) = "1:a" & NUL & "2:b" & NUL
                  and then To_String (Capped.Output) = "1:a" & NUL
                  and then Test_Support.Contains (To_String (Counted.Output), "2" & NUL & ASCII.LF & "2 matches")
                  and then To_String (Fragments.Output) = "1:" & NUL & "2:" & NUL
                  and then To_String (Replaced.Output) = "1:Xa" & NUL & "2:Xb" & NUL
                  and then Test_Support.Occurrences (To_String (Json.Output), """type"":""match""") = 2
                  and then Test_Support.Contains (To_String (Json.Output), """matches"":2"),
                  "NUL record-start anchors classify, enumerate, and render each record in its own scope");
            end;
            for Flag of Posix_Tools.Arguments.Vector'(["-q", "-l", "--files-without-match", "-c"]) loop
               declare
                  Inverted : constant Run_Outcome := Run_Rg (["-U", "--null-data", "-v", Flag, Pattern, Path]);
               begin
                  AUnit.Assertions.Assert
                    (Inverted.Status =
                       (if Flag = "--files-without-match" then Posix_Tools.Exit_Status.Success
                        else Posix_Tools.Commands.Rg.No_Matches)
                     and then To_String (Inverted.Output) =
                       (if Flag = "--files-without-match" then Path & NUL else ""),
                     "inverted NUL anchor searches do not select later matched records");
               end;
            end loop;
         end loop;
      end loop;
      Test_Support.Write_File (Path, String'(1 .. 2 => NUL));
      declare
         Empty : constant Run_Outcome := Run_Rg (["-U", "--null-data", "-n", "^", Path]);
         EOF_Only : constant Run_Outcome := Run_Rg (["-U", "--null-data", "-n", "$", Path]);
         Both_Ends : constant Run_Outcome := Run_Rg (["-U", "--null-data", "-n", "^$", Path]);
      begin
         AUnit.Assertions.Assert
           (To_String (Empty.Output) = "1:" & NUL & "2:" & NUL
            and then EOF_Only.Status = Posix_Tools.Commands.Rg.No_Matches
            and then Both_Ends.Status = Posix_Tools.Commands.Rg.No_Matches,
            "record-start scope retains empty records without changing EOF-only anchor scope");
      end;
      Test_Support.Write_File (Path, "a" & NUL & "b");
      declare
         Boundary : constant Run_Outcome := Run_Rg (["-U", "--null-data", "-n", "^\B|$", Path]);
      begin
         AUnit.Assertions.Assert
           (To_String (Boundary.Output) = "2:b" & NUL,
            "word-boundary assertions retain full-input scope when a NUL start probe alone is insufficient");
      end;
      Test_Support.Delete_If_Exists (Path);
   end Test_Null_Anchor_Scope;

   procedure Test_Multiline_Existence (T : in out Fixture) is
      pragma Unreferenced (T);
      LF : constant Character := ASCII.LF;
      Path : constant String := Test_Support.Work_Path ("rg-multiline-existence.txt");

      procedure Check_Inverted (Pattern, Input : String; Has_Unmatched : Boolean) is
      begin
         Test_Support.Write_File (Path, Input);
         for Flag of Posix_Tools.Arguments.Vector'(["-q", "-l", "--files-without-match"]) loop
            declare
               Result : constant Run_Outcome := Run_Rg (["-U", "-v", Flag, Pattern, Path]);
               Prints_Path : constant Boolean :=
                 (if Flag = "--files-without-match" then not Has_Unmatched
                  else Flag = "-l" and then Has_Unmatched);
               Succeeds : constant Boolean :=
                 (if Flag = "--files-without-match" then not Has_Unmatched else Has_Unmatched);
            begin
               AUnit.Assertions.Assert
                 (Result.Status =
                    (if Succeeds then Posix_Tools.Exit_Status.Success else Posix_Tools.Commands.Rg.No_Matches)
                  and then To_String (Result.Output) = (if Prints_Path then Path & LF else "")
                  and then Length (Result.Errors) = 0,
                  "inverted existence searches prove record gaps and preserve fully covered inputs: " & Pattern);
            end;
         end loop;
      end Check_Inverted;
   begin
      Test_Support.Write_File (Path, "hit" & LF & String'(1 .. 50_000 => 'z') & LF);
      for Flag of Posix_Tools.Arguments.Vector'(["-q", "-l", "--files-without-match"]) loop
         for Separate_Patterns in Boolean loop
            declare
               Args : Posix_Tools.Arguments.Vector := ["-U", Flag];
            begin
               if Separate_Patterns then
                  for Arg of Posix_Tools.Arguments.Vector'(["-e", "hit", "-e", "(?s:.*x)"]) loop
                     Args.Append (Arg);
                  end loop;
               else
                  Args.Append ("hit|(?s:.*x)");
               end if;
               Args.Append (Path);
               declare
                  Result : constant Run_Outcome := Run_Rg (Args);
               begin
                  AUnit.Assertions.Assert
                    (Result.Status =
                       (if Flag = "--files-without-match" then Posix_Tools.Commands.Rg.No_Matches
                        else Posix_Tools.Exit_Status.Success)
                     and then To_String (Result.Output) = (if Flag = "-l" then Path & LF else "")
                     and then Length (Result.Errors) = 0,
                     "existence modes stop before advancing a successful cursor or starting unnecessary patterns");
               end;
            end;
         end loop;
      end loop;
      declare
         Statistics : constant Run_Outcome := Run_Rg (["-U", "-q", "--stats", "hit|(?s:.*x)", Path]);
         Missing : constant Run_Outcome := Run_Rg (["-U", "-q", "other|x\ny", Path]);
      begin
         AUnit.Assertions.Assert
           (Statistics.Status = Posix_Tools.Commands.Rg.Trouble
            and then Test_Support.Contains (To_String (Statistics.Errors), "matching limit exceeded")
            and then Missing.Status = Posix_Tools.Commands.Rg.No_Matches,
            "statistics require complete matching and existence queries still detect no-match inputs");
      end;
      declare
         Tail : constant String := "bad" & String'(1 .. 200_000 => 'z') & LF;
         Pattern : constant String := "hit|bad(?s:.*x)";
      begin
         Check_Inverted (Pattern, "miss" & LF & "hit" & LF & Tail, True);
         Check_Inverted (Pattern, "hit" & LF & "miss" & LF & "hit" & LF & Tail, True);
         Check_Inverted ("a\nb|" & Pattern, "a" & LF & "b" & LF & "miss" & LF & "hit" & LF & Tail, True);
         Test_Support.Write_File (Path, "miss" & LF & "hit" & LF & Tail);
         for Flag of Posix_Tools.Arguments.Vector'(["-q", "-l", "--files-without-match"]) loop
            for Reversed in Boolean loop
               declare
                  Result : constant Run_Outcome := Run_Rg
                    (["-U", "-v", Flag, "-e", (if Reversed then "bad(?s:.*x)" else "hit"),
                      "-e", (if Reversed then "hit" else "bad(?s:.*x)"), Path]);
               begin
                  AUnit.Assertions.Assert
                    (Result.Status =
                       (if Flag = "--files-without-match" then Posix_Tools.Commands.Rg.No_Matches
                        else Posix_Tools.Exit_Status.Success)
                     and then To_String (Result.Output) = (if Flag = "-l" then Path & LF else "")
                     and then Length (Result.Errors) = 0,
                     "inverted existence searches bound every initial pattern before an expensive later record");
               end;
            end loop;
         end loop;
         declare
            Statistics : constant Run_Outcome := Run_Rg (["-U", "-v", "-q", "--stats", Pattern, Path]);
         begin
            AUnit.Assertions.Assert
              (Statistics.Status = Posix_Tools.Commands.Rg.Trouble
               and then Test_Support.Contains (To_String (Statistics.Errors), "matching limit exceeded"),
               "inverted existence queries still finish matching when statistics are requested");
         end;
      end;
      Check_Inverted ("a\nb|bad(?s:.*x)", "a" & LF & "b" & LF, False);
      Check_Inverted ("hit|(?-m:$)", "hit", False);
      Check_Inverted ("hit|(?-m:$)", "hit" & LF & "miss", False);
      Check_Inverted ("hit|(?-m:$)", "hit" & LF & "miss" & LF, True);
      Check_Inverted ("x\ny", "miss" & LF, True);
      Test_Support.Write_File (Path, "a" & LF & "b" & LF);
      declare
         Result : constant Run_Outcome :=
           Run_Rg (["-U", "-v", "-q", "-e", "b(?s:.*)", "-e", "a\n", Path]);
      begin
         AUnit.Assertions.Assert
           (Result.Status = Posix_Tools.Commands.Rg.No_Matches and then Length (Result.Errors) = 0,
            "inverted gaps use the earliest candidate across all patterns, including spanning coverage");
      end;
      Test_Support.Write_File (Path, "hit" & String'(1 .. 200_000 => 'z') & LF & "miss" & LF);
      for Flag of Posix_Tools.Arguments.Vector'(["-q", "-l", "--files-without-match", "-c"]) loop
         declare
            Result : constant Run_Outcome :=
              Run_Rg (["-U", "-v", Flag, "-e", "hit", "-e", "hit(?s:.*x)", Path]);
         begin
            AUnit.Assertions.Assert
              (Result.Status =
                 (if Flag = "--files-without-match" then Posix_Tools.Commands.Rg.No_Matches
                  else Posix_Tools.Exit_Status.Success)
               and then To_String (Result.Output) =
                 (if Flag = "-l" then Path & LF elsif Flag = "-c" then "1" & LF else "")
               and then Length (Result.Errors) = 0,
               "a winning match at the current position bypasses later patterns that cannot precede it");
         end;
      end loop;
      for Multiline in Boolean loop
         for Inverted in Boolean loop
            for Flag of Posix_Tools.Arguments.Vector'(["-q", "-l", "--files-without-match"]) loop
               declare
                  Args : Posix_Tools.Arguments.Vector;
                  Has_Selection : constant Boolean := not Inverted;
                  Succeeds : constant Boolean :=
                    (if Flag = "--files-without-match" then not Has_Selection else Has_Selection);
                  Prints_Path : constant Boolean :=
                    (if Flag = "--files-without-match" then not Has_Selection
                     else Flag = "-l" and then Has_Selection);
               begin
                  if Multiline then
                     Args.Append ("-U");
                  end if;
                  if Inverted then
                     Args.Append ("-v");
                  end if;
                  for Arg of Posix_Tools.Arguments.Vector'([Flag, "-e", "^", "-e", "hit.*x", Path]) loop
                     Args.Append (Arg);
                  end loop;
                  declare
                     Result : constant Run_Outcome := Run_Rg (Args);
                  begin
                     AUnit.Assertions.Assert
                       (Result.Status =
                          (if Succeeds then Posix_Tools.Exit_Status.Success else Posix_Tools.Commands.Rg.No_Matches)
                        and then To_String (Result.Output) = (if Prints_Path then Path & LF else "")
                        and then Length (Result.Errors) = 0,
                        "streaming existence classification skips patterns after the record outcome is known");
                  end;
               end;
            end loop;
         end loop;
      end loop;
      declare
         Stats : constant Run_Outcome := Run_Rg (["-U", "-q", "--stats", "-e", "^", "-e", "hit.*x", Path]);
      begin
         AUnit.Assertions.Assert
           (Stats.Status = Posix_Tools.Commands.Rg.Trouble
            and then Test_Support.Contains (To_String (Stats.Errors), "matching limit exceeded"),
            "statistics still evaluate the patterns needed for complete match enumeration");
      end;
      for Inverted in Boolean loop
         declare
            Args : Posix_Tools.Arguments.Vector := ["-U", "-q", "-r", "X", "-e", "^", "-e", "hit.*x"];
         begin
            if Inverted then
               Args.Append ("-v");
            end if;
            Args.Append (Path);
            declare
               Result : constant Run_Outcome := Run_Rg (Args);
            begin
               AUnit.Assertions.Assert
                 (Result.Status =
                    (if Inverted then Posix_Tools.Commands.Rg.No_Matches else Posix_Tools.Exit_Status.Success)
                  and then Length (Result.Output) = 0 and then Length (Result.Errors) = 0,
                  "ignored replacement options do not force enumeration in an existence-only query");
            end;
         end;
      end loop;
      Test_Support.Write_File (Path, "first later" & LF);
      declare
         Columns : constant Run_Outcome := Run_Rg (["--column", "-e", "later", "-e", "first", Path]);
      begin
         AUnit.Assertions.Assert
           (To_String (Columns.Output) = "1:1:first later" & LF,
            "record existence shortcuts do not change earliest-column selection in ordinary output");
      end;
      Test_Support.Delete_If_Exists (Path);
   end Test_Multiline_Existence;

   procedure Test_Multiline_Inversion (T : in out Fixture) is
      pragma Unreferenced (T);
      LF : constant Character := ASCII.LF;
      Path : constant String := Test_Support.Work_Path ("rg-multiline-inversion.txt");
   begin
      Test_Support.Write_File (Path, "a" & LF & "b" & LF & "a" & LF);
      declare
         Selected : constant Run_Outcome := Run_Rg (["-U", "-n", "-v", "a|\nb", Path]);
         Multiple : constant Run_Outcome := Run_Rg (["-U", "-n", "-v", "-e", "a", "-e", "\nb", Path]);
         Counted : constant Run_Outcome := Run_Rg (["-U", "-c", "-v", "a|\nb", Path]);
         Contextual : constant Run_Outcome := Run_Rg (["-U", "-n", "-v", "-C1", "a|\nb", Path]);
         Json : constant Run_Outcome := Run_Rg (["-U", "--json", "-v", "a|\nb", Path]);
         Anchored : constant Run_Outcome := Run_Rg (["-U", "-n", "-v", "(?-m:^)", Path]);
      begin
         AUnit.Assertions.Assert
           (Selected.Status = Posix_Tools.Exit_Status.Success and then To_String (Selected.Output) = "2:b" & LF
            and then Multiple.Output = Selected.Output and then To_String (Counted.Output) = "1" & LF
            and then To_String (Contextual.Output) = "1-a" & LF & "2:b" & LF & "3-a" & LF
            and then Test_Support.Contains (To_String (Json.Output), """text"":""b\n""},""line_number"":2")
            and then Anchored.Status = Posix_Tools.Commands.Rg.No_Matches,
            "inversion resumes after each matched record block with the remaining subject as its anchor scope");
      end;
      for Flag of Posix_Tools.Arguments.Vector'(["-q", "-l", "--files-without-match"]) loop
         declare
            Result : constant Run_Outcome := Run_Rg (["-U", "-v", Flag, "a|\nb", Path]);
         begin
            AUnit.Assertions.Assert
              (Result.Status =
                 (if Flag = "--files-without-match" then Posix_Tools.Commands.Rg.No_Matches
                  else Posix_Tools.Exit_Status.Success)
               and then To_String (Result.Output) = (if Flag = "-l" then Path & LF else ""),
               "inverted existence results retain gaps after delimiter-spanning alternatives");
         end;
      end loop;
      Test_Support.Write_File (Path, "a" & LF & "b" & LF & "c" & LF & "d" & LF);
      declare
         Selected : constant Run_Outcome := Run_Rg (["-U", "-n", "-v", "a|\nb|b\nc", Path]);
         Capped : constant Run_Outcome := Run_Rg (["-U", "-n", "-v", "-m1", "a|\nb|b\nc", Path]);
      begin
         AUnit.Assertions.Assert
           (To_String (Selected.Output) = "4:d" & LF
            and then To_String (Capped.Output) = "2:b" & LF & "3:c" & LF & "4:d" & LF,
            "inversion skips spanning blocks and retains the positive match budget before selecting the tail");
      end;
      Test_Support.Write_File (Path, "ab" & LF & "a" & LF & "b" & LF);
      declare
         Stats : constant Run_Outcome := Run_Rg (["-U", "-v", "-m1", "-n", "--stats", "^|$", Path]);
         Json : constant Run_Outcome := Run_Rg (["-U", "-v", "-m1", "--json", "^|$", Path]);
         Empty_Matches : constant String :=
           Posix_Tools.Commands.Rg.Json.Submatch ("", 0, 0) & ','
           & Posix_Tools.Commands.Rg.Json.Submatch ("", 1, 1);
      begin
         AUnit.Assertions.Assert
           (Test_Support.Contains (To_String (Stats.Output), LF & "4 matches" & LF & "2 matched lines" & LF)
            and then Test_Support.Contains (To_String (Json.Output),
              Posix_Tools.Commands.Rg.Json.Line_Event ("match", Path, "a", True, 2, 3, Empty_Matches))
            and then Test_Support.Contains (To_String (Json.Output),
              Posix_Tools.Commands.Rg.Json.Line_Event ("match", Path, "b", True, 3, 5, Empty_Matches))
            and then Test_Support.Contains (To_String (Json.Output), """matches"":4"),
            "inverted text statistics and JSON events enumerate the same selected-record matches");
      end;
      Test_Support.Write_File (Path, "hit" & LF & "hit" & LF & "miss" & LF);
      declare
         Json : constant Run_Outcome := Run_Rg (["-U", "-v", "-m1", "--json", "-r", "<$1>", "(hit)|x\ny", Path]);
         Expected : constant String := Posix_Tools.Commands.Rg.Json.Submatch ("hit", 0, 3, "<hit>", True);
      begin
         AUnit.Assertions.Assert
           (Test_Support.Contains (To_String (Json.Output),
              Posix_Tools.Commands.Rg.Json.Line_Event ("match", Path, "hit", True, 2, 4, Expected))
            and then Test_Support.Contains (To_String (Json.Output),
              Posix_Tools.Commands.Rg.Json.Line_Event ("match", Path, "miss", True, 3, 8, ""))
            and then Test_Support.Contains (To_String (Json.Output), """matches"":1"),
            "inverted JSON retains replacement captures without inventing submatches in unmatched records");
      end;
      Test_Support.Delete_If_Exists (Path);
   end Test_Multiline_Inversion;

   procedure Test_Multiline_Storage (T : in out Fixture) is
      pragma Unreferenced (T);
      LF : constant Character := ASCII.LF;
      Path : constant String := Test_Support.Work_Path ("rg-multiline-storage.txt");
   begin
      Test_Support.Write_File (Path, String'(1 .. 4_000_000 => LF));
      for Flag of Posix_Tools.Arguments.Vector'(["-q", "-l", "--files-without-match"]) loop
         declare
            Result : constant Run_Outcome := Run_Rg (["-U", "--trace", Flag, "^", Path]);
         begin
            AUnit.Assertions.Assert
              (Result.Status =
                 (if Flag = "--files-without-match" then Posix_Tools.Commands.Rg.No_Matches
                  else Posix_Tools.Exit_Status.Success)
               and then Test_Support.Contains (To_String (Result.Errors), "with line strategy"),
               "record-independent existence queries stream a dense file instead of indexing every record");
         end;
      end loop;
      declare
         Bounded : constant Run_Outcome := Run_Rg (["-U", "-q", "\n", Path]);
      begin
         AUnit.Assertions.Assert
           (Bounded.Status = Posix_Tools.Commands.Rg.Trouble
            and then Test_Support.Contains (To_String (Bounded.Errors), "including record and match metadata"),
            "full-input buffering reports a resource error before record metadata can exhaust the heap");
      end;
      Test_Support.Write_File (Path, "a" & LF & "b" & LF);
      declare
         Capped_Inverse : constant Run_Outcome := Run_Rg (["-U", "-v", "-q", "-m1", "^|$", Path]);
      begin
         AUnit.Assertions.Assert
           (Capped_Inverse.Status = Posix_Tools.Exit_Status.Success,
            "streaming existence optimization preserves full-input positive budgets before inversion");
      end;
      Test_Support.Delete_If_Exists (Path);
   end Test_Multiline_Storage;

   procedure Test_Capped_Match_Work (T : in out Fixture) is
      pragma Unreferenced (T);
      LF : constant Character := ASCII.LF;
      Path : constant String := Test_Support.Work_Path ("rg-capped-match-work.txt");
   begin
      Test_Support.Write_File (Path, "hit" & LF & String'(1 .. 50_000 => 'z') & LF);
      for Pattern of Posix_Tools.Arguments.Vector'(["hit|(?s:.*x)", "(hit)|(?s:.*x)"]) loop
         declare
            Lines : constant Run_Outcome := Run_Rg (["-U", "-m1", Pattern, Path]);
            Counted : constant Run_Outcome := Run_Rg (["-U", "-m1", "--count-matches", Pattern, Path]);
            Fragments : constant Run_Outcome := Run_Rg (["-U", "-m1", "-o", Pattern, Path]);
            Replaced : constant Run_Outcome := Run_Rg (["-U", "-m1", "-r", "X", Pattern, Path]);
            Json : constant Run_Outcome := Run_Rg (["-U", "-m1", "--json", Pattern, Path]);
         begin
            AUnit.Assertions.Assert
              (Lines.Status = Posix_Tools.Exit_Status.Success and then To_String (Lines.Output) = "hit" & LF
               and then To_String (Counted.Output) = "1" & LF and then Fragments.Output = Lines.Output
               and then To_String (Replaced.Output) = "X" & LF
               and then Json.Status = Posix_Tools.Exit_Status.Success
               and then Test_Support.Contains (To_String (Json.Output), """matches"":1"),
               "capped modes bound subsequent cursor starts instead of matching unrelated later records");
         end;
      end loop;
      Test_Support.Write_File (Path, "hit x" & LF & "foo" & LF);
      declare
         Anchor : constant Run_Outcome := Run_Rg (["-U", "-m1", "-o", "hit|(?-m:x$)", Path]);
         Spanning : constant Run_Outcome := Run_Rg (["-U", "-m1", "--count-matches", "hit|x\nfoo", Path]);
      begin
         AUnit.Assertions.Assert
           (To_String (Anchor.Output) = "hit" & LF and then To_String (Spanning.Output) = "2" & LF,
            "bounded starts preserve absolute-anchor scope and matches extending past the selected record");
      end;
      Test_Support.Write_File (Path, "miss" & LF & "hit" & LF & "foo" & LF & "tail" & LF);
      declare
         Pattern : constant String := "hit|\nfoo";
         Selected : constant Run_Outcome := Run_Rg (["-U", "-m1", "-n", Pattern, Path]);
         Inverted : constant Run_Outcome := Run_Rg (["-U", "-m1", "-n", "-v", Pattern, Path]);
         Fragments : constant Run_Outcome := Run_Rg (["-U", "-m1", "-n", "-o", Pattern, Path]);
         After : constant Run_Outcome := Run_Rg (["-U", "-m1", "-n", "-A1", Pattern, Path]);
         Counted : constant Run_Outcome := Run_Rg (["-U", "-m1", "--count-matches", Pattern, Path]);
         Statistics : constant Run_Outcome := Run_Rg (["-U", "-m1", "--stats", Pattern, Path]);
         Json : constant Run_Outcome := Run_Rg (["-U", "-m1", "--json", Pattern, Path]);
         Primary_Span : constant Run_Outcome := Run_Rg (["-U", "-m1", "-n", "hit\nfoo", Path]);
      begin
         AUnit.Assertions.Assert
           (To_String (Selected.Output) = "2:hit" & LF and then Fragments.Output = Selected.Output
            and then To_String (Inverted.Output) = "1:miss" & LF & "3:foo" & LF & "4:tail" & LF
            and then To_String (After.Output) = "2:hit" & LF & "3-foo" & LF
            and then To_String (Primary_Span.Output) = "2:hit" & LF & "3:foo" & LF,
            "later submatches do not expand capped selection, inversion, or context beyond the primary match");
         AUnit.Assertions.Assert
           (To_String (Counted.Output) = "2" & LF
            and then Test_Support.Contains (To_String (Statistics.Output), LF & "2 matches" & LF)
            and then Test_Support.Contains (To_String (Statistics.Output), LF & "1 matched lines" & LF)
            and then Test_Support.Contains (To_String (Json.Output), """text"":""hit\n""},""line_number"":2")
            and then Test_Support.Contains
              (To_String (Json.Output), """match"":{""text"":""\n""},""start"":3,""end"":4"),
            "capped submatch counts survive while JSON ranges stay inside the emitted record block");
      end;
      Test_Support.Write_File (Path, "hit" & LF & "hit" & LF & "foo" & LF & "tail" & LF);
      declare
         Two : constant Run_Outcome := Run_Rg (["-U", "-m2", "-n", "hit|\nfoo", Path]);
      begin
         AUnit.Assertions.Assert
           (To_String (Two.Output) = "1:hit" & LF & "2:hit" & LF,
            "selection freezes at the match that consumes the final unit of a larger cap");
      end;
      Test_Support.Write_File (Path, "ab" & LF & "tail" & LF);
      declare
         Empty : constant Run_Outcome := Run_Rg (["-U", "-m1", "-o", "a*", Path]);
      begin
         AUnit.Assertions.Assert
           (To_String (Empty.Output) = "a" & LF & LF,
            "bounded starts retain the selected record's final empty match");
      end;
      Test_Support.Delete_If_Exists (Path);
   end Test_Capped_Match_Work;

   procedure Test_Late_Binary_Data (T : in out Fixture) is
      pragma Unreferenced (T);
      LF : constant Character := ASCII.LF;
      Root : constant String := Test_Support.Work_Path ("rg-late-binary");
      Path : constant String := Root & "/input.bin";
      Prefix : Unbounded_String;
   begin
      Ada.Directories.Create_Path (Root);
      for Index in 1 .. 320 loop
         Append (Prefix, String'(1 .. 1_023 => 'x') & LF);
      end loop;
      Test_Support.Write_File (Path, To_String (Prefix) & "hit" & ASCII.NUL & "tail" & LF & "other" & ASCII.NUL & LF);
      declare
         Explicit : constant Run_Outcome := Run_Rg (["-U", "(?s:hit.)", Path]);
         Binary : constant Run_Outcome := Run_Rg (["-U", "--binary", "(?s:hit.)", Path]);
         Json : constant Run_Outcome := Run_Rg (["-U", "--json", "(?s:hit.)", Path]);
         Text : constant Run_Outcome := Run_Rg (["-U", "-a", "(?s:hit.)", Path]);
         Discovered : constant Run_Outcome := Run_Rg (["-U", "(?s:hit.)", Root]);
         Nul_Data : constant Run_Outcome := Run_Rg (["-U", "--null-data", "-c", "(?s:hit.)", Path]);
      begin
         AUnit.Assertions.Assert
           (Explicit.Status = Posix_Tools.Exit_Status.Success
            and then To_String (Explicit.Output) = "binary file matches (found ""\0"" byte around offset 327683)" & LF
            and then Binary.Output = Explicit.Output
            and then Test_Support.Contains (To_String (Json.Output), """binary_offset"":327683"),
            "multiline binary summaries and JSON retain the first NUL beyond the initial prescan");
         AUnit.Assertions.Assert
           (To_String (Text.Output) = "hit" & ASCII.NUL & "tail" & LF
            and then Discovered.Status = Posix_Tools.Commands.Rg.No_Matches and then Length (Discovered.Output) = 0
            and then To_String (Nul_Data.Output) = "1" & ASCII.NUL,
            "late binary detection preserves text, recursive detection, and NUL-delimited policies");
      end;
      Test_Support.Delete_If_Exists (Root);
   end Test_Late_Binary_Data;

   procedure Test_Count_Policy (T : in out Fixture) is
      pragma Unreferenced (T);
      LF : constant Character := ASCII.LF;
      Path : constant String := Test_Support.Work_Path ("rg-multiline-count-policy.txt");
   begin
      Test_Support.Write_File (Path, "hit hit" & LF & "miss" & LF & "hit" & LF);
      for Pattern of Posix_Tools.Arguments.Vector'(["hit|x\ny", "(?s:hit.)", "hit$|hit"]) loop
         declare
            Counted : constant Run_Outcome := Run_Rg (["-U", "-c", Pattern, Path]);
            Matches : constant Run_Outcome := Run_Rg (["-U", "--count-matches", Pattern, Path]);
            Capped : constant Run_Outcome := Run_Rg (["-U", "-c", "-m1", Pattern, Path]);
            Inverted : constant Run_Outcome := Run_Rg (["-U", "-c", "-v", Pattern, Path]);
            Inverted_Cap : constant Run_Outcome := Run_Rg (["-U", "-c", "-v", "-m1", Pattern, Path]);
         begin
            AUnit.Assertions.Assert
              (Counted.Status = Posix_Tools.Exit_Status.Success and then To_String (Counted.Output) = "3" & LF
               and then Matches.Output = Counted.Output and then To_String (Capped.Output) = "2" & LF
               and then To_String (Inverted.Output) = "1" & LF
               and then To_String (Inverted_Cap.Output) = "2" & LF,
               "multiline count policy counts all matches while retaining selection budgets and inverted line counts");
         end;
      end loop;
      declare
         Record_Lines : constant Run_Outcome := Run_Rg (["-U", "-c", "hit", Path]);
         Record_Matches : constant Run_Outcome := Run_Rg (["-U", "--count-matches", "hit", Path]);
         Nullable : constant Run_Outcome := Run_Rg (["-U", "-c", "a*", Path]);
         Anchored_Nullable : constant Run_Outcome := Run_Rg (["-U", "-c", "^|a*", Path]);
         Inverted_Nullable : constant Run_Outcome := Run_Rg (["-U", "-c", "-v", "-m1", "a*", Path]);
         Last_Count : constant Run_Outcome := Run_Rg (["-U", "--count-matches", "-c", "hit", Path]);
         Last_Matches : constant Run_Outcome := Run_Rg (["-U", "-c", "--count-matches", "hit", Path]);
         Match_Only : constant Run_Outcome := Run_Rg (["-U", "-c", "-o", "hit", Path]);
         Ordinary_Anchors : constant Run_Outcome := Run_Rg (["-c", "hit$|hit", Path]);
      begin
         AUnit.Assertions.Assert
           (To_String (Record_Lines.Output) = "2" & LF and then Last_Count.Output = Record_Lines.Output
            and then Ordinary_Anchors.Output = Record_Lines.Output
            and then To_String (Record_Matches.Output) = "3" & LF
            and then Last_Matches.Output = Record_Matches.Output and then Match_Only.Output = Record_Matches.Output
            and then To_String (Nullable.Output) = "3" & LF
            and then To_String (Anchored_Nullable.Output) = "17" & LF
            and then Inverted_Nullable.Status = Posix_Tools.Commands.Rg.No_Matches
            and then Length (Inverted_Nullable.Output) = 0,
            "record-based counts, nullable scope, and count-option precedence remain distinct");
      end;
      declare
         Stats : constant Run_Outcome := Run_Rg (["-U", "-c", "--stats", "hit|x\ny", Path]);
         Named : constant Run_Outcome := Run_Rg (["-U", "-H", "-c", "hit|x\ny", Path]);
         Zero : constant Run_Outcome := Run_Rg (["-U", "-c", "--include-zero", "absent|x\ny", Path]);
         Quiet : constant Run_Outcome := Run_Rg (["-U", "-c", "-q", "hit|x\ny", Path]);
      begin
         AUnit.Assertions.Assert
           (Test_Support.Contains (To_String (Stats.Output), "3" & LF & LF & "3 matches" & LF)
            and then To_String (Named.Output) = Path & ":3" & LF
            and then Zero.Status = Posix_Tools.Commands.Rg.No_Matches and then To_String (Zero.Output) = "0" & LF
            and then Quiet.Status = Posix_Tools.Exit_Status.Success and then Length (Quiet.Output) = 0,
            "effective count modes retain statistics, path prefixes, zero counts, and quiet precedence");
      end;
      Test_Support.Write_File (Path, "word" & LF & " " & LF & "   " & LF & "word" & LF);
      declare
         Counted : constant Run_Outcome := Run_Rg (["-U", "-c", "-v", "-m1", "\b", Path]);
         Contextual : constant Run_Outcome := Run_Rg (["-U", "-v", "-m1", "-n", "-A2", "\b", Path]);
      begin
         AUnit.Assertions.Assert
           (To_String (Counted.Output) = "1" & LF
            and then To_String (Contextual.Output) = "2: " & LF & "3:   " & LF & "4-word" & LF,
            "record-based inverse limits count selected records and preserve matching trailing context");
      end;
      Test_Support.Write_File (Path, "hit hit" & ASCII.NUL);
      declare
         Anchors : constant Run_Outcome := Run_Rg (["-U", "--null-data", "-c", "hit$|hit", Path]);
         Newlines : constant Run_Outcome := Run_Rg (["-U", "--null-data", "-c", "hit|x\ny", Path]);
         Nullable : constant Run_Outcome := Run_Rg (["-U", "--null-data", "-c", "a*", Path]);
         Dot : constant Run_Outcome := Run_Rg (["-U", "--null-data", "-c", ".", Path]);
         Matches : constant Run_Outcome := Run_Rg (["-U", "--null-data", "--count-matches", "hit$|hit", Path]);
      begin
         AUnit.Assertions.Assert
           (To_String (Anchors.Output) = "1" & ASCII.NUL and then Newlines.Output = Anchors.Output
            and then Nullable.Output = Anchors.Output and then To_String (Dot.Output) = "8" & ASCII.NUL
            and then To_String (Matches.Output) = "2" & ASCII.NUL,
            "NUL-delimited count mode follows NUL consumption independently of newline anchors and scope");
      end;
      for Mode of Posix_Tools.Arguments.Vector'(["-c", "--count-matches"]) loop
         Test_Support.Write_File (Path, "a");
         declare
            Counted : constant Run_Outcome := Run_Rg (["-U", Mode, "^|$", Path]);
            EOF_Only : constant Run_Outcome := Run_Rg (["-U", Mode, "--stats", "$", Path]);
         begin
            AUnit.Assertions.Assert
              (To_String (Counted.Output) = "1" & LF
               and then Test_Support.Contains (To_String (EOF_Only.Output), "1" & LF & LF & "1 matches" & LF),
               "count summaries exclude a trailing EOF submatch but retain one match for an EOF-only block");
         end;
         Test_Support.Write_File (Path, "a" & LF & "end");
         declare
            Adjacent : constant Run_Outcome := Run_Rg (["-U", Mode, "a|(?-m:$)", Path]);
         begin
            AUnit.Assertions.Assert
              (To_String (Adjacent.Output) = "1" & LF,
               "adjacent matching records share the printer block when excluding its EOF submatch");
         end;
         Test_Support.Write_File (Path, "a" & LF & "miss" & LF & "end");
         declare
            Disjoint : constant Run_Outcome := Run_Rg (["-U", Mode, "--stats", "a|(?-m:$)", Path]);
         begin
            AUnit.Assertions.Assert
              (Test_Support.Contains (To_String (Disjoint.Output), "2" & LF & LF & "2 matches" & LF),
               "a disjoint EOF-only block retains its own minimum count independently of earlier matches");
         end;
      end loop;
      Test_Support.Write_File (Path, "ab" & LF & "a" & LF & "b" & LF);
      for Flag of Posix_Tools.Arguments.Vector'(["-q", "-l", "--files-without-match"]) loop
         declare
            Stats : constant Run_Outcome := Run_Rg (["-U", "-v", Flag, "-m1", "--stats", "^|$", Path]);
         begin
            AUnit.Assertions.Assert
              (Test_Support.Contains (To_String (Stats.Output), LF & "4 matches" & LF & "2 matched lines" & LF),
               "inverted quiet and file summaries enumerate matches when statistics are requested");
         end;
      end loop;
      declare
         Json_Quiet : constant Run_Outcome := Run_Rg (["-U", "-v", "-q", "-m1", "--json", "^|$", Path]);
      begin
         AUnit.Assertions.Assert
           (Test_Support.Occurrences (To_String (Json_Quiet.Output), """type"":""summary""") = 1
            and then Test_Support.Contains (To_String (Json_Quiet.Output), """matches"":4"),
            "quiet JSON uses summary counts even though individual JSON events are suppressed");
      end;
      for Mode of Posix_Tools.Arguments.Vector'(["-c", "--count-matches"]) loop
         declare
            Counted : constant Run_Outcome := Run_Rg (["-U", "-v", Mode, "-m1", "^|$", Path]);
            Stats : constant Run_Outcome := Run_Rg (["-U", "-v", Mode, "-m1", "--stats", "^|$", Path]);
            Second_Cap : constant Run_Outcome := Run_Rg (["-U", "-v", Mode, "-m2", "^|$", Path]);
            Zero : constant Run_Outcome := Run_Rg (["-U", "-v", Mode, "--include-zero", "^|$", Path]);
         begin
            AUnit.Assertions.Assert
              (To_String (Counted.Output) = "4" & LF and then To_String (Second_Cap.Output) = "2" & LF
               and then Test_Support.Contains (To_String (Stats.Output), "4" & LF & LF & "4 matches" & LF)
               and then Test_Support.Contains (To_String (Stats.Output), LF & "2 matched lines" & LF)
               and then Zero.Status = Posix_Tools.Commands.Rg.No_Matches and then To_String (Zero.Output) = "0" & LF,
               "inverted counts use matches per block while statistics retain selected-line totals");
         end;
      end loop;
      Test_Support.Write_File (Path, "a" & LF & "abbabb" & LF & "miss" & LF);
      declare
         Multiple : constant Run_Outcome := Run_Rg
           (["-U", "-v", "-c", "-m1", "-e", "a", "-e", "b+", "-e", "b", "-e", "x\ny", Path]);
      begin
         AUnit.Assertions.Assert
           (To_String (Multiple.Output) = "5" & LF,
            "inverted summaries merge ordered patterns and revisit deferred candidates as the block advances");
      end;
      Test_Support.Write_File (Path, "a" & LF & String'(1 .. 1_500 => 'b') & LF);
      declare
         Dense : constant Run_Outcome := Run_Rg (["-U", "-v", "-c", "-m1", "a|b|x\ny", Path]);
      begin
         AUnit.Assertions.Assert
           (To_String (Dense.Output) = "1500" & LF,
            "dense inverse count blocks retain each non-overlapping match");
      end;
      Test_Support.Delete_If_Exists (Path);
   end Test_Count_Policy;

   procedure Test_Multiline_Limits (T : in out Fixture) is
      pragma Unreferenced (T);
      LF : constant Character := ASCII.LF;
      Path : constant String := Test_Support.Work_Path ("rg-multiline-limits.txt");
   begin
      Test_Support.Write_File (Path, "miss" & LF & "other" & LF & "hit" & LF & "hit" & LF);
      declare
         Capped : constant Run_Outcome := Run_Rg (["-U", "-v", "-n", "-m1", "hit\nhit", Path]);
         Counted : constant Run_Outcome := Run_Rg (["-U", "-v", "-c", "-m1", "hit\nhit", Path]);
         Contextual : constant Run_Outcome := Run_Rg (["-U", "-v", "-n", "-m1", "-A1", "hit\nhit", Path]);
         Ordinary_Context : constant Run_Outcome := Run_Rg (["-U", "-v", "-n", "-A1", "hit\nhit", Path]);
         Json : constant Run_Outcome := Run_Rg (["--json", "-U", "-v", "-m1", "-A1", "hit\nhit", Path]);
      begin
         AUnit.Assertions.Assert
           (To_String (Capped.Output) = "1:miss" & LF & "2:other" & LF
            and then To_String (Counted.Output) = "2" & LF
            and then To_String (Contextual.Output) = "1:miss" & LF & "2:other" & LF & "3:hit" & LF
            and then To_String (Ordinary_Context.Output) = "1:miss" & LF & "2:other" & LF & "3-hit" & LF
            and then Json.Status = Posix_Tools.Exit_Status.Success
            and then Test_Support.Occurrences (To_String (Json.Output), """type"":""match""") = 3,
            "inverted caps retain unmatched ranges and reclassify capped trailing context without invalid JSON");
      end;
      Test_Support.Write_File
        (Path, "miss" & LF & "other" & LF & "hit" & LF & "hit" & LF
         & "x" & LF & "y" & LF & "hit" & LF & "hit" & LF & "tail" & LF & "end" & LF);
      declare
         One : constant Run_Outcome := Run_Rg (["-U", "-v", "-c", "-m1", "hit\nhit", Path]);
         Two : constant Run_Outcome := Run_Rg (["-U", "-v", "-c", "-m2", "hit\nhit", Path]);
      begin
         AUnit.Assertions.Assert
           (To_String (One.Output) = "8" & LF and then To_String (Two.Output) = "6" & LF,
            "inverted limits apply to accepted positive match-start records before complement selection");
      end;
      Test_Support.Write_File (Path, "hit" & LF & "hit hit" & LF & "hit" & LF);
      declare
         Capped : constant Run_Outcome := Run_Rg (["-U", "--stats", "-m1", "(?s:hit.)", Path]);
         Before : constant Run_Outcome := Run_Rg (["-U", "--stats", "-m1", "-B1", "(?s:hit.)", Path]);
         Contextual : constant Run_Outcome := Run_Rg (["-U", "--stats", "-m1", "-A1", "(?s:hit.)", Path]);
         Json : constant Run_Outcome := Run_Rg (["--json", "-U", "-m1", "-A1", "(?s:hit.)", Path]);
      begin
         AUnit.Assertions.Assert
           (Test_Support.Contains (To_String (Capped.Output), LF & "16 bytes searched" & LF)
            and then Test_Support.Contains (To_String (Before.Output), LF & "16 bytes searched" & LF)
            and then Test_Support.Contains (To_String (Contextual.Output), LF & "12 bytes searched" & LF)
            and then Test_Support.Contains (To_String (Json.Output), """bytes_searched"":12"),
            "logical searched bytes stop at the selection and context boundary rather than the buffered EOF");
      end;
      Test_Support.Write_File (Path, "x" & ASCII.CR & LF);
      for Pattern of Posix_Tools.Arguments.Vector'
        ([String'(1 => ASCII.CR), "[" & ASCII.CR & "]", "x" & ASCII.CR])
      loop
         declare
            Result : constant Run_Outcome := Run_Rg (["-U", "--crlf", "-n", Pattern, Path]);
         begin
            AUnit.Assertions.Assert
              (Result.Status = Posix_Tools.Exit_Status.Success
               and then To_String (Result.Output) = "1:x" & ASCII.CR & LF,
               "CR-consuming patterns retain full CRLF records for matching");
         end;
      end loop;
      Test_Support.Delete_If_Exists (Path);
   end Test_Multiline_Limits;

end Rg_Multiline_Tests;
