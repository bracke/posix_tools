with Ada.Directories;
with Ada.Strings.Unbounded;
with AUnit.Assertions;
with Posix_Tools.Arguments;
with Posix_Tools.Commands.Results;
with Posix_Tools.Commands.Rg;
with Posix_Tools.Commands.Rg.Options;
with Posix_Tools.Exit_Status;
with Regexp;
with Zlib;
with Test_Contexts;
with Test_Support;

package body Rg_Compatibility_Tests is
   use Ada.Strings.Unbounded;
   use type Posix_Tools.Commands.Rg.Options.Parse_Outcome;
   use type Posix_Tools.Exit_Status.Code;
   use type Regexp.Character_Mode_Type;
   use type Zlib.Status_Code;

   package Options renames Posix_Tools.Commands.Rg.Options;

   type Run_Outcome is record
      Output : Unbounded_String;
      Errors : Unbounded_String;
      Status : Posix_Tools.Exit_Status.Code := Posix_Tools.Exit_Status.Success;
   end record;

   function Run_Rg
     (Args  : Posix_Tools.Arguments.Vector;
      Input : String := "") return Run_Outcome
   is
      Context : Test_Contexts.Capturing_Context;
      Result  : Posix_Tools.Commands.Results.Result;
   begin
      Context.Initialize ("rg", Args);
      Test_Contexts.Set_Physical_Current_Directory (Context, Ada.Directories.Current_Directory);
      Test_Contexts.Set_Standard_Input (Context, Input);
      Posix_Tools.Commands.Rg.Run (Context, Result);
      return
        (Output => To_Unbounded_String (Test_Contexts.Output (Context)),
         Errors => To_Unbounded_String (Test_Contexts.Error_Output (Context)),
         Status => Result.Status);
   end Run_Rg;

   procedure Test_Extended_Options (T : in out Fixture) is
      pragma Unreferenced (T);
      LF          : constant Character := ASCII.LF;
      CR          : constant Character := ASCII.CR;
      Root        : constant String := Test_Support.Work_Path ("rg-compatibility");
      Ada_File    : constant String := Root & "/main.adb";
      Text_File   : constant String := Root & "/notes.txt";
      Generic_File : constant String := Root & "/generic.txt";
      Rg_Ignored  : constant String := Root & "/rg.txt";
      Explicit_Dir : constant String := Root & "/explicit";
      Explicit_File : constant String := Explicit_Dir & "/visible.txt";
      Config_Path : constant String := Test_Support.Work_Path ("rg-config");
      Compressed_File : constant String := Root & "/notes.txt.gz";
      LZ4_File : constant String := Root & "/notes.txt.lz4";
      LZMA_File : constant String := Root & "/notes.txt.lzma";
   begin
      declare
         Context : Test_Contexts.Capturing_Context;
         Config  : Options.Invocation;
         Outcome : Options.Parse_Outcome;
      begin
         Context.Initialize
           ("rg",
            ["--byte-offset", "--trim", "--include-zero", "--passthru", "--crlf",
             "--no-unicode", "--field-match-separator=|", "--field-context-separator=~",
             "--path-separator=\", "x"]);
         Options.Parse (Context, Config, Outcome);
         AUnit.Assertions.Assert
           (Outcome = Options.Search_Ready
            and then Options.Byte_Offsets (Config)
            and then Options.Trim_Output (Config)
            and then Options.Include_Zero_Counts (Config)
            and then Options.Pass_Through (Config)
            and then Options.CRLF (Config)
            and then Options.Character_Mode (Config) = Regexp.ASCII_Mode
            and then Options.Match_Field_Separator (Config) = "|"
            and then Options.Context_Field_Separator (Config) = "~"
            and then Options.Path_Separator (Config) = '\',
            "extended matching and rendering controls retain exact values");

         Context.Initialize ("rg", ["--iglob", "*.ADB", "x"]);
         Options.Parse (Context, Config, Outcome);
         AUnit.Assertions.Assert
           (Outcome = Options.Search_Ready
            and then Options.Glob (Config, 1) = "*.ADB"
            and then Options.Glob_Case_Insensitive (Config, 1),
            "--iglob retains case-insensitive glob semantics");

         Context.Initialize ("rg", ["--pcre2", "x"]);
         Options.Parse (Context, Config, Outcome);
         AUnit.Assertions.Assert
           (Outcome = Options.Parse_Error
            and then Test_Support.Contains (Options.Diagnostic (Config), "not available"),
            "unavailable PCRE2 semantics are rejected explicitly");

         Context.Initialize
           ("rg", ["--pre=/bin/cat", "--pre-glob=*.adb", "x"]);
         Options.Parse (Context, Config, Outcome);
         AUnit.Assertions.Assert
           (Outcome = Options.Search_Ready
            and then Options.Has_Preprocessor (Config)
            and then Options.Preprocessor (Config) = "/bin/cat"
            and then Options.Pre_Glob_Count (Config) = 1
            and then Options.Pre_Glob (Config, 1) = "*.adb",
            "preprocessor commands and ordered pre-globs retain exact values");

         Context.Initialize
           ("rg", ["--hyperlink-format=grep+", "--hostname-bin=/bin/hostname", "x"]);
         Options.Parse (Context, Config, Outcome);
         AUnit.Assertions.Assert
           (Outcome = Options.Search_Ready
            and then Options.Hyperlink_Format (Config) = "grep+://{path}:{line}"
            and then Options.Hostname_Command (Config) = "/bin/hostname",
            "hyperlink aliases and hostname commands are normalized");

         Context.Initialize ("rg", ["--no-require-git", "x"]);
         Options.Parse (Context, Config, Outcome);
         AUnit.Assertions.Assert
           (Outcome = Options.Search_Ready
            and then not Options.Require_Git (Config)
            and then Options.DFA_Size_Limit (Config) = 10 * 1024 * 1024
            and then Options.Regex_Size_Limit (Config) = 10 * 1024 * 1024,
            "repository detection and ripgrep-compatible regex budget defaults are retained");

         Context.Initialize
           ("rg", ["--dfa-size-limit=64K", "--regex-size-limit", "32k",
                   "--no-ignore-exclude", "x"]);
         Options.Parse (Context, Config, Outcome);
         AUnit.Assertions.Assert
           (Outcome = Options.Search_Ready
            and then Options.DFA_Size_Limit (Config) = 64 * 1024
            and then Options.Regex_Size_Limit (Config) = 32 * 1024
            and then not Options.Use_Repository_Exclude (Config),
            "native regex budgets and repository-exclude controls retain exact values");
      end;

      declare
         Extended : constant Run_Outcome :=
           Run_Rg
             (["--passthru", "--byte-offset", "--column", "--trim", "--color", "never", "hit"],
              " no" & LF & "  hit" & LF & " after" & LF);
         CRLF_Match : constant Run_Outcome := Run_Rg (["--crlf", "hit$"], "hit" & CR & LF);
         CRLF_Multiline : constant Run_Outcome :=
           Run_Rg (["--crlf", "--multiline", "hit$"], "hit" & CR & LF & "next" & CR & LF);
         Zero_Count : constant Run_Outcome := Run_Rg (["--include-zero", "-c", "missing"], "text" & LF);
         Omitted : constant Run_Outcome :=
           Run_Rg (["--max-columns", "10", "needle"], "a long needle line" & LF);
         Unlimited : constant Run_Outcome :=
           Run_Rg (["--max-columns", "2", "--max-columns", "0", "needle"], "a long needle line" & LF);
         Unlimited_Preview : constant Run_Outcome :=
           Run_Rg (["-U", "--max-columns=0", "--max-columns-preview", "needle|x\ny"], "a long needle line" & LF);
         Preview : constant Run_Outcome :=
           Run_Rg
             (["--max-columns=10", "--max-columns-preview", "needle"],
              "a long needle line" & LF);
         Stopped : constant Run_Outcome :=
           Run_Rg (["--stop-on-nonmatch", "needle"], "needle" & LF & "no" & LF & "needle" & LF);
         Regex_Limited : constant Run_Outcome :=
           Run_Rg (["--regex-size-limit=1", "hit"], "hit" & LF);
         DFA_Limited : constant Run_Outcome :=
           Run_Rg (["--dfa-size-limit=1", "hit"], "hit" & LF);
      begin
         AUnit.Assertions.Assert
           (To_String (Extended.Output) = "1-0-no" & LF & "2:3:4:hit" & LF & "3-10-after" & LF,
            "passthrough, offsets, columns, trimming, and field roles compose");
         AUnit.Assertions.Assert
           (To_String (CRLF_Match.Output) = "hit" & CR & LF,
            "--crlf matches anchors before CRLF while preserving input bytes");
         AUnit.Assertions.Assert
           (To_String (CRLF_Multiline.Output) = "hit" & CR & LF,
            "--crlf composes with multiline anchors and preserves CRLF bytes");
         AUnit.Assertions.Assert
           (Zero_Count.Status = Posix_Tools.Commands.Rg.No_Matches
            and then To_String (Zero_Count.Output) = "0" & LF,
            "--include-zero preserves no-match status");
         AUnit.Assertions.Assert
           (To_String (Omitted.Output) = "[Omitted long matching line]" & LF
            and then To_String (Preview.Output) =
              "a long nee [... omitted end of long line]" & LF,
            "maximum-column rendering matches ripgrep");
         AUnit.Assertions.Assert
           (To_String (Unlimited.Output) = "a long needle line" & LF
            and then Unlimited_Preview.Output = Unlimited.Output,
            "zero maximum columns disables omission and previews in both search strategies");
         AUnit.Assertions.Assert
           (To_String (Stopped.Output) = "needle" & LF,
            "--stop-on-nonmatch stops after the first subsequent nonmatch");
         AUnit.Assertions.Assert
           (Regex_Limited.Status = Posix_Tools.Commands.Rg.Trouble
            and then Test_Support.Contains
              (To_String (Regex_Limited.Errors), "exceeds --regex-size-limit"),
            "--regex-size-limit rejects an oversized compiled expression");
         AUnit.Assertions.Assert
           (DFA_Limited.Status = Posix_Tools.Commands.Rg.Trouble
            and then Test_Support.Contains
              (To_String (DFA_Limited.Errors), "exceeds --dfa-size-limit"),
            "--dfa-size-limit rejects oversized native matcher workspace");
      end;

      Test_Support.Delete_If_Exists (Root);
      Ada.Directories.Create_Path (Root);
      Ada.Directories.Create_Path (Explicit_Dir);
      Test_Support.Write_File (Ada_File, "needle ada" & LF);
      Test_Support.Write_File (Text_File, "needle text" & LF);
      Test_Support.Write_File (Generic_File, "needle generic" & LF);
      Test_Support.Write_File (Rg_Ignored, "needle rg" & LF);
      Test_Support.Write_File (Explicit_File, "needle explicit" & LF);
      Test_Support.Write_File (Root & "/.ignore", "generic.txt" & LF);
      Test_Support.Write_File (Root & "/.rgignore", "rg.txt" & LF);
      Test_Support.Write_File (Root & "/custom.ignore", "visible.txt" & LF);
      --  A folder git takes for a repository has these two; without them its
      --  exclude rules are nobody's.
      Ada.Directories.Create_Path (Root & "/.git/objects");
      Ada.Directories.Create_Path (Root & "/.git/refs/heads");
      Ada.Directories.Create_Path (Root & "/.git/info");
      Test_Support.Write_File (Root & "/.git/HEAD", "ref: refs/heads/main" & LF);
      Test_Support.Write_File (Root & "/.git/info/exclude", "notes.txt" & LF);
      declare
         Status : Zlib.Status_Code;
      begin
         Zlib.GZip_File_Streaming (Text_File, Compressed_File, Status => Status);
         AUnit.Assertions.Assert (Status = Zlib.Ok, "gzip compatibility fixture is created");
      end;
      Test_Support.Write_File
        (LZ4_File,
         Character'Val (16#04#) & Character'Val (16#22#)
         & Character'Val (16#4D#) & Character'Val (16#18#)
         & Character'Val (16#60#) & Character'Val (16#40#)
         & Character'Val (16#82#) & Character'Val (16#0C#)
         & Character'Val (16#00#) & Character'Val (16#00#)
         & Character'Val (16#80#) & "needle text" & LF
         & Character'Val (16#00#) & Character'Val (16#00#)
         & Character'Val (16#00#) & Character'Val (16#00#));
      Test_Support.Write_File
        (LZMA_File,
         Character'Val (16#5D#) & Character'Val (16#00#)
         & Character'Val (16#00#) & Character'Val (16#80#)
         & Character'Val (16#00#) & [1 .. 8 => Character'Val (16#FF#)]
         & Character'Val (16#00#) & Character'Val (16#37#)
         & Character'Val (16#19#) & Character'Val (16#6C#)
         & Character'Val (16#C8#) & Character'Val (16#6E#)
         & Character'Val (16#D7#) & Character'Val (16#38#)
         & Character'Val (16#EF#) & Character'Val (16#63#)
         & Character'Val (16#03#) & Character'Val (16#2B#)
         & Character'Val (16#4C#) & Character'Val (16#06#)
         & Character'Val (16#27#) & Character'Val (16#C6#)
         & Character'Val (16#C7#) & Character'Val (16#FF#)
         & Character'Val (16#FD#) & Character'Val (16#F0#)
         & Character'Val (16#50#) & Character'Val (16#00#));
      declare
         Iglob : constant Run_Outcome := Run_Rg (["--files", "--iglob", "*.ADB", Root]);
         Custom_Type : constant Run_Outcome :=
           Run_Rg
             (["--files", "--no-ignore-exclude", "--type-add", "mine:*.txt", "-t", "mine", Root]);
         Replaced_Type : constant Run_Outcome :=
           Run_Rg
             (["--files", "--no-ignore-exclude", "--type-clear", "ada",
               "--type-add", "ada:*.txt", "-tada", Root]);
         No_Dot : constant Run_Outcome := Run_Rg (["--no-ignore-dot", "needle", Root]);
         Explicit_Ignore : constant Run_Outcome :=
           Run_Rg (["--ignore-file", Root & "/custom.ignore", "needle", Explicit_Dir]);
         Repository_Excluded : constant Run_Outcome := Run_Rg (["needle", Root]);
         No_Repository_Exclude : constant Run_Outcome :=
           Run_Rg (["--no-ignore-exclude", "needle", Root]);
         Compressed : constant Run_Outcome :=
           Run_Rg (["--search-zip", "needle", Compressed_File]);
         LZ4_Compressed : constant Run_Outcome :=
           Run_Rg (["--search-zip", "needle", LZ4_File]);
         LZMA_Compressed : constant Run_Outcome :=
           Run_Rg (["--search-zip", "needle", LZMA_File]);
         Generated : constant Run_Outcome := Run_Rg (["--generate=complete-bash"]);
         Hyperlink : constant Run_Outcome :=
           Run_Rg
             (["--color=always", "--colors=path:none", "--colors=match:none",
               "--hyperlink-format=file", "-H", "needle", Text_File]);
      begin
         AUnit.Assertions.Assert
           (To_String (Iglob.Output) = Ada_File & LF,
            "--iglob performs case-insensitive selection");
         AUnit.Assertions.Assert
           (Test_Support.Contains (To_String (Custom_Type.Output), Text_File & LF)
            and then Test_Support.Contains (To_String (Replaced_Type.Output), Text_File & LF),
            "runtime type additions and replacements affect traversal");
         AUnit.Assertions.Assert
           (Test_Support.Contains (To_String (No_Dot.Output), Generic_File & ":needle generic" & LF)
            and then Test_Support.Contains (To_String (No_Dot.Output), Rg_Ignored & ":needle rg" & LF),
            "--no-ignore-dot disables .ignore and .rgignore");
         AUnit.Assertions.Assert
           (Explicit_Ignore.Status = Posix_Tools.Commands.Rg.No_Matches
            and then To_String (Explicit_Ignore.Output) = "",
            "--ignore-file adds an explicit Version.Ignore source");
         AUnit.Assertions.Assert
           (not Test_Support.Contains
              (To_String (Repository_Excluded.Output), Text_File & ":needle text" & LF)
            and then Test_Support.Contains
              (To_String (No_Repository_Exclude.Output), Text_File & ":needle text" & LF),
            "--no-ignore-exclude disables only repository info/exclude rules");
         AUnit.Assertions.Assert
           (Compressed.Status = Posix_Tools.Exit_Status.Success
            and then To_String (Compressed.Output) = "needle text" & LF,
            "--search-zip searches gzip payloads through the native compression library");
         AUnit.Assertions.Assert
           (LZ4_Compressed.Status = Posix_Tools.Exit_Status.Success
            and then To_String (LZ4_Compressed.Output) = "needle text" & LF,
            "--search-zip searches LZ4 payloads through the native compression library");
         AUnit.Assertions.Assert
           (LZMA_Compressed.Status = Posix_Tools.Exit_Status.Success
            and then To_String (LZMA_Compressed.Output) = "needle text" & LF,
            "--search-zip searches LZMA-alone payloads through the native compression library");
         AUnit.Assertions.Assert
           (Test_Support.Contains (To_String (Generated.Output), "complete -F _rg rg"),
            "--generate emits the requested completion target");
         AUnit.Assertions.Assert
           (Test_Support.Contains
              (To_String (Hyperlink.Output), Character'Val (16#1B#) & "]8;;file://"),
            "OSC-8 links are emitted when ANSI output is explicitly enabled");
      end;

      Test_Support.Write_File
        (Config_Path, "# native rg configuration" & LF & "--ignore-case" & LF & "--line-number" & LF);
      declare
         Context : Test_Contexts.Capturing_Context;
         Result  : Posix_Tools.Commands.Results.Result;
      begin
         Context.Initialize ("rg", ["hit"]);
         Test_Contexts.Set_Environment_Value (Context, "RIPGREP_CONFIG_PATH", Config_Path);
         Test_Contexts.Set_Standard_Input (Context, "HIT" & LF);
         Posix_Tools.Commands.Rg.Run (Context, Result);
         AUnit.Assertions.Assert
           (Result.Status = Posix_Tools.Exit_Status.Success
            and then Test_Contexts.Output (Context) = "1:HIT" & LF,
            "RIPGREP_CONFIG_PATH arguments precede command-line arguments");

         Context.Initialize ("rg", ["--no-config", "hit"]);
         Test_Contexts.Set_Environment_Value (Context, "RIPGREP_CONFIG_PATH", Config_Path);
         Test_Contexts.Set_Standard_Input (Context, "HIT" & LF);
         Posix_Tools.Commands.Rg.Run (Context, Result);
         AUnit.Assertions.Assert
           (Result.Status = Posix_Tools.Commands.Rg.No_Matches,
            "--no-config bypasses RIPGREP_CONFIG_PATH");
      end;
      Test_Support.Delete_If_Exists (Config_Path);
      Test_Support.Delete_If_Exists (Root);
   end Test_Extended_Options;
end Rg_Compatibility_Tests;
