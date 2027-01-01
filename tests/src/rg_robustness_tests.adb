with Posix_Tools.Host_Adapters.Host;
with Ada.Directories;
with Ada.Streams.Stream_IO;
with Ada.Strings.Unbounded;
with AUnit.Assertions;
with Posix_Tools.Arguments;
with Posix_Tools.Commands.Contexts;
with Posix_Tools.Commands.Results;
with Posix_Tools.Commands.Rg;
with Posix_Tools.Commands.Rg.Input;
with Posix_Tools.Commands.Rg.Patterns;
with Posix_Tools.Commands.Rg.Traversal;
with Posix_Tools.Exit_Status;
with Posix_Tools.Host_Adapters.Vectored_Output;
with Regexp;
with System;
with Test_Contexts;
with Test_Support;

package body Rg_Robustness_Tests is
   use Ada.Strings.Unbounded;
   use type Ada.Streams.Stream_Element_Offset;
   use type Posix_Tools.Exit_Status.Code;
   use type Posix_Tools.Commands.Rg.Patterns.Pattern_Status;
   use type Posix_Tools.Commands.Rg.Input.Prefilter_Outcome;
   use type Regexp.Match_Status;

   type Run_Outcome is record
      Output : Unbounded_String;
      Errors : Unbounded_String;
      Status : Posix_Tools.Exit_Status.Code := Posix_Tools.Exit_Status.Success;
   end record;

   function Run_Rg
     (Args  : Posix_Tools.Arguments.Vector;
      Input : String) return Run_Outcome
   is
      Context : Test_Contexts.Capturing_Context;
      Result  : Posix_Tools.Commands.Results.Result;
   begin
      Context.Initialize ("rg", Args);
      Test_Contexts.Set_Standard_Input (Context, Input);
      Posix_Tools.Commands.Rg.Run (Context, Result);
      return
        (Output => To_Unbounded_String (Test_Contexts.Output (Context)),
         Errors => To_Unbounded_String (Test_Contexts.Error_Output (Context)),
         Status => Result.Status);
   end Run_Rg;

   procedure Test_Faults (T : in out Fixture) is
      pragma Unreferenced (T);
      Root       : constant String := Test_Support.Work_Path ("rg-robustness");
      Vanishing  : constant String := Root & "/vanishing.txt";
      Empty_File : constant String := Root & "/empty.txt";
      Boundary_File : constant String := Root & "/boundary.txt";
      Regex_Boundary_File : constant String := Root & "/regex-boundary.txt";
      Split_Record_File : constant String := Root & "/split-record.txt";
      Raw_Count_File : constant String := Root & "/raw-count.txt";
      Raw_Binary_Root : constant String := Root & "/raw-count-tree";
      Raw_Binary_File : constant String := Raw_Binary_Root & "/input.bin";
   begin
      Test_Support.Delete_If_Exists (Root);
      Ada.Directories.Create_Path (Root);
      Test_Support.Write_File (Vanishing, "hit" & ASCII.LF);
      Test_Support.Write_File (Empty_File, "");
      Ada.Directories.Create_Path (Root & "/.git");
      Test_Support.Write_File (Root & "/.git/metadata", "metadata" & ASCII.LF);

      declare
         Hidden       : constant Run_Outcome := Run_Rg (["--files", "--hidden", Root], "");
         No_Vcs       : constant Run_Outcome :=
           Run_Rg (["--files", "--hidden", "--no-ignore-vcs", Root], "");
         Unrestricted : constant Run_Outcome := Run_Rg (["--files", "-uu", Root], "");
         Long_Unrestricted : constant Run_Outcome :=
           Run_Rg (["--files", "--unrestricted", "--unrestricted", Root], "");
      begin
         AUnit.Assertions.Assert
           (not Test_Support.Contains (To_String (Hidden.Output), "/.git/metadata")
            and then Test_Support.Contains (To_String (No_Vcs.Output), "/.git/metadata")
            and then Test_Support.Contains (To_String (Unrestricted.Output), "/.git/metadata")
            and then Test_Support.Contains
              (To_String (Long_Unrestricted.Output), "/.git/metadata"),
            "VCS metadata follows ripgrep hidden and ignore-control precedence");
      end;

      declare
         Long_Aliases : constant Run_Outcome :=
           Run_Rg
             (["--regexp=hit", "--fixed-strings", "--no-fixed-strings",
               "--invert-match", "--no-invert-match"],
              "hit" & ASCII.LF & "miss" & ASCII.LF);
      begin
         AUnit.Assertions.Assert
           (Long_Aliases.Status = Posix_Tools.Exit_Status.Success
            and then To_String (Long_Aliases.Output) = "hit" & ASCII.LF,
            "ripgrep long aliases and inverse toggles preserve option precedence");
      end;

      declare
         Literal : constant String := "boundary_literal_12345";
         Filler  : constant String
           (1 .. Natural (Posix_Tools.Commands.Rg.Input.Buffer_Length) - 5) := [others => 'x'];
      begin
         Test_Support.Write_File (Boundary_File, Filler & Literal & ASCII.LF);
         declare
            Boundary : constant Run_Outcome :=
              Run_Rg (["-l", "-F", Literal, Boundary_File], "");
         begin
            AUnit.Assertions.Assert
              (Boundary.Status = Posix_Tools.Exit_Status.Success
               and then To_String (Boundary.Output) = Boundary_File & ASCII.LF,
               "a required literal crossing the raw prefilter boundary is found");
         end;
      end;

      declare
         Prefix : constant String := "boundary_literal_";
         Filler : constant String
           (1 .. Natural (Posix_Tools.Commands.Rg.Input.Buffer_Length) - 5) := [others => 'x'];
      begin
         Test_Support.Write_File (Regex_Boundary_File, Filler & Prefix & "12345" & ASCII.LF);
         Test_Support.Write_File (Split_Record_File, Prefix & ASCII.LF & "12345" & ASCII.LF);
         declare
            Boundary : constant Run_Outcome :=
              Run_Rg (["-l", Prefix & "[0-9]+", Regex_Boundary_File], "");
            Split_Record : constant Run_Outcome :=
              Run_Rg (["-l", Prefix & "[0-9]+", Split_Record_File], "");
         begin
            AUnit.Assertions.Assert
              (Boundary.Status = Posix_Tools.Exit_Status.Success
               and then To_String (Boundary.Output) = Regex_Boundary_File & ASCII.LF,
               "an exact regex probe confirms a match across the raw chunk boundary");
            AUnit.Assertions.Assert
              (Split_Record.Status = Posix_Tools.Exit_Status.Operational_Failure
               and then To_String (Split_Record.Output) = "",
               "an exact regex probe never joins separate records");
         end;
      end;

      declare
         Filler : constant String
           (1 .. Natural (Posix_Tools.Commands.Rg.Input.Buffer_Length) - 2) := [others => 'x'];
      begin
         Test_Support.Write_File (Regex_Boundary_File, Filler & "12345" & ASCII.LF);
         Test_Support.Write_File (Split_Record_File, "12" & ASCII.LF & "345" & ASCII.LF);
         declare
            Boundary : constant Run_Outcome :=
              Run_Rg (["-l", "[0-9]{5,}", Regex_Boundary_File], "");
            Split_Record : constant Run_Outcome :=
              Run_Rg (["-l", "[0-9]{5,}", Split_Record_File], "");
         begin
            AUnit.Assertions.Assert
              (Boundary.Status = Posix_Tools.Exit_Status.Success
               and then To_String (Boundary.Output) = Regex_Boundary_File & ASCII.LF,
               "a terminal-run probe confirms a match across the raw chunk boundary");
            AUnit.Assertions.Assert
              (Split_Record.Status = Posix_Tools.Exit_Status.Operational_Failure
               and then To_String (Split_Record.Output) = "",
               "a terminal-run probe never joins separate records");
         end;
      end;

      declare
         Filler : constant String
           (1 .. Natural (Posix_Tools.Commands.Rg.Input.Buffer_Length) - 2) := [others => 'x'];
      begin
         Test_Support.Write_File
           (Raw_Count_File,
            Filler & "12345" & ASCII.LF
            & "x67890x" & ASCII.LF
            & "1234" & ASCII.LF
            & "abc54321");
         declare
            Counted : constant Run_Outcome := Run_Rg (["-c", "[0-9]{5,}", Raw_Count_File], "");
            Rendered : constant Run_Outcome := Run_Rg (["[0-9]{5,}", Raw_Count_File], "");
         begin
            AUnit.Assertions.Assert
              (Counted.Status = Posix_Tools.Exit_Status.Success
               and then To_String (Counted.Output) = "3" & ASCII.LF,
               "raw record counting preserves chunk-spanning and unterminated matches");
            AUnit.Assertions.Assert
              (Rendered.Status = Posix_Tools.Exit_Status.Success
               and then To_String (Rendered.Output)
                 = Filler & "12345" & ASCII.LF
                   & "x67890x" & ASCII.LF
                   & "abc54321" & ASCII.LF,
               "raw record output preserves chunk-spanning and unterminated matches");
         end;
         Test_Support.Delete_If_Exists (Raw_Count_File);
      end;

      Ada.Directories.Create_Path (Raw_Binary_Root);
      Test_Support.Write_File
        (Raw_Binary_File,
         "12345" & ASCII.NUL & "tail" & ASCII.LF & "67890" & ASCII.LF);
      declare
         Detected : constant Run_Outcome :=
           Run_Rg (["-c", "[0-9]{5,}", Raw_Binary_Root], "");
         Explicit : constant Run_Outcome :=
           Run_Rg (["-c", "[0-9]{5,}", Raw_Binary_File], "");
         Binary : constant Run_Outcome :=
           Run_Rg (["--binary", "-c", "[0-9]{5,}", Raw_Binary_File], "");
         Text : constant Run_Outcome :=
           Run_Rg (["--text", "-c", "[0-9]{5,}", Raw_Binary_File], "");
         Detected_Output : constant Run_Outcome :=
           Run_Rg (["[0-9]{5,}", Raw_Binary_Root], "");
         Explicit_Output : constant Run_Outcome :=
           Run_Rg (["[0-9]{5,}", Raw_Binary_File], "");
         Text_Output : constant Run_Outcome :=
           Run_Rg (["--text", "[0-9]{5,}", Raw_Binary_File], "");
      begin
         AUnit.Assertions.Assert
           (Detected.Status = Posix_Tools.Commands.Rg.No_Matches
            and then To_String (Detected.Output) = "",
            "raw record counting falls back to automatic binary suppression");
         AUnit.Assertions.Assert
           (Explicit.Status = Posix_Tools.Exit_Status.Success
            and then Binary.Status = Posix_Tools.Exit_Status.Success
            and then Text.Status = Posix_Tools.Exit_Status.Success
            and then To_String (Explicit.Output) = "2" & ASCII.LF
            and then To_String (Binary.Output) = "2" & ASCII.LF
            and then To_String (Text.Output) = "2" & ASCII.LF,
            "raw record counting preserves explicit-file, binary, and text searches");
         AUnit.Assertions.Assert
           (Detected_Output.Status = Posix_Tools.Commands.Rg.No_Matches
            and then To_String (Detected_Output.Output) = ""
            and then Explicit_Output.Status = Posix_Tools.Exit_Status.Success
            and then To_String (Explicit_Output.Output)
              = "binary file matches (found ""\0"" byte around offset 5)" & ASCII.LF
            and then Text_Output.Status = Posix_Tools.Exit_Status.Success
            and then To_String (Text_Output.Output)
              = "12345" & ASCII.NUL & "tail" & ASCII.LF & "67890" & ASCII.LF,
            "raw record output preserves automatic, explicit, and text binary policies");
      end;
      Test_Support.Delete_If_Exists (Raw_Binary_Root);

      declare
         use type Posix_Tools.Host_Adapters.Host.Host_Kind;
         Parallel_File : constant String := Root & "/parallel-nul.bin";
         Chunk_Length  : constant Ada.Streams.Stream_Element_Offset := 256 * 1024;
         Nul_Index     : constant Ada.Streams.Stream_Element_Offset := 12_345;
         First_Nul_Chunk  : constant Positive := 33;
         Second_Nul_Chunk : constant Positive := 97;
         Expected_Nul  : constant Natural :=
           Natural ((First_Nul_Chunk - 1) * Natural (Chunk_Length) + Natural (Nul_Index) - 1);
         File          : Ada.Streams.Stream_IO.File_Type;
         Chunk         : Ada.Streams.Stream_Element_Array (1 .. Chunk_Length) := [others => 16#78#];
         Callback_Count : Natural := 0;
         Nul_Offset    : Natural;
         Bytes_Read    : Natural;
         Status        : Posix_Tools.Commands.Rg.Input.Prefilter_Outcome;

         function Unexpected_Chunk
           (Data : Ada.Streams.Stream_Element_Array) return Boolean;

         function Unexpected_Chunk
           (Data : Ada.Streams.Stream_Element_Array) return Boolean
         is
            pragma Unreferenced (Data);
         begin
            Callback_Count := Callback_Count + 1;
            return False;
         end Unexpected_Chunk;
      begin
         Ada.Streams.Stream_IO.Create (File, Ada.Streams.Stream_IO.Out_File, Parallel_File);
         for Index in 1 .. 128 loop
            if Index = First_Nul_Chunk or else Index = Second_Nul_Chunk then
               Chunk (Nul_Index) := 0;
            end if;
            Ada.Streams.Stream_IO.Write (File, Chunk);
            if Index = First_Nul_Chunk or else Index = Second_Nul_Chunk then
               Chunk (Nul_Index) := 16#78#;
            end if;
         end loop;
         Ada.Streams.Stream_IO.Close (File);
         Posix_Tools.Commands.Rg.Input.Prefilter_Mapped_File
           (Parallel_File,
            Posix_Tools.Commands.Rg.Input.No_Encoding,
            Unexpected_Chunk'Unrestricted_Access,
            null,
            Nul_Offset,
            Bytes_Read,
            Status);
         AUnit.Assertions.Assert
           ((if Posix_Tools.Host_Adapters.Host.Current = Posix_Tools.Host_Adapters.Host.MacOS
             --  The runtime maps no file there: the caller reads it in order.
             then Status = Posix_Tools.Commands.Rg.Input.Prefilter_Not_Applicable and then Bytes_Read = 0
             else Status = Posix_Tools.Commands.Rg.Input.Prefilter_No_Candidate
               and then Nul_Offset = Expected_Nul
               and then Bytes_Read = 128 * Natural (Chunk_Length))
            and then Callback_Count = 0,
            "parallel mapped NUL classification preserves the earliest byte offset");
         Test_Support.Delete_If_Exists (Parallel_File);
      end;

      declare
         Filler : constant String
           (1 .. Natural (Posix_Tools.Commands.Rg.Input.Buffer_Length) - 3) := [others => 'x'];
      begin
         Test_Support.Write_File
           (Regex_Boundary_File, Filler & ASCII.LF & "  procedure Boundary" & ASCII.LF);
         Test_Support.Write_File
           (Split_Record_File, "xprocedure Not_Anchored" & ASCII.LF);
         declare
            Boundary : constant Run_Outcome :=
              Run_Rg (["-l", "^[[:space:]]*procedure", Regex_Boundary_File], "");
            Not_Anchored : constant Run_Outcome :=
              Run_Rg (["-l", "^[[:space:]]*procedure", Split_Record_File], "");
         begin
            AUnit.Assertions.Assert
              (Boundary.Status = Posix_Tools.Exit_Status.Success
               and then To_String (Boundary.Output) = Regex_Boundary_File & ASCII.LF,
               "an anchored raw proof preserves a match across a chunk boundary");
            AUnit.Assertions.Assert
              (Not_Anchored.Status = Posix_Tools.Exit_Status.Operational_Failure
               and then To_String (Not_Anchored.Output) = "",
               "an anchored raw proof rejects an interior literal");
         end;
      end;

      declare
         Context : Posix_Tools.Commands.Contexts.Context;
         Empty   : constant Posix_Tools.Host_Adapters.Vectored_Output.Output_Slice_Array (1 .. 0) := [];
         Invalid : constant Posix_Tools.Host_Adapters.Vectored_Output.Output_Slice_Array :=
           [1 => (Address => System.Null_Address, Length => 1)];
      begin
         Context.Initialize ("rg", Posix_Tools.Arguments.Empty);
         Posix_Tools.Commands.Contexts.Put_Slices (Context, Empty);
         AUnit.Assertions.Assert
           (not Context.Output_Failed,
            "empty vectored output is a successful no-op");
         Posix_Tools.Commands.Contexts.Put_Slices (Context, Invalid);
         AUnit.Assertions.Assert
           (Context.Output_Failed,
            "vectored output rejects a non-empty null slice");
      end;

      declare
         Context : Test_Contexts.Capturing_Context;
         Result  : Posix_Tools.Commands.Results.Result;
      begin
         Context.Initialize ("rg", ["hit"]);
         Test_Contexts.Set_Standard_Input (Context, "hit" & ASCII.LF);
         Test_Contexts.Set_Output_Failure_After (Context, 1);
         Posix_Tools.Commands.Rg.Run (Context, Result);
         AUnit.Assertions.Assert
           (Result.Status = Posix_Tools.Commands.Rg.Trouble
            and then Context.Output_Failed,
            "broken stdout cancels safely and reports status 2");
      end;

      declare
         Context : Test_Contexts.Capturing_Context;
         First   : aliased String := "vector ";
         Second  : aliased String := "output" & ASCII.LF;
         Slices  : constant Posix_Tools.Host_Adapters.Vectored_Output.Output_Slice_Array :=
           [(Address => First (First'First)'Address, Length => First'Length),
            (Address => Second (Second'First)'Address, Length => Second'Length)];
      begin
         Context.Initialize ("rg", Posix_Tools.Arguments.Empty);
         Posix_Tools.Commands.Contexts.Put_Slices (Context, Slices);
         AUnit.Assertions.Assert
           (Test_Contexts.Output (Context) = First & Second
            and then not Context.Output_Failed,
            "vectored context output preserves slice order and contents");
         Test_Contexts.Set_Output_Failure_After
           (Context, First'Length + Second'Length + First'Length + 2);
         Posix_Tools.Commands.Contexts.Put_Slices (Context, Slices);
         AUnit.Assertions.Assert
           (Context.Output_Failed,
            "vectored context output propagates partial output failure");
      end;

      declare
         Context : Test_Contexts.Capturing_Context;
         Result  : Posix_Tools.Commands.Results.Result;
      begin
         Context.Initialize ("rg", ["--files", "-uu", Root]);
         Test_Contexts.Set_Output_Failure_After (Context, 1);
         Posix_Tools.Commands.Rg.Run (Context, Result);
         AUnit.Assertions.Assert
           (Result.Status = Posix_Tools.Commands.Rg.Trouble
            and then Context.Output_Failed,
            "buffered file-list output propagates a broken stdout");
      end;

      declare
         Context : Test_Contexts.Capturing_Context;
         Result  : Posix_Tools.Commands.Results.Result;
      begin
         Context.Initialize ("rg", ["hit"]);
         Test_Contexts.Set_Standard_Input (Context, "hit" & ASCII.LF);
         Test_Contexts.Set_Standard_Input_Failure_After (Context, 1);
         Posix_Tools.Commands.Rg.Run (Context, Result);
         AUnit.Assertions.Assert
           (Result.Status = Posix_Tools.Commands.Rg.Trouble
            and then Test_Support.Contains (Test_Contexts.Error_Output (Context), "read failed"),
            "stream failure becomes a diagnostic instead of a crash");
      end;

      declare
         Context    : Test_Contexts.Capturing_Context;
         Files      : Posix_Tools.Commands.Rg.Traversal.File_Set;
         Discovery  : Posix_Tools.Commands.Rg.Traversal.Traversal_Outcome;
         Searched   : Posix_Tools.Commands.Rg.Traversal.Traversal_Outcome;
         Options    : Posix_Tools.Commands.Rg.Traversal.Traversal_Options := (others => <>);
         Patterns   : Posix_Tools.Commands.Rg.Patterns.Compiled_Pattern_Array (1 .. 1);
         Diagnostic : Posix_Tools.Commands.Rg.Patterns.Compile_Diagnostic;
      begin
         Context.Initialize ("rg", Posix_Tools.Arguments.Empty);
         Posix_Tools.Commands.Rg.Patterns.Compile
           ("hit", (others => <>), Patterns (1), Diagnostic);
         AUnit.Assertions.Assert
           (Diagnostic.Status = Posix_Tools.Commands.Rg.Patterns.Pattern_Ok,
            "vanishing-file fixture pattern compiles");
         Posix_Tools.Commands.Rg.Traversal.Collect_Tree
           (Context, Root, (others => <>), Files, Discovery);
         AUnit.Assertions.Assert
           (Posix_Tools.Commands.Rg.Traversal.File_Count (Files) = 5,
            "vanishing file is discovered before removal");
         Test_Support.Delete_If_Exists (Vanishing);
         Options.Threads := 4;
         Posix_Tools.Commands.Rg.Traversal.Search_Files
           (Context, Files, Patterns, Options, Searched);
         AUnit.Assertions.Assert
           (Searched.Input_Error
            and then Test_Support.Contains (Test_Contexts.Error_Output (Context), "cannot read"),
            "a file removed after discovery is diagnosed without crashing workers");
      end;

      declare
         Empty : constant Run_Outcome := Run_Rg (["hit", Empty_File], "");
         Chunk : constant String (1 .. 65_536) := [others => 'a'];
         Large : Unbounded_String;
      begin
         AUnit.Assertions.Assert
           (Empty.Status = Posix_Tools.Commands.Rg.No_Matches
            and then To_String (Empty.Output) = ""
            and then To_String (Empty.Errors) = "",
            "an empty file reports no matches without an error");
         for Index in 1 .. 65 loop
            pragma Unreferenced (Index);
            Append (Large, Chunk);
         end loop;
         Append (Large, ASCII.LF);
         declare
            Over_Limit : constant Run_Outcome := Run_Rg (["z"], To_String (Large));
         begin
            AUnit.Assertions.Assert
              (Over_Limit.Status = Posix_Tools.Commands.Rg.Trouble
               and then Test_Support.Contains (To_String (Over_Limit.Errors), "4 MiB search limit"),
               "an over-limit record has an explicit bounded-resource failure");
         end;
      end;

      Test_Support.Delete_If_Exists (Root);
   end Test_Faults;

   procedure Test_Fixed_String_Property (T : in out Fixture) is
      pragma Unreferenced (T);
      type Random_State is mod 2 ** 32;
      State : Random_State := 16#5EED_1234#;

      function Next_Character return Character is
      begin
         State := State * 1_664_525 + 1_013_904_223;
         return Character'Val (Character'Pos ('a') + Integer (State mod 4));
      end Next_Character;
   begin
      for Case_Number in 1 .. 128 loop
         declare
            Haystack : String (1 .. 32);
            Needle   : String (1 .. 3);
         begin
            for Ch of Haystack loop
               Ch := Next_Character;
            end loop;
            for Ch of Needle loop
               Ch := Next_Character;
            end loop;
            declare
               Expected : constant Boolean := Test_Support.Contains (Haystack, Needle);
               Actual   : constant Run_Outcome := Run_Rg (["-F", Needle], Haystack & ASCII.LF);
            begin
               AUnit.Assertions.Assert
                 ((Actual.Status = Posix_Tools.Exit_Status.Success) = Expected,
                  "fixed-string property status case" & Positive'Image (Case_Number));
               AUnit.Assertions.Assert
                 (To_String (Actual.Output) = (if Expected then Haystack & ASCII.LF else ""),
                  "fixed-string property output case" & Positive'Image (Case_Number));
            end;
         end;
      end loop;

      declare
         Class_Suffix : constant Run_Outcome :=
           Run_Rg (["[Pp]rocedure"], "procedure" & ASCII.LF & "Procedure" & ASCII.LF);
      begin
         AUnit.Assertions.Assert
           (Class_Suffix.Status = Posix_Tools.Exit_Status.Success
            and then To_String (Class_Suffix.Output)
              = "procedure" & ASCII.LF & "Procedure" & ASCII.LF,
            "a required literal after a character class does not move the regex start");
      end;

      declare
         Pattern    : Posix_Tools.Commands.Rg.Patterns.Compiled_Pattern;
         Diagnostic : Posix_Tools.Commands.Rg.Patterns.Compile_Diagnostic;
      begin
         Posix_Tools.Commands.Rg.Patterns.Compile
           ("(procedure|function) [A-Z]", (others => <>), Pattern, Diagnostic);
         AUnit.Assertions.Assert
           (Diagnostic.Status = Posix_Tools.Commands.Rg.Patterns.Pattern_Ok
            and then Posix_Tools.Commands.Rg.Patterns.Required_Literal_Length (Pattern) > 0
            and then Posix_Tools.Commands.Rg.Patterns.Find_First
              (Pattern, "procedure Example").Status = Regexp.Match_Ok
            and then Posix_Tools.Commands.Rg.Patterns.Find_First
              (Pattern, "function Example").Status = Regexp.Match_Ok
            and then Posix_Tools.Commands.Rg.Patterns.Find_First
              (Pattern, "package Example").Status = Regexp.No_Match,
            "mandatory literal alternatives provide a sound regex prefilter");

         Posix_Tools.Commands.Rg.Patterns.Compile
           ("(procedure|function)? [A-Z]", (others => <>), Pattern, Diagnostic);
         AUnit.Assertions.Assert
           (Diagnostic.Status = Posix_Tools.Commands.Rg.Patterns.Pattern_Ok
            and then Posix_Tools.Commands.Rg.Patterns.Required_Literal_Length (Pattern) = 0
            and then Posix_Tools.Commands.Rg.Patterns.Find_First
              (Pattern, " Example").Status = Regexp.Match_Ok,
            "an optional alternative group is never used as a required prefilter");

         Posix_Tools.Commands.Rg.Patterns.Compile
           ("TODO|FIXME", (others => <>), Pattern, Diagnostic);
         AUnit.Assertions.Assert
           (Diagnostic.Status = Posix_Tools.Commands.Rg.Patterns.Pattern_Ok
            and then Posix_Tools.Commands.Rg.Patterns.Required_Literal_Length (Pattern) = 5
            and then Posix_Tools.Commands.Rg.Patterns.Required_Literal_Occurs (Pattern, "a TODO remains")
            and then Posix_Tools.Commands.Rg.Patterns.Required_Literal_Occurs (Pattern, "a FIXME remains")
            and then not Posix_Tools.Commands.Rg.Patterns.Required_Literal_Occurs (Pattern, "all done"),
            "top-level literal alternatives provide a sound prefilter set");
      end;

      declare
         Dense_Candidates : constant String (1 .. 96) := [others => 'Z'];

         procedure Check_SIMD_Literal (Needle : String; Suffix : String) is
            Input  : constant String := Dense_Candidates & Suffix & ASCII.LF;
            Actual : constant Run_Outcome := Run_Rg (["-F", Needle], Input);
         begin
            AUnit.Assertions.Assert
              (Actual.Status = Posix_Tools.Exit_Status.Success
               and then To_String (Actual.Output) = Input,
               "SIMD candidate scan finds a literal with " & Needle);
         end Check_SIMD_Literal;
      begin
         Check_SIMD_Literal ("Zaaaaaaaa", "Zaaaaaaaa");
         Check_SIMD_Literal ("aaaaZaaaa", "aaaaZaaaa");
         Check_SIMD_Literal ("aaaaaaaaZ", "aaaaaaaaZ");

         declare
            Missing : constant Run_Outcome :=
              Run_Rg (["-F", "aaaaZaaaa"], Dense_Candidates & ASCII.LF);
         begin
            AUnit.Assertions.Assert
              (Missing.Status = Posix_Tools.Commands.Rg.No_Matches
               and then To_String (Missing.Output) = "",
               "SIMD candidate scan rejects dense false anchors");
         end;
      end;
   end Test_Fixed_String_Property;
end Rg_Robustness_Tests;
