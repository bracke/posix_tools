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
with Hostkit;
with Hostkit.Descriptors;
with Hostkit.Fs;
with Hostkit.Spawn;
with Project_Tools.Files;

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

      --  Use files to preserve input/output bytes, including final LFs and
      --  NULs. The convenience pipe helper adds an input LF and discards a
      --  trailing output LF, which changes inverted counts and empty records.
      function Capture_Reference
        (Args : Processes.Argument_Vectors.Vector; Input : String) return Processes.Captured_Process
      is
         package Descriptors renames Hostkit.Descriptors;
         package Spawn renames Hostkit.Spawn;
         use type Spawn.Spawn_Outcome;
         use type Spawn.Wait_State;
         Work : constant String := Hostkit.Fs.Create_Temporary_Directory ("rg-reference");
         Input_File, Output_File : Descriptors.Descriptor := Descriptors.Invalid;
         Arguments : Hostkit.String_Vectors.Vector;
         Child : Spawn.Process_Handle;
         Status : Spawn.Status;
         Result : Processes.Captured_Process;
      begin
         AUnit.Assertions.Assert (Work /= "", "create reference capture directory");
         Project_Tools.Files.Write_Raw_File (Work & "/input", Input);
         AUnit.Assertions.Assert
           (Descriptors.Open_File (Work & "/input", Descriptors.Open_Read, Input_File)
            and then Descriptors.Open_File (Work & "/output", Descriptors.Open_Write_Truncate, Output_File),
            "open reference input and output");
         for Item of Args loop
            Arguments.Append (Item);
         end loop;
         AUnit.Assertions.Assert
           (Spawn.Start (Reference, Arguments, (Input => Input_File, Output => Output_File, others => <>), Child)
              = Spawn.Spawn_Ok,
            "start ripgrep reference");
         Descriptors.Close (Input_File);
         Descriptors.Close (Output_File);
         AUnit.Assertions.Assert (Spawn.Wait (Child, Spawn.Wait_Block, Status), "wait for ripgrep reference");
         Spawn.Release (Child);
         AUnit.Assertions.Assert (Status.State = Spawn.Wait_Exited, "ripgrep reference exited normally");
         Result := (Status => Status.Exit_Code,
                    Output => To_Unbounded_String (Project_Tools.Files.Read_Raw_File (Work & "/output")));
         Project_Tools.Files.Delete_Tree (Work);
         return Result;
      exception
         when others =>
            Descriptors.Close (Input_File);
            Descriptors.Close (Output_File);
            Project_Tools.Files.Delete_Tree (Work);
            raise;
      end Capture_Reference;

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
           Processes.Capture_Command
             (Reference,
              Processes.Arguments ([Processes.Argument ("--version")]));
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
            To_Unbounded_String ("--stop-on-nonmatch")];
         Root : constant String := Test_Support.Work_Path ("rg-result-differential");
         Source : constant String := Root & "/input.txt";
      begin
         Test_Support.Delete_If_Exists (Root);
         Ada.Directories.Create_Path (Root);
         for Has_Match in Boolean loop
            declare
               Input : constant String :=
                 (if Has_Match then "hit hit" & ASCII.LF & "no" & ASCII.LF & "hit" & ASCII.LF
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
