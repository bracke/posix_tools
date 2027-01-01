with Ada.Command_Line;
with Ada.Directories;
with Ada.IO_Exceptions;
with Hostkit;
with Hostkit.Fs;
with Hostkit.Descriptors;
with Hostkit.Signals;
with Hostkit.Spawn;
with Hostkit.Spawn.Supervision;
with Ada.Real_Time;
with Ada.Strings.Unbounded;
with Ada.Strings.Fixed;
with Posix_Tools.Command_Inventory;
with Posix_Tools.Version;
with Project_Tools.Files;
with Tooling_Checks;

package body Tooling_Support is
   Cached_Root : Ada.Strings.Unbounded.Unbounded_String;

   function Root return String is
      use Ada.Strings.Unbounded;

      function Is_Project_Root (Directory : String) return Boolean is
        (Project_Tools.Files.File_Exists
           (Project_Tools.Files.Join (Directory, "alire.toml"))
         and then Project_Tools.Files.Directory_Exists
           (Project_Tools.Files.Join (Directory, "common"))
         and then Project_Tools.Files.File_Exists
           (Project_Tools.Files.Join
              (Directory, "common/posix_tools_common.gpr"))
         and then Project_Tools.Files.File_Exists
           (Project_Tools.Files.Join
              (Directory, "tests/posix_tools_tests.gpr")));

      function Search_Upward (Start : String) return String is
         Current : Unbounded_String :=
           To_Unbounded_String (Ada.Directories.Full_Name (Start));
      begin
         loop
            if Is_Project_Root (To_String (Current)) then
               return To_String (Current);
            end if;

            declare
               Parent : Unbounded_String;
            begin
               Parent := To_Unbounded_String
                 (Ada.Directories.Containing_Directory
                    (To_String (Current)));
               exit when Parent = Current;
               Current := Parent;
            exception
               when Ada.IO_Exceptions.Use_Error =>
                  return "";
            end;
         end loop;
         return "";
      end Search_Upward;

      Found           : Unbounded_String;
      Executable_Path : Unbounded_String;
   begin
      if Length (Cached_Root) > 0 then
         return To_String (Cached_Root);
      end if;

      if Project_Tools.Files.File_Exists (Ada.Command_Line.Command_Name) then
         Executable_Path := To_Unbounded_String
           (Ada.Directories.Full_Name (Ada.Command_Line.Command_Name));
      else
         Executable_Path := To_Unbounded_String
           (Project_Tools.Processes.Locate_Command
              (Ada.Command_Line.Command_Name));
      end if;

      --  The executable identifies this checkout more authoritatively than
      --  an ambient working directory that happens to be another Ada project.
      if Length (Executable_Path) > 0 then
         Found := To_Unbounded_String
           (Search_Upward
              (Ada.Directories.Containing_Directory
                 (To_String (Executable_Path))));
      end if;
      if Length (Found) = 0 then
         Found := To_Unbounded_String
           (Search_Upward (Ada.Directories.Current_Directory));
      end if;
      if Length (Found) = 0 then
         Tooling_Checks.Fail
           ("could not locate the posix_tools project root from "
            & Ada.Directories.Current_Directory & " or executable "
            & Ada.Command_Line.Command_Name);
      end if;

      Cached_Root := Found;
      return To_String (Cached_Root);
   end Root;

   function Built_Path (Base_Path : String) return String is
   begin
      if Project_Tools.Files.File_Exists (Base_Path) then
         return Ada.Directories.Full_Name (Base_Path);
      elsif Project_Tools.Files.File_Exists (Base_Path & ".exe") then
         return Ada.Directories.Full_Name (Base_Path & ".exe");
      else
         return Base_Path;
      end if;
   end Built_Path;

   function Built_Command_Path (Executable : String) return String is
     (Built_Path (Project_Tools.Files.Join (Root, "tools/" & Executable & "/bin/" & Executable)));

   function Built_Root_Path return String is
     (Built_Path (Project_Tools.Files.Join (Root, "bin/posix-tools")));

   function Built_Test_Runner_Path return String is
     (Built_Path (Project_Tools.Files.Join (Root, "tests/bin/posix_tools_tests")));

   function Release_Archive_Path return String is
     ("dist/posix-tools-" & Posix_Tools.Version.Version_String & "-source.7z");

   procedure Best_Effort_Delete_Tree (Path : String) is
   begin
      if Path /= "" then
         Project_Tools.Files.Delete_Tree (Path);
      end if;
   exception
      when others =>
         --  intentional terminal exception barrier
         --  Cleanup is secondary to the exception already being propagated.
         null;
   end Best_Effort_Delete_Tree;

   procedure Run_Within
     (Program    : String;
      Args       : Project_Tools.Processes.Argument_Vectors.Vector;
      Timeout    : Duration;
      Result     : out Project_Tools.Processes.Captured_Process;
      Started    : out Boolean;
      Timed_Out  : out Boolean;
      Input      : String := "";
      Err_To_Out : Boolean := False;
      Working_Directory : String := "")
   is
      --  A private directory per call keeps concurrent driver processes from
      --  deleting or replacing one another's captured input and output.
      Work        : Ada.Strings.Unbounded.Unbounded_String;
      Absolute_Root : Ada.Strings.Unbounded.Unbounded_String;
      Arguments   : Hostkit.String_Vectors.Vector;
      package Descriptors renames Hostkit.Descriptors;
      package Spawn renames Hostkit.Spawn;
      use type Spawn.Spawn_Outcome;
      use type Spawn.Wait_State;
      use type Ada.Real_Time.Time;
      Child : Spawn.Process_Handle;
      Status : Spawn.Status;
      Exited : Boolean := False;
      Input_File, Output_File, Error_File : Descriptors.Descriptor := Descriptors.Invalid;

      procedure Close_Streams is
      begin
         Descriptors.Close (Input_File);
         Descriptors.Close (Output_File);
         Descriptors.Close (Error_File);
      end Close_Streams;

      procedure Clean_Child is
         Group_Stopped : Boolean := False;
         pragma Unreferenced (Group_Stopped);
         Stopped : Boolean;
      begin
         if Spawn.Is_Valid (Child) then
            if Spawn.Group_Id (Child) > 0 then
               Group_Stopped := Hostkit.Signals.Send_To_Group (Spawn.Group_Id (Child), Hostkit.Signals.Signal_Kill);
            end if;
            --  The child can leave its original group while descendants stay
            --  behind. A successful group signal does not prove it was stopped.
            Stopped := Spawn.Supervision.Stop_Now (Child);
            if not Stopped and then (not Spawn.Observe_Exit (Child, Exited) or else not Exited) then
               Spawn.Release (Child);
               Tooling_Checks.Fail ("could not stop tooling subprocess");
            end if;
            while Spawn.Wait (Child, Spawn.Wait_Block, Status) loop
               exit when Status.State in Spawn.Wait_Exited | Spawn.Wait_Signalled | Spawn.Wait_Lost;
            end loop;
            Spawn.Release (Child);
         end if;
      end Clean_Child;

   begin
      Started := False;
      Timed_Out := False;
      Absolute_Root := Ada.Strings.Unbounded.To_Unbounded_String (Root);
      Work := Ada.Strings.Unbounded.To_Unbounded_String
        (Hostkit.Fs.Create_Temporary_Directory
           ("posix-tools-tooling-run"));
      if Ada.Strings.Unbounded.Length (Work) = 0 then
         Tooling_Checks.Fail
           ("could not create temporary directory for tooling subprocess");
      end if;
      declare
         Work_Path   : constant String :=
           Ada.Strings.Unbounded.To_String (Work);
         Input_Path  : constant String :=
           Project_Tools.Files.Join (Work_Path, "tooling-run.in");
         Output_Path : constant String :=
           Project_Tools.Files.Join (Work_Path, "tooling-run.out");
         Error_Path  : constant String :=
           Project_Tools.Files.Join (Work_Path, "tooling-run.err");
      begin
         --  An empty input rather than ours, so a program that reads its
         --  standard input sees its end at once.
         Project_Tools.Files.Write_Raw_File (Input_Path, Input);
         Project_Tools.Files.Delete_File_If_Present (Output_Path);
         Project_Tools.Files.Delete_File_If_Present (Error_Path);
         for Item of Args loop
            Arguments.Append (Item);
         end loop;

         if not Descriptors.Open_File (Input_Path, Descriptors.Open_Read, Input_File)
           or else not Descriptors.Open_File (Output_Path, Descriptors.Open_Write_Truncate, Output_File)
           or else (not Err_To_Out
                    and then not Descriptors.Open_File (Error_Path, Descriptors.Open_Write_Truncate, Error_File))
           --  A file opened here is this process's alone until it says
           --  otherwise; Windows then gives the child none, and its output is
           --  lost.
           or else not Descriptors.Set_Inheritable (Input_File, True)
           or else not Descriptors.Set_Inheritable (Output_File, True)
           or else (not Err_To_Out and then not Descriptors.Set_Inheritable (Error_File, True))
         then
            Tooling_Checks.Fail ("could not open tooling subprocess streams");
         end if;
         Started := Spawn.Start
           (Program, Arguments,
            (Working_Directory =>
               (if Working_Directory = "" then Absolute_Root
                else Ada.Strings.Unbounded.To_Unbounded_String (Working_Directory)),
             Input => Input_File, Output => Output_File,
             Error_Output => (if Err_To_Out then Output_File else Error_File),
             Group => Spawn.Group_New, others => <>),
            Child) = Spawn.Spawn_Ok;
         Close_Streams;
         if Started then
            declare
               Deadline : constant Ada.Real_Time.Time := Ada.Real_Time.Clock + Ada.Real_Time.To_Time_Span (Timeout);
            begin
               loop
                  if not Spawn.Observe_Exit (Child, Exited) then
                     --  Ownership is uncertain; never signal a potentially reused id.
                     Spawn.Release (Child);
                     Tooling_Checks.Fail ("could not observe tooling subprocess termination");
                  end if;
                  exit when Exited;
                  Timed_Out := Ada.Real_Time.Clock >= Deadline;
                  exit when Timed_Out;
                  delay 0.005;
               end loop;
            end;
         end if;
         Clean_Child;
         Result :=
           (Status =>
               (if not Started then 127
                elsif Status.State = Spawn.Wait_Exited then Status.Exit_Code
                elsif Status.State = Spawn.Wait_Signalled then 128 + Status.Raw_Signal_Number
                else 125),
            Output =>
              Ada.Strings.Unbounded.To_Unbounded_String
                (if Project_Tools.Files.File_Exists (Output_Path)
                 then Project_Tools.Files.Read_Raw_File (Output_Path)
                 else ""));
      end;
      Project_Tools.Files.Delete_Tree
        (Ada.Strings.Unbounded.To_String (Work));
   exception
      when others =>
         Close_Streams;
         Clean_Child;
         Best_Effort_Delete_Tree
           (Ada.Strings.Unbounded.To_String (Work));
         raise;
   end Run_Within;

   function Capture_Within
     (Label      : String;
      Program    : String;
      Args       : Project_Tools.Processes.Argument_Vectors.Vector;
      Input      : String := "";
      Err_To_Out : Boolean := False;
      Timeout    : Duration := 120.0;
      Working_Directory : String := "") return Project_Tools.Processes.Captured_Process
   is
      Result    : Project_Tools.Processes.Captured_Process;
      Started   : Boolean;
      Timed_Out : Boolean;
   begin
      Run_Within
        (Program,
         Args,
         Timeout,
         Result,
         Started,
         Timed_Out,
         Input,
         Err_To_Out,
         Working_Directory);
      if not Started then
         Tooling_Checks.Fail (Label & ": could not start " & Program);
      elsif Timed_Out then
         Tooling_Checks.Fail
           (Label & ": " & Program & " did not finish within"
            & Integer'Image (Integer (Timeout)) & " seconds");
      end if;

      return Result;
   end Capture_Within;

   function Display_Output (Text : String) return String is
      use Ada.Strings.Unbounded;
      Result : Unbounded_String;
   begin
      for Ch of Text loop
         case Ch is
            when Character'Val (10) =>
               Append (Result, "\n");
            when Character'Val (13) =>
               Append (Result, "\r");
            when Character'Val (9) =>
               Append (Result, "\t");
            when others =>
               Append (Result, Ch);
         end case;
      end loop;

      return To_String (Result);
   end Display_Output;

   function Boolean_Text (Value : Boolean) return String is
     (if Value then "true" else "false");

   function Command_Inventory_Csv return String is
      use Ada.Strings.Unbounded;
      package Inventory renames Posix_Tools.Command_Inventory;
      Content : Unbounded_String;
   begin
      Append
        (Content,
         "executable,crate,package,manifest_path,project_file_path,documentation_path,"
         & "release_included,posix_status,help,version,identity"
         & Character'Val (10));

      for I in 1 .. Inventory.Command_Count loop
         Append
           (Content,
            Inventory.Executable (I)
            & "," & Inventory.Crate (I)
            & "," & Inventory.Package_Name (I)
            & "," & Inventory.Manifest_Path (I)
            & "," & Inventory.Project_File_Path (I)
            & "," & Inventory.Documentation_Path (I)
            & "," & Boolean_Text (Inventory.Release_Included (I))
            & "," & Inventory.Posix_Status (I)
            & "," & Boolean_Text (Inventory.Has_Help (I))
            & "," & Boolean_Text (Inventory.Has_Version (I))
            & "," & Boolean_Text (Inventory.Has_Identity (I))
            & Character'Val (10));
      end loop;

      return To_String (Content);
   end Command_Inventory_Csv;

   function Manual_Index return String is
      use Ada.Strings.Unbounded;
      package Inventory renames Posix_Tools.Command_Inventory;
      Content : Unbounded_String;
   begin
      Append (Content, "# Generated Manual Index" & Character'Val (10) & Character'Val (10));
      Append
        (Content,
         "Version: " & Posix_Tools.Version.Version_String
         & Character'Val (10) & Character'Val (10));

      for I in 1 .. Inventory.Command_Count loop
         Append
           (Content,
            "- `" & Inventory.Executable (I) & "`: "
            & Inventory.Documentation_Path (I)
            & Character'Val (10));
      end loop;

      Append (Content, Character'Val (10));
      return To_String (Content);
   end Manual_Index;

   function Command_Reference_Index return String is
      use Ada.Strings.Unbounded;
      package Inventory renames Posix_Tools.Command_Inventory;
      Root_Entry    : constant String := "- [posix-tools](posix-tools.md)" & Character'Val (10);
      Content       : Unbounded_String;
      Root_Inserted : Boolean := False;
   begin
      Append (Content, "# Command References" & Character'Val (10) & Character'Val (10));
      Append (Content, "V1 command references:" & Character'Val (10) & Character'Val (10));

      for I in 1 .. Inventory.Command_Count loop
         if not Root_Inserted and then "posix-tools" < Inventory.Executable (I) then
            Append (Content, Root_Entry);
            Root_Inserted := True;
         end if;

         Append
           (Content,
            "- [" & Inventory.Executable (I) & "](" & Inventory.Executable (I) & ".md)"
            & Character'Val (10));
      end loop;

      if not Root_Inserted then
         Append (Content, Root_Entry);
      end if;

      return To_String (Content);
   end Command_Reference_Index;

   function Strip_Markdown_Ticks (Text : String) return String is
      use Ada.Strings.Unbounded;
      Result : Unbounded_String;
   begin
      for Ch of Text loop
         if Ch /= '`' then
            Append (Result, Ch);
         end if;
      end loop;

      return To_String (Result);
   end Strip_Markdown_Ticks;

   function Trim_Blank_Lines (Text : String) return String is
      First : Natural := Text'First;
      Last  : Natural := Text'Last;
   begin
      if Text = "" then
         return "";
      end if;

      while First <= Text'Last
        and then (Text (First) = Character'Val (10) or else Text (First) = Character'Val (13))
      loop
         First := First + 1;
      end loop;

      while Last >= First
        and then (Text (Last) = Character'Val (10) or else Text (Last) = Character'Val (13))
      loop
         Last := Last - 1;
      end loop;

      if First > Last then
         return "";
      else
         return Text (First .. Last);
      end if;
   end Trim_Blank_Lines;

   function Markdown_Section (Document : String; Heading : String) return String is
      Marker : constant String := Character'Val (10) & "## " & Heading & Character'Val (10);
      First  : constant Natural := Ada.Strings.Fixed.Index (Document, Marker);
   begin
      if First = 0 then
         return "";
      else
         declare
            Start       : constant Natural := First + Marker'Length;
            Next_Header : constant Natural :=
              Ada.Strings.Fixed.Index
                (Document (Start .. Document'Last),
                 Character'Val (10) & "## ");
            Last        : constant Natural := (if Next_Header = 0 then Document'Last else Next_Header - 1);
         begin
            return Strip_Markdown_Ticks (Trim_Blank_Lines (Document (Start .. Last)));
         end;
      end if;
   end Markdown_Section;

   function Roff_Text (Text : String) return String is
      use Ada.Strings.Unbounded;
      Result        : Unbounded_String;
      At_Line_Start : Boolean := True;
   begin
      for Ch of Text loop
         if At_Line_Start and then (Ch = '.' or else Ch = Character'Val (39)) then
            Append (Result, "\&");
         end if;

         Append (Result, Ch);
         At_Line_Start := Ch = Character'Val (10);
      end loop;

      if Text = "" or else Text (Text'Last) /= Character'Val (10) then
         Append (Result, Character'Val (10));
      end if;

      return To_String (Result);
   end Roff_Text;

   --  The manual page of Name from the reference document at Document_Path:
   --  the document's sections in the order man pages give them, and the
   --  document itself to see also. The root page has always ended with a
   --  blank line, which Trailing_Blank keeps.
   function Render_Manpage
     (Name           : String;
      Document_Path  : String;
      Trailing_Blank : Boolean) return String
   is
      use Ada.Strings.Unbounded;
      Document : constant String :=
        Project_Tools.Files.Read_Raw_File (Project_Tools.Files.Join (Root, Document_Path));
      Page     : Unbounded_String;

      procedure Append_Section (Heading : String; Source_Heading : String) is
         Text : constant String := Markdown_Section (Document, Source_Heading);
      begin
         if Text /= "" then
            Append (Page, ".SH " & Heading & Character'Val (10));
            Append (Page, Roff_Text (Text));
         end if;
      end Append_Section;
   begin
      Append (Page, ".TH " & Name & " 1" & Character'Val (10));
      Append_Section ("NAME", "Name");
      Append_Section ("SYNOPSIS", "Synopsis");
      Append_Section ("DESCRIPTION", "Description");
      Append_Section ("OPERANDS", "Operands");
      Append_Section ("OPTIONS", "Options");
      Append_Section ("STANDARD INPUT", "Standard Input");
      Append_Section ("STANDARD OUTPUT", "Standard Output");
      Append_Section ("STANDARD ERROR", "Standard Error");
      Append_Section ("EXIT STATUS", "Exit Status");
      Append_Section ("BEHAVIORAL DETAILS", "Behavioral Details");
      Append_Section ("LOCALE BEHAVIOR", "Locale Behavior");
      Append_Section ("IMPLEMENTATION-DEFINED CHOICES", "Implementation-Defined Choices");
      Append_Section ("EXTENSIONS", "Extensions");
      Append_Section ("EXAMPLES", "Examples");
      Append_Section ("CONFORMANCE STATUS", "Conformance Status");
      Append_Section ("KNOWN LIMITATIONS", "Known Limitations");
      Append (Page, ".SH SEE ALSO" & Character'Val (10));
      Append (Page, Document_Path & Character'Val (10));
      if Trailing_Blank then
         Append (Page, Character'Val (10));
      end if;

      return To_String (Page);
   end Render_Manpage;

   function Command_Manpage (Index : Positive) return String is
     (Render_Manpage
        (Posix_Tools.Command_Inventory.Executable (Index),
         Posix_Tools.Command_Inventory.Documentation_Path (Index),
         Trailing_Blank => False));

   function Root_Manpage return String is
     (Render_Manpage ("posix-tools", "docs/commands/posix-tools.md", Trailing_Blank => True));
end Tooling_Support;
