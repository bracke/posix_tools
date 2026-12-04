with Ada.Directories;
with Ada.Environment_Variables;
with Ada.Text_IO;
with Ada.Strings.Unbounded;
with AUnit.Assertions;
with Posix_Tools.Arguments;
with Posix_Tools.Commands.Results;
with Posix_Tools.Commands.Rg;
with Posix_Tools.Commands.Helpers;
with Posix_Tools.Exit_Status;
with Project_Tools.Processes;
with Test_Contexts;
with Test_Support;
with Tooling_Support;

package body Rg_Differential_Tests is
   use Ada.Strings.Unbounded;
   use type Posix_Tools.Exit_Status.Code;

   type Run_Outcome is record
      Output : Unbounded_String;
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
      Test_Contexts.Set_Physical_Current_Directory (Context, Ada.Directories.Current_Directory);
      Test_Contexts.Set_Standard_Input (Context, Input);
      Posix_Tools.Commands.Rg.Run (Context, Result);
      return
        (Output => To_Unbounded_String (Test_Contexts.Output (Context)),
         Status => Result.Status);
   end Run_Rg;

   function Is_Reference_Version (Text : String) return Boolean is
      Expected : constant String := "ripgrep 15.2.0";
      Last     : Natural := Text'Last;
   begin
      for Index in Text'Range loop
         if Text (Index) in ASCII.CR | ASCII.LF then
            Last := Index - 1;
            exit;
         end if;
      end loop;
      declare
         Line : constant String := Text (Text'First .. Last);
      begin
         return Line = Expected
           or else
             (Line'Length > Expected'Length + 3
              and then Line (Line'First .. Line'First + Expected'Length + 1) = Expected & " ("
              and then Line (Line'Last) = ')');
      end;
   end Is_Reference_Version;

   procedure Test_Reference_Identity (T : in out Fixture) is
      pragma Unreferenced (T);
      Native : constant Run_Outcome := Run_Rg (["--version"], "");
   begin
      AUnit.Assertions.Assert
        (Is_Reference_Version ("ripgrep 15.2.0 (rev e89fff89ac)" & ASCII.LF & "features:+pcre2")
         and then Is_Reference_Version ("ripgrep 15.2.0" & ASCII.CR & ASCII.LF)
         and then not Is_Reference_Version ("")
         and then not Is_Reference_Version ("ripgrep 15.2.01")
         and then not Is_Reference_Version ("ripgrep 15.1.0")
         and then not Is_Reference_Version ("other" & ASCII.LF & "ripgrep 15.2.0")
         and then not Is_Reference_Version (To_String (Native.Output)),
         "reference identity checks the first version line and rejects this implementation");
   end Test_Reference_Identity;

   procedure Check_Capped_Selections
     (Check : not null access procedure
        (Name : String;
         Native_Args : Posix_Tools.Arguments.Vector;
         Reference_Args : Project_Tools.Processes.Argument_Vectors.Vector;
         Input : String))
   is
      package Processes renames Project_Tools.Processes;
      type Argument_Sets is array (Positive range <>) of Posix_Tools.Arguments.Vector;
      Cases : constant Argument_Sets :=
        [Posix_Tools.Arguments.Vector'(["-n"]),
         Posix_Tools.Arguments.Vector'(["-n", "-o"]),
         Posix_Tools.Arguments.Vector'(["-n", "-v"]),
         Posix_Tools.Arguments.Vector'(["--count-matches"]),
         Posix_Tools.Arguments.Vector'(["-n", "-B1"]),
         Posix_Tools.Arguments.Vector'(["-n", "-A1"]),
         Posix_Tools.Arguments.Vector'(["-n", "-C1"])];
   begin
      for Pattern of Posix_Tools.Arguments.Vector'(["hit|\nfoo", "hit|x\nfoo"]) loop
         for Flags of Cases loop
            declare
               Native : Posix_Tools.Arguments.Vector := ["-U", "-m1"];
               Other : Processes.Argument_Vectors.Vector;
            begin
               for Arg of Flags loop
                  Native.Append (Arg);
               end loop;
               Native.Append (Pattern);
               for Arg of Native loop
                  Other.Append (Processes.Argument (Arg));
               end loop;
               Check ("capped selection extent " & Pattern, Native, Other,
                      "miss" & ASCII.LF & "hit x" & ASCII.LF & "foo" & ASCII.LF & "tail" & ASCII.LF);
            end;
         end loop;
      end loop;
   end Check_Capped_Selections;

   procedure Check_Count_Policy
     (Check : not null access procedure
        (Name : String;
         Native_Args : Posix_Tools.Arguments.Vector;
         Reference_Args : Project_Tools.Processes.Argument_Vectors.Vector;
         Input : String))
   is
      package Processes renames Project_Tools.Processes;
      type Argument_Sets is array (Positive range <>) of Posix_Tools.Arguments.Vector;
      Cases : constant Argument_Sets :=
        [Posix_Tools.Arguments.Vector'(["-c"]),
         Posix_Tools.Arguments.Vector'(["-c", "-m1"]),
         Posix_Tools.Arguments.Vector'(["--count-matches"]),
         Posix_Tools.Arguments.Vector'(["-c", "-v"]),
         Posix_Tools.Arguments.Vector'(["-c", "-v", "-m1"]),
         Posix_Tools.Arguments.Vector'(["-c", "-o"]),
         Posix_Tools.Arguments.Vector'(["--count-matches", "-c"]),
         Posix_Tools.Arguments.Vector'(["-c", "--count-matches"])];
   begin
      for Null_Data in Boolean loop
         declare
            Delimiter : constant Character := (if Null_Data then ASCII.NUL else ASCII.LF);
         begin
            for Pattern of Posix_Tools.Arguments.Vector'(["hit", "hit|x\ny", "(?s:hit.)", "hit$|hit"]) loop
               for Flags of Cases loop
                  declare
                     Native : Posix_Tools.Arguments.Vector := ["-U"];
                     Other : Processes.Argument_Vectors.Vector;
                  begin
                     if Null_Data then
                        Native.Append ("--null-data");
                     end if;
                     for Arg of Flags loop
                        Native.Append (Arg);
                     end loop;
                     Native.Append (Pattern);
                     for Arg of Native loop
                        Other.Append (Processes.Argument (Arg));
                     end loop;
                     Check ("multiline count policy " & Pattern, Native, Other,
                            "hit hit" & Delimiter & "miss" & Delimiter & "hit" & Delimiter);
                  end;
               end loop;
            end loop;
         end;
      end loop;
   end Check_Count_Policy;

   procedure Check_Inverted_Existence
     (Check : not null access procedure
        (Name : String;
         Native_Args : Posix_Tools.Arguments.Vector;
         Reference_Args : Project_Tools.Processes.Argument_Vectors.Vector;
         Input : String))
   is
      package Processes renames Project_Tools.Processes;

      procedure Compare
        (Flags : Posix_Tools.Arguments.Vector; Input : String; Inverted : Boolean := True) is
         Native : Posix_Tools.Arguments.Vector := ["-U", "-v"];
         Other : Processes.Argument_Vectors.Vector;
      begin
         for Flag of Posix_Tools.Arguments.Vector'(["-q", "-l", "--files-without-match"]) loop
            Native := ["-U", Flag];
            if Inverted then
               Native.Append ("-v");
            end if;
            Other.Clear;
            for Arg of Flags loop
               Native.Append (Arg);
            end loop;
            for Arg of Native loop
               Other.Append (Processes.Argument (Arg));
            end loop;
            Check ((if Inverted then "inverted " else "") & "multiline existence " & Flag, Native, Other, Input);
         end loop;
      end Compare;
   begin
      declare
         Tail : constant String := "bad" & String'(1 .. 200_000 => 'z') & ASCII.LF;
      begin
         Compare (["hit|bad(?s:.*x)"], "miss" & ASCII.LF & "hit" & ASCII.LF & Tail);
         Compare (["hit|bad(?s:.*x)"], "hit" & ASCII.LF & "miss" & ASCII.LF & "hit" & ASCII.LF & Tail);
         Compare (["a\nb|hit|bad(?s:.*x)"],
                  "a" & ASCII.LF & "b" & ASCII.LF & "miss" & ASCII.LF & "hit" & ASCII.LF & Tail);
         Compare (["-e", "hit", "-e", "bad(?s:.*x)"], "miss" & ASCII.LF & "hit" & ASCII.LF & Tail);
         Compare (["-e", "bad(?s:.*x)", "-e", "hit"], "miss" & ASCII.LF & "hit" & ASCII.LF & Tail);
      end;
      Compare (["-e", "b(?s:.*)", "-e", "a\n"], "a" & ASCII.LF & "b" & ASCII.LF);
      Compare (["-e", "hit", "-e", "hit(?s:.*x)"],
               "hit" & String'(1 .. 200_000 => 'z') & ASCII.LF & "miss" & ASCII.LF);
      for Inverted in Boolean loop
         Compare (["-e", "^", "-e", "hit.*x"],
                  "hit" & String'(1 .. 200_000 => 'z') & ASCII.LF & "miss" & ASCII.LF, Inverted);
      end loop;
      for Pattern of Posix_Tools.Arguments.Vector'
        (["hit|(?-m:$)", "(?s:.*)", "hit\n|(?-m:$)", "a\nb", "x\ny"])
      loop
         for Input of Posix_Tools.Arguments.Vector'
           (["", "hit", "hit" & ASCII.LF, "hit" & ASCII.LF & "miss", "hit" & ASCII.LF & "miss" & ASCII.LF,
             "a" & ASCII.LF & "b" & ASCII.LF])
         loop
            Compare ([Pattern], Input);
         end loop;
      end loop;
   end Check_Inverted_Existence;

   procedure Check_Multiline_Blocks
     (Check : not null access procedure
        (Name : String;
         Native_Args : Posix_Tools.Arguments.Vector;
         Reference_Args : Project_Tools.Processes.Argument_Vectors.Vector;
         Input : String))
   is
      package Processes renames Project_Tools.Processes;

      procedure Compare (Flags : Posix_Tools.Arguments.Vector; Input : String) is
         Native : Posix_Tools.Arguments.Vector := ["-U"];
         Other : Processes.Argument_Vectors.Vector;
      begin
         for Arg of Flags loop
            Native.Append (Arg);
         end loop;
         for Arg of Native loop
            Other.Append (Processes.Argument (Arg));
         end loop;
         Check ("multiline block boundaries " & Flags.Last_Element, Native, Other, Input);
      end Compare;
   begin
      for Pattern of Posix_Tools.Arguments.Vector'(["a|\nb", "a|\nb|b\nc", "(?-m:^)"]) loop
         for Input of Posix_Tools.Arguments.Vector'
           (["a" & ASCII.LF & "b" & ASCII.LF & "a" & ASCII.LF,
             "ab" & ASCII.LF & "a" & ASCII.LF & "b" & ASCII.LF,
             "a" & ASCII.LF & "b" & ASCII.LF & "c" & ASCII.LF & "d"])
         loop
            Compare (["-v", "-n", Pattern], Input);
            Compare (["-v", "-n", "-m1", Pattern], Input);
            Compare (["-v", "-n", "-C1", Pattern], Input);
            Compare (["-v", "-q", Pattern], Input);
            Compare (["-v", "-l", Pattern], Input);
            Compare (["-v", "--files-without-match", Pattern], Input);
         end loop;
      end loop;
      Compare (["-v", "-n", "-e", "a", "-e", "\nb"], "a" & ASCII.LF & "b" & ASCII.LF & "a" & ASCII.LF);
      for Mode of Posix_Tools.Arguments.Vector'(["-c", "--count-matches"]) loop
         for Pattern of Posix_Tools.Arguments.Vector'(["^|$", "a|$", "a*|x\ny", "$", "a|(?-m:$)"]) loop
            for Input of Posix_Tools.Arguments.Vector'
              (["a", "b" & ASCII.LF & "a" & ASCII.LF & "b", "a" & ASCII.LF & "end",
                "a" & ASCII.LF & "miss" & ASCII.LF & "end"])
            loop
               Compare ([Mode, Pattern], Input);
            end loop;
         end loop;
      end loop;
   end Check_Multiline_Blocks;

   procedure Check_Inverted_Counts
     (Check : not null access procedure
        (Name : String;
         Native_Args : Posix_Tools.Arguments.Vector;
         Reference_Args : Project_Tools.Processes.Argument_Vectors.Vector;
         Input : String))
   is
      package Processes renames Project_Tools.Processes;
   begin
      for Mode of Posix_Tools.Arguments.Vector'(["-c", "--count-matches"]) loop
         for Limit of Posix_Tools.Arguments.Vector'(["-m1", "-m2"]) loop
            for Pattern of Posix_Tools.Arguments.Vector'
              (["^|$", "a*|x\ny", "a|b|x\ny", "a|(?-m:$)", "(?s:a.)", "a|\nb", "(?-m:^)"])
            loop
               for Input of Posix_Tools.Arguments.Vector'
                 (["ab" & ASCII.LF & "a" & ASCII.LF & "b" & ASCII.LF,
                   "a" & ASCII.LF & "b b" & ASCII.LF & "miss" & ASCII.LF,
                   "a" & ASCII.LF & "miss" & ASCII.LF & "b"])
               loop
                  declare
                     Native : constant Posix_Tools.Arguments.Vector := ["-U", "-v", Mode, Limit, Pattern];
                     Other : Processes.Argument_Vectors.Vector;
                  begin
                     for Arg of Native loop
                        Other.Append (Processes.Argument (Arg));
                     end loop;
                     Check ("inverted count blocks " & Pattern, Native, Other, Input);
                  end;
               end loop;
            end loop;
            declare
               Native : constant Posix_Tools.Arguments.Vector :=
                 ["-U", "-v", Mode, Limit, "-e", "a", "-e", "b+", "-e", "b", "-e", "x\ny"];
               Other : Processes.Argument_Vectors.Vector;
            begin
               for Arg of Native loop
                  Other.Append (Processes.Argument (Arg));
               end loop;
               Check ("inverted count pattern priority", Native, Other,
                      "a" & ASCII.LF & "abbabb" & ASCII.LF & "miss" & ASCII.LF);
            end;
         end loop;
      end loop;
   end Check_Inverted_Counts;

   procedure Check_Null_Anchor_Scope
     (Check : not null access procedure
        (Name : String;
         Native_Args : Posix_Tools.Arguments.Vector;
         Reference_Args : Project_Tools.Processes.Argument_Vectors.Vector;
         Input : String))
   is
      package Processes renames Project_Tools.Processes;
      type Argument_Sets is array (Positive range <>) of Posix_Tools.Arguments.Vector;
      Cases : constant Argument_Sets :=
        [Posix_Tools.Arguments.Vector'(["-n"]), Posix_Tools.Arguments.Vector'(["-n", "-m1"]),
         Posix_Tools.Arguments.Vector'(["-n", "-o"]), Posix_Tools.Arguments.Vector'(["-n", "-r", "X"]),
         Posix_Tools.Arguments.Vector'(["-c"]), Posix_Tools.Arguments.Vector'(["--count-matches"]),
         Posix_Tools.Arguments.Vector'(["-v", "-n"]), Posix_Tools.Arguments.Vector'(["-v", "-q"]),
         Posix_Tools.Arguments.Vector'(["-v", "-l"]), Posix_Tools.Arguments.Vector'(["-v", "--files-without-match"])];
   begin
      for Pattern of Posix_Tools.Arguments.Vector'(["^", "(?-m:^)", "^|$", "(?-m:^a*)", "$", "^$", "a*"]) loop
         for Input of Posix_Tools.Arguments.Vector'
           (["a" & ASCII.NUL & "b" & ASCII.NUL, "a" & ASCII.NUL & "b", String'(1 .. 2 => ASCII.NUL), ""])
         loop
            for Flags of Cases loop
               --  The reference inconsistently suppresses replacements in
               --  consecutive empty records; compare their selection instead.
               if Input /= String'(1 .. 2 => ASCII.NUL) or else not Flags.Contains ("-r") then
                  declare
                     Native : Posix_Tools.Arguments.Vector := ["-U", "--null-data"];
                     Other : Processes.Argument_Vectors.Vector;
                  begin
                     for Arg of Flags loop
                        Native.Append (Arg);
                     end loop;
                     Native.Append (Pattern);
                     for Arg of Native loop
                        Other.Append (Processes.Argument (Arg));
                     end loop;
                     Check ("NUL anchor scope " & Pattern, Native, Other, Input);
                  end;
               end if;
            end loop;
         end loop;
      end loop;
   end Check_Null_Anchor_Scope;

   procedure Test_Reference_Differential (T : in out Fixture) is
      pragma Unreferenced (T);
      package Processes renames Project_Tools.Processes;

      Explicit_Reference : constant String :=
        Ada.Environment_Variables.Value ("POSIX_TOOLS_RG_REFERENCE", "");
      Reference : constant String :=
        (if Explicit_Reference /= "" then Explicit_Reference else Processes.Locate_Command ("rg"));
      Required : constant Boolean := Explicit_Reference /= ""
        or else Ada.Environment_Variables.Value ("POSIX_TOOLS_REQUIRE_RG_REFERENCE", "") = "1";

      procedure Skip_Reference (Reason : String) is
      begin
         AUnit.Assertions.Assert (not Required, "required ripgrep 15.2.0 reference: " & Reason);
         Ada.Text_IO.Put_Line ("SKIP ripgrep 15.2.0 differential: " & Reason);
      end Skip_Reference;

      function Capture_Reference
        (Args : Processes.Argument_Vectors.Vector; Input : String) return Processes.Captured_Process is
        (Tooling_Support.Capture_Within
           ("ripgrep reference", Reference, Args, Input, Timeout => 10.0));

      procedure Check
        (Name           : String;
         Native_Args    : Posix_Tools.Arguments.Vector;
         Reference_Args : Processes.Argument_Vectors.Vector;
         Input          : String)
      is
         Native : constant Run_Outcome := Run_Rg (Native_Args, Input);
         Other  : constant Processes.Captured_Process :=
           Capture_Reference (Reference_Args, Input);
      begin
         AUnit.Assertions.Assert
           (Integer (Native.Status) = Other.Status,
            "ripgrep 15.2.0 differential status: " & Name);
         AUnit.Assertions.Assert
           (To_String (Native.Output) =
              To_String (Other.Output),
            "ripgrep 15.2.0 differential output: " & Name
            & "; native=" & Posix_Tools.Commands.Helpers.Escape_Untrusted (To_String (Native.Output))
            & "; reference=" & Posix_Tools.Commands.Helpers.Escape_Untrusted (To_String (Other.Output)));
      end Check;
   begin
      declare
         Context : Test_Contexts.Capturing_Context;
         Result  : Posix_Tools.Commands.Results.Result;
      begin
         Context.Initialize ("rg", Posix_Tools.Arguments.Empty);
         Test_Contexts.Set_Locale (Context, "da");
         Posix_Tools.Commands.Rg.Run (Context, Result);
         AUnit.Assertions.Assert
           (Result.Status = Posix_Tools.Commands.Rg.Trouble
            and then Test_Support.Contains
              (Test_Contexts.Error_Output (Context), "et søgemønster er påkrævet"),
            "rg option diagnostics use the project message catalog");
      end;

      --  The ordinary suite remains portable. If a reference is installed,
      --  comparisons run only for the deliberately pinned release.
      if Reference = "" then
         Skip_Reference ("rg was not found on PATH; set POSIX_TOOLS_RG_REFERENCE to the reference executable");
         return;
      end if;
      declare
         Version : constant Processes.Captured_Process :=
           Capture_Reference
             (Processes.Arguments ([Processes.Argument ("--version")]), "");
      begin
         if Version.Status /= 0 or else not Is_Reference_Version (To_String (Version.Output)) then
            Skip_Reference (Reference & " is not the ripgrep 15.2.0 reference executable");
            return;
         end if;
      end;

      declare
         Flags : constant array (Positive range <>) of Unbounded_String :=
           [To_Unbounded_String ("-o"), To_Unbounded_String ("-v"), To_Unbounded_String ("-c"),
            To_Unbounded_String ("--count-matches"), To_Unbounded_String ("-l"),
            To_Unbounded_String ("--files-without-match"), To_Unbounded_String ("-q"),
            To_Unbounded_String ("--passthru"), To_Unbounded_String ("--include-zero"),
            To_Unbounded_String ("--stop-on-nonmatch"), To_Unbounded_String ("-U"),
            To_Unbounded_String ("--max-count=1")];
         Root : constant String := Test_Support.Work_Path ("rg-result-differential");
         Source : constant String := Root & "/input.txt";
      begin
         Test_Support.Delete_If_Exists (Root);
         Ada.Directories.Create_Path (Root);
         for Has_Match in Boolean loop
            declare
               Input : constant String :=
                 (if Has_Match then "hit hit" & ASCII.LF & "no" & ASCII.LF & "none" & ASCII.LF & "hit" & ASCII.LF
                  else "no" & ASCII.LF & "none" & ASCII.LF);
            begin
               Test_Support.Write_File (Source, Input);
               for Left of Flags loop
                  for Right of Flags loop
                     declare
                        Name : constant String :=
                          "result interaction " & To_String (Left) & " " & To_String (Right)
                          & Boolean'Image (Has_Match);
                     begin
                        Check
                          (Name & " stdin",
                           [To_String (Left), To_String (Right), "hit"],
                           Processes.Arguments
                             ([Processes.Argument (To_String (Left)), Processes.Argument (To_String (Right)),
                               Processes.Argument ("hit")]),
                           Input);
                        Check
                          (Name & " file",
                           [To_String (Left), To_String (Right), "hit", Source],
                           Processes.Arguments
                             ([Processes.Argument (To_String (Left)), Processes.Argument (To_String (Right)),
                               Processes.Argument ("hit"), Processes.Argument (Source)]),
                           "");
                     end;
                  end loop;
               end loop;
            end;
         end loop;
         Test_Support.Delete_If_Exists (Root);
      end;

      declare
         type Argument_Sets is array (Positive range <>) of Posix_Tools.Arguments.Vector;
         Cases : constant Argument_Sets :=
           [Posix_Tools.Arguments.Vector'(["-U", "-n", "-m1", "-A1"]),
            Posix_Tools.Arguments.Vector'(["-U", "-n", "-o", "-m1", "-A1"]),
            Posix_Tools.Arguments.Vector'(["-U", "-n", "-m2", "-C1"]),
            Posix_Tools.Arguments.Vector'(["-U", "-n", "-r", "X", "-m1", "-A1"]),
            Posix_Tools.Arguments.Vector'(["-U", "-n", "-o", "-r", "X", "-m1", "-A2"])];
         Patterns : constant array (Positive range <>) of Unbounded_String :=
           [To_Unbounded_String ("hit"), To_Unbounded_String ("h[i]t"), To_Unbounded_String ("h.t"),
            To_Unbounded_String ("(?s:h.t)"), To_Unbounded_String ("\p{L}+"),
            To_Unbounded_String ("hit\nhit"), To_Unbounded_String ("[^\n]+"),
            To_Unbounded_String ("(?s:hit.)"), To_Unbounded_String ("hit\n|hit")];
      begin
         for Flags of Cases loop
            for Pattern of Patterns loop
               declare
                  Native : Posix_Tools.Arguments.Vector := Flags;
                  Other : Processes.Argument_Vectors.Vector;
               begin
                  Native.Append (To_String (Pattern));
                  for Argument of Native loop
                     Other.Append (Processes.Argument (Argument));
                  end loop;
                  --  Keep spanning blocks disjoint: capped overlaps have
                  --  inconsistent printer behavior in the pinned reference.
                  Check ("capped multiline context " & To_String (Pattern), Native, Other,
                         (if To_String (Pattern) = "hit\nhit"
                          then "hit" & ASCII.LF & "hit" & ASCII.LF & "miss" & ASCII.LF
                            & "hit" & ASCII.LF & "hit" & ASCII.LF
                          else "hit" & ASCII.LF & "hit hit" & ASCII.LF & "hit" & ASCII.LF));
               end;
            end loop;
         end loop;
      end;

      for Pattern of Posix_Tools.Arguments.Vector'
        (["a*", "b*", "z*", "", "^|$", "a|$", "a*|x\ny", "\b"])
      loop
         for Input of Posix_Tools.Arguments.Vector'(["ab" & ASCII.LF, "ab", String'(1 => ASCII.LF)]) loop
            declare
               Native : constant Posix_Tools.Arguments.Vector :=
                 ["-U", "-n", "--column", "--byte-offset", "-o", Pattern];
               Other : Processes.Argument_Vectors.Vector;
            begin
               for Arg of Native loop
                  Other.Append (Processes.Argument (Arg));
               end loop;
               Check ("multiline empty fragments " & Pattern, Native, Other, Input);
            end;
         end loop;
      end loop;

      for Flag of Posix_Tools.Arguments.Vector'(["-q", "-l", "--files-without-match"]) loop
         declare
            Native : constant Posix_Tools.Arguments.Vector := ["-U", Flag, "hit|(?s:.*x)"];
            Other : Processes.Argument_Vectors.Vector;
         begin
            for Arg of Native loop
               Other.Append (Processes.Argument (Arg));
            end loop;
            Check ("multiline existence " & Flag, Native, Other, "hit" & ASCII.LF & String'(1 .. 50_000 => 'z'));
         end;
      end loop;

      declare
         type Argument_Sets is array (Positive range <>) of Posix_Tools.Arguments.Vector;
         Cases : constant Argument_Sets :=
           [Posix_Tools.Arguments.Vector'(["-n"]),
            Posix_Tools.Arguments.Vector'(["-n", "-o"]),
            Posix_Tools.Arguments.Vector'(["-n", "-r", "X"]),
            Posix_Tools.Arguments.Vector'(["-n", "-o", "-r", "X"]),
            Posix_Tools.Arguments.Vector'(["-n", "-A1"]),
            Posix_Tools.Arguments.Vector'(["-n", "--max-columns", "2"]),
            Posix_Tools.Arguments.Vector'(["-n", "--max-columns", "2", "--max-columns-preview"]),
            Posix_Tools.Arguments.Vector'(["-n", "--max-columns", "0"]),
            Posix_Tools.Arguments.Vector'(["-n", "--max-columns=0", "--max-columns-preview"]),
            Posix_Tools.Arguments.Vector'(["-c"])];
      begin
         for Multiline in Boolean loop
            for Ending of Posix_Tools.Arguments.Vector'([String'(1 => ASCII.LF), ASCII.CR & ASCII.LF, ""]) loop
               for Pattern of Posix_Tools.Arguments.Vector'(["hit", "hit$", "hit|miss\nend"]) loop
                  for Flags of Cases loop
                     declare
                        Native : Posix_Tools.Arguments.Vector := ["--crlf"];
                        Other : Processes.Argument_Vectors.Vector;
                     begin
                        if Multiline then
                           Native.Append ("-U");
                        end if;
                        for Arg of Flags loop
                           Native.Append (Arg);
                        end loop;
                        Native.Append (Pattern);
                        for Arg of Native loop
                           Other.Append (Processes.Argument (Arg));
                        end loop;
                        Check ("CRLF output endings " & Pattern, Native, Other, "hit" & Ending);
                     end;
                  end loop;
               end loop;
            end loop;
         end loop;
      end;

      declare
         type Argument_Sets is array (Positive range <>) of Posix_Tools.Arguments.Vector;
         Cases : constant Argument_Sets :=
           [Posix_Tools.Arguments.Empty,
            Posix_Tools.Arguments.Vector'(["-o"]),
            Posix_Tools.Arguments.Vector'(["--count-matches"]),
            Posix_Tools.Arguments.Vector'(["-r", "X"])];
      begin
         for Flags of Cases loop
            declare
               Native : Posix_Tools.Arguments.Vector := ["-U", "-m1"];
               Other : Processes.Argument_Vectors.Vector;
            begin
               for Arg of Flags loop
                  Native.Append (Arg);
               end loop;
               Native.Append ("hit|(?s:.*x)");
               for Arg of Native loop
                  Other.Append (Processes.Argument (Arg));
               end loop;
               Check ("capped cursor starts", Native, Other, "hit" & ASCII.LF & String'(1 .. 50_000 => 'z'));
            end;
         end loop;
      end;

      declare
         Root : constant String := Test_Support.Work_Path ("rg-late-binary-differential");
         Source : constant String := Root & "/input.bin";
         Data : Unbounded_String;
      begin
         Ada.Directories.Create_Path (Root);
         for Index in 1 .. 320 loop
            Append (Data, String'(1 .. 1_023 => 'x') & ASCII.LF);
         end loop;
         Append (Data, "hit" & ASCII.NUL & "tail" & ASCII.LF);
         Test_Support.Write_File (Source, To_String (Data));
         for Policy of Posix_Tools.Arguments.Vector'(["--binary", "-a"]) loop
            declare
               Native : constant Posix_Tools.Arguments.Vector := ["-U", Policy, "(?s:hit.)", Source];
               Other : Processes.Argument_Vectors.Vector;
            begin
               for Arg of Native loop
                  Other.Append (Processes.Argument (Arg));
               end loop;
               Check ("late multiline binary policy " & Policy, Native, Other, "");
            end;
         end loop;
         Test_Support.Delete_If_Exists (Root);
      end;

      Check_Capped_Selections (Check'Access);
      Check_Count_Policy (Check'Access);
      Check_Inverted_Existence (Check'Access);
      Check_Multiline_Blocks (Check'Access);
      Check_Inverted_Counts (Check'Access);
      Check_Null_Anchor_Scope (Check'Access);

      Check
        ("line number",
         ["-n", "needle"],
         Processes.Arguments ([Processes.Argument ("-n"), Processes.Argument ("needle")]),
         "hay" & ASCII.LF & "needle" & ASCII.LF);
      Check
        ("fixed insensitive",
         ["-F", "-i", "A.B"],
         Processes.Arguments
           ([Processes.Argument ("-F"), Processes.Argument ("-i"), Processes.Argument ("A.B")]),
         "a.b" & ASCII.LF & "axb" & ASCII.LF);
      Check
        ("only matching",
         ["-o", "ab+"],
         Processes.Arguments ([Processes.Argument ("-o"), Processes.Argument ("ab+")]),
         "xabb ab" & ASCII.LF);
      Check
        ("inverted",
         ["-v", "skip"],
         Processes.Arguments ([Processes.Argument ("-v"), Processes.Argument ("skip")]),
         "keep" & ASCII.LF & "skip" & ASCII.LF);
      Check
        ("count",
         ["-c", "x"],
         Processes.Arguments ([Processes.Argument ("-c"), Processes.Argument ("x")]),
         "x" & ASCII.LF & "none" & ASCII.LF & "xx" & ASCII.LF);

      Check
        ("multiple patterns",
         ["-e", "cat", "-e", "dog"],
         Processes.Arguments
           ([Processes.Argument ("-e"), Processes.Argument ("cat"),
             Processes.Argument ("-e"), Processes.Argument ("dog")]),
         "cat" & ASCII.LF & "bird" & ASCII.LF & "dog" & ASCII.LF);
      Check
        ("whole word",
         ["-w", "cat"],
         Processes.Arguments ([Processes.Argument ("-w"), Processes.Argument ("cat")]),
         "cat" & ASCII.LF & "scatter" & ASCII.LF);
      Check
        ("maximum count",
         ["-m", "1", "x"],
         Processes.Arguments
           ([Processes.Argument ("-m"), Processes.Argument ("1"), Processes.Argument ("x")]),
         "x first" & ASCII.LF & "x second" & ASCII.LF);
      Check
        ("context",
         ["-n", "-C", "1", "hit"],
         Processes.Arguments
           ([Processes.Argument ("-n"), Processes.Argument ("-C"),
             Processes.Argument ("1"), Processes.Argument ("hit")]),
         "before" & ASCII.LF & "hit" & ASCII.LF & "after" & ASCII.LF & "far" & ASCII.LF);
      Check
        ("count matches",
         ["--count-matches", "ab"],
         Processes.Arguments
           ([Processes.Argument ("--count-matches"), Processes.Argument ("ab")]),
         "ab xx ab" & ASCII.LF);
      Check
        ("replacement",
         ["--replace", "<$1>", "(ab)"],
         Processes.Arguments
           ([Processes.Argument ("--replace"), Processes.Argument ("<$1>"),
             Processes.Argument ("(ab)")]),
         "xx ab yy" & ASCII.LF);
      Check
        ("multiline dotall",
         ["-U", "--multiline-dotall", "-o", "a.*b"],
         Processes.Arguments
           ([Processes.Argument ("-U"), Processes.Argument ("--multiline-dotall"),
             Processes.Argument ("-o"), Processes.Argument ("a.*b")]),
         "a" & ASCII.LF & "middle" & ASCII.LF & "b" & ASCII.LF);
      Check
        ("NUL data",
         ["--null-data", "hit"],
         Processes.Arguments
           ([Processes.Argument ("--null-data"), Processes.Argument ("hit")]),
         "miss" & ASCII.NUL & "hit" & ASCII.NUL);
      Check
        ("nested byte mode",
         ["-o", "A(?-u:.)(?u:B)"],
         Processes.Arguments
           ([Processes.Argument ("-o"), Processes.Argument ("A(?-u:.)(?u:B)")]),
         "A" & Character'Val (16#FF#) & "B" & ASCII.LF);

      declare
         Root : constant String := Test_Support.Work_Path ("rg-reference-differential");
         Encoded : constant String := Root & "/encoded.txt";
         Ada_File : constant String := Root & "/keep.adb";
      begin
         Test_Support.Delete_If_Exists (Root);
         Ada.Directories.Create_Path (Root);
         Test_Support.Write_File (Root & "/.gitignore", "*.tmp" & ASCII.LF);
         Test_Support.Write_File (Root & "/.ignore", "!keep.tmp" & ASCII.LF);
         Test_Support.Write_File (Root & "/.rgignore", "drop.adb" & ASCII.LF);
         Test_Support.Write_File (Root & "/keep.tmp", "hit kept" & ASCII.LF);
         Test_Support.Write_File (Root & "/drop.tmp", "hit dropped" & ASCII.LF);
         Test_Support.Write_File (Ada_File, "hit ada" & ASCII.LF);
         Test_Support.Write_File (Root & "/drop.adb", "hit ignored" & ASCII.LF);
         Test_Support.Write_File
           (Encoded, "caf" & Character'Val (16#E9#) & " hit" & ASCII.LF);

         Check
           ("hierarchical ignore discovery",
            ["--sort", "path", "--files", Root],
            Processes.Arguments
              ([Processes.Argument ("--sort"), Processes.Argument ("path"),
                Processes.Argument ("--files"), Processes.Argument (Root)]),
            "");
         Check
           ("glob and type traversal",
            ["--sort", "path", "-g", "*.adb", "-t", "ada", "hit", Root],
            Processes.Arguments
              ([Processes.Argument ("--sort"), Processes.Argument ("path"),
                Processes.Argument ("-g"), Processes.Argument ("*.adb"),
                Processes.Argument ("-t"), Processes.Argument ("ada"),
                Processes.Argument ("hit"), Processes.Argument (Root)]),
            "");
         Check
           ("Windows-1252 decoding",
            ["--encoding", "windows-1252", "caf" & Character'Val (16#C3#) & Character'Val (16#A9#), Encoded],
            Processes.Arguments
              ([Processes.Argument ("--encoding"), Processes.Argument ("windows-1252"),
                Processes.Argument ("caf" & Character'Val (16#C3#) & Character'Val (16#A9#)),
                Processes.Argument (Encoded)]),
            "");
         Test_Support.Delete_If_Exists (Root);
      end;
   end Test_Reference_Differential;
end Rg_Differential_Tests;
