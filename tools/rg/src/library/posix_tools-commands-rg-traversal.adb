with Ada.Exceptions;
with Ada.Real_Time;
with Ada.Streams;
with Posix_Tools.Commands.Helpers;
with Posix_Tools.Commands.Rg.Ignore;
with Posix_Tools.Host_Adapters.File_System;
with Posix_Tools.Rg_Arithmetic;
with Posix_Tools.Rg_Parallel;
with System.Multiprocessors;

package body Posix_Tools.Commands.Rg.Traversal is
   package File_System renames Posix_Tools.Host_Adapters.File_System;
   package Ignore renames Posix_Tools.Commands.Rg.Ignore;

   use type File_System.Entry_Kind;
   use type File_System.Entry_Identity;
   use type File_System.Listed_Kind;
   use type Posix_Tools.Commands.Rg.Diagnostics.Log_Level;
   use type Posix_Tools.Commands.Rg.Rendering.Result_Mode;
   use type Ada.Streams.Stream_Element_Offset;
   use type Ada.Calendar.Time;
   use type Ada.Real_Time.Time;

   Max_Pending_Bytes : constant Natural := 64 * 1024 * 1024;
   Max_Worker_Output_Bytes : constant Natural := 64 * 1024 * 1024;
   Max_Worker_Error_Bytes  : constant Natural := 4 * 1024 * 1024;
   List_Output_Chunk_Bytes : constant Natural := 64 * 1024;
   function Added (Left, Right : Natural) return Natural renames
     Posix_Tools.Rg_Arithmetic.Saturating_Add;

   function Never_Defer
     (Directory      : String;
      Relative       : String;
      Depth          : Natural;
      Parent_Ignored : Boolean) return Boolean
   is
      pragma Unreferenced (Directory, Relative, Depth, Parent_Ignored);
   begin
      return False;
   end Never_Defer;

   type Worker_Context is new Posix_Tools.Commands.Contexts.Context with record
      Output_Buffer : Ada.Strings.Unbounded.Unbounded_String;
      Error_Buffer  : Ada.Strings.Unbounded.Unbounded_String;
      Failed        : Boolean := False;
   end record;

   overriding procedure Put (Self : in out Worker_Context; Text : String);
   overriding procedure Put_Bytes
     (Self   : in out Worker_Context;
      Buffer : Ada.Streams.Stream_Element_Array;
      Last   : Ada.Streams.Stream_Element_Offset);
   overriding procedure Put_Error (Self : in out Worker_Context; Text : String);
   overriding procedure Put_Line (Self : in out Worker_Context; Text : String);
   overriding procedure Put_Error_Line (Self : in out Worker_Context; Text : String);
   overriding function Output_Failed (Self : Worker_Context) return Boolean;
   overriding procedure Mark_Output_Failure (Self : in out Worker_Context);

   procedure Put (Self : in out Worker_Context; Text : String) is
      use Ada.Strings.Unbounded;
   begin
      if Text'Length > Max_Worker_Output_Bytes
        - Natural'Min (Length (Self.Output_Buffer), Max_Worker_Output_Bytes)
      then
         Self.Failed := True;
      else
         Append (Self.Output_Buffer, Text);
      end if;
   end Put;

   procedure Put_Bytes
     (Self   : in out Worker_Context;
      Buffer : Ada.Streams.Stream_Element_Array;
      Last   : Ada.Streams.Stream_Element_Offset)
   is
      Text : String
        (1 .. (if Last < Buffer'First then 0 else Natural (Last - Buffer'First + 1)));
   begin
      for Index in Text'Range loop
         Text (Index) := Character'Val
           (Buffer (Buffer'First + Ada.Streams.Stream_Element_Offset (Index - 1)));
      end loop;
      Put (Self, Text);
   end Put_Bytes;

   procedure Put_Error (Self : in out Worker_Context; Text : String) is
      use Ada.Strings.Unbounded;
   begin
      if Text'Length > Max_Worker_Error_Bytes
        - Natural'Min (Length (Self.Error_Buffer), Max_Worker_Error_Bytes)
      then
         Self.Failed := True;
      else
         Append (Self.Error_Buffer, Text);
      end if;
   end Put_Error;

   procedure Put_Line (Self : in out Worker_Context; Text : String) is
   begin
      Put (Self, Text & ASCII.LF);
   end Put_Line;

   procedure Put_Error_Line (Self : in out Worker_Context; Text : String) is
   begin
      Put_Error (Self, Text & ASCII.LF);
   end Put_Error_Line;

   function Output_Failed (Self : Worker_Context) return Boolean is
     (Self.Failed);

   procedure Mark_Output_Failure (Self : in out Worker_Context) is
   begin
      Self.Failed := True;
   end Mark_Output_Failure;

   procedure Reset (Self : in out Worker_Context) is
      use Ada.Strings.Unbounded;
   begin
      Self.Output_Buffer := Null_Unbounded_String;
      Self.Error_Buffer := Null_Unbounded_String;
      Self.Failed := False;
   end Reset;

   function Is_Metadata_Sort (Order : Sort_Order) return Boolean is
     (Order in Modified_Ascending | Modified_Descending
       | Accessed_Ascending | Accessed_Descending
       | Created_Ascending | Created_Descending);

   function Effective_Worker_Count
     (Threads : Natural;
      Sort    : Sort_Order) return Positive
   is
      Requested : constant Natural :=
        (if Threads = 0
         then Natural'Min (6, Natural (System.Multiprocessors.Number_Of_CPUs))
         else Threads);
   begin
      return
        Posix_Tools.Rg_Parallel.Bounded_Worker_Count
          (Requested, Sorted => Sort /= Unsorted);
   end Effective_Worker_Count;

   procedure Add_File
     (Context        : in out Posix_Tools.Commands.Contexts.Context'Class;
      Files          : in out File_Set;
      Name           : String;
      Label          : String;
      Standard_Input : Boolean;
      Outcome        : in out Traversal_Outcome;
      Recursive      : Boolean := False)
   is
      Required : Natural := 0;
   begin
      if Files.Failed then
         Outcome.Input_Error := True;
      elsif Name'Length > Max_Pending_Bytes
        or else Label'Length > Max_Pending_Bytes - Name'Length
        or else Name'Length + Label'Length > Max_Pending_Bytes - Files.Bytes
      then
         if not Files.Failed then
            Posix_Tools.Commands.Rg.Diagnostics.Report_Error
              (Context, Posix_Tools.Commands.Rg.Diagnostics.Resource_Error,
               "sorted path set exceeds the 64 MiB limit",
               (others => True));
         end if;
         Files.Failed := True;
         Outcome.Input_Error := True;
      else
         Required := Name'Length + Label'Length;
         Files.Items.Append
           (File_Record'
              (Name           => Ada.Strings.Unbounded.To_Unbounded_String (Name),
               Label          => Ada.Strings.Unbounded.To_Unbounded_String (Label),
               Standard_Input => Standard_Input,
               Recursive      => Recursive,
               Sequence       => Natural (Files.Items.Length) + 1,
               others         => <>));
         Files.Bytes := Files.Bytes + Required;
      end if;
   end Add_File;

   function Ascending_Before (Left, Right : File_Record) return Boolean is
   begin
      if Left.Key_Available /= Right.Key_Available then
         return Left.Key_Available;
      elsif Left.Key_Available and then Left.Key /= Right.Key then
         return Left.Key < Right.Key;
      else
         return Left.Sequence < Right.Sequence;
      end if;
   end Ascending_Before;

   function Descending_Before (Left, Right : File_Record) return Boolean is
   begin
      if Left.Key_Available /= Right.Key_Available then
         return not Left.Key_Available;
      elsif Left.Key_Available and then Left.Key /= Right.Key then
         return Left.Key > Right.Key;
      else
         return Left.Sequence < Right.Sequence;
      end if;
   end Descending_Before;

   package Ascending_Sorting is new File_Vectors.Generic_Sorting
     ("<" => Ascending_Before);
   package Descending_Sorting is new File_Vectors.Generic_Sorting
     ("<" => Descending_Before);

   function File_Count (Files : File_Set) return Natural is
     (Natural (Files.Items.Length));

   function Files_Ready (Files : File_Set) return Boolean is (not Files.Failed);

   function File_Name (Files : File_Set; Index : Positive) return String is
      Item : constant File_Vectors.Constant_Reference_Type :=
        Files.Items.Constant_Reference (Index);
   begin
      return Ada.Strings.Unbounded.To_String (Item.Name);
   end File_Name;

   function File_Label (Files : File_Set; Index : Positive) return String is
      Item : constant File_Vectors.Constant_Reference_Type :=
        Files.Items.Constant_Reference (Index);
   begin
      return Ada.Strings.Unbounded.To_String (Item.Label);
   end File_Label;

   function File_Is_Recursive (Files : File_Set; Index : Positive) return Boolean is
     (Files.Items.Constant_Reference (Index).Recursive);

   generic
      with procedure Process_File
        (Context : in out Posix_Tools.Commands.Contexts.Context'Class;
         Name    : String;
         Label   : String;
         Outcome : in out Traversal_Outcome);
      with function Defer_Directory
        (Directory      : String;
         Relative       : String;
         Depth          : Natural;
         Parent_Ignored : Boolean) return Boolean;
      Need_File_Name : Boolean := True;
   procedure Walk_Tree
     (Context : in out Posix_Tools.Commands.Contexts.Context'Class;
      Root    : String;
      Options : Discovery_Options;
      Outcome : out Traversal_Outcome;
      Start_Directory      : String := "";
      Start_Relative       : String := "";
      Start_Depth          : Natural := 0;
      Start_Parent_Ignored : Boolean := False);

   procedure Walk_Tree
     (Context : in out Posix_Tools.Commands.Contexts.Context'Class;
      Root    : String;
      Options : Discovery_Options;
      Outcome : out Traversal_Outcome;
      Start_Directory      : String := "";
      Start_Relative       : String := "";
      Start_Depth          : Natural := 0;
      Start_Parent_Ignored : Boolean := False)
   is
      Policy : Ignore.Policy;

      type Directory_Key is record
         Identity  : File_System.Entry_Identity;
         Canonical : Ada.Strings.Unbounded.Unbounded_String;
         Label     : Ada.Strings.Unbounded.Unbounded_String;
      end record;

      package Directory_Key_Vectors is new Ada.Containers.Vectors
        (Index_Type   => Positive,
         Element_Type => Directory_Key);

      Ancestors : Directory_Key_Vectors.Vector;
      Root_Device : Long_Long_Integer := 0;
      Root_Device_Available : Boolean := False;

      type Pending_File is record
         Name  : Ada.Strings.Unbounded.Unbounded_String;
         Label : Ada.Strings.Unbounded.Unbounded_String;
      end record;

      package Pending_File_Vectors is new Ada.Containers.Vectors
        (Index_Type   => Positive,
         Element_Type => Pending_File);

      function Before (Left, Right : Pending_File) return Boolean;

      package Pending_File_Sorting is new Pending_File_Vectors.Generic_Sorting
        ("<" => Before);

      Pending       : Pending_File_Vectors.Vector;
      Pending_Bytes : Natural := 0;
      Collection_Failed : Boolean := False;

      function Before (Left, Right : Pending_File) return Boolean is
         use Ada.Strings.Unbounded;
      begin
         return Left.Label < Right.Label
           or else (Left.Label = Right.Label and then Left.Name < Right.Name);
      end Before;

      procedure Select_File (Name, Label : String);

      procedure Select_File (Name, Label : String) is
         Required : Natural := 0;
      begin
         if Posix_Tools.Commands.Rg.Diagnostics.Trace_Enabled (Options.Diagnostics) then
            Posix_Tools.Commands.Rg.Diagnostics.Trace
              (Context, Options.Diagnostics, "rg::walk", "selected " & Label);
         end if;
         if Options.Sort = Unsorted or else Is_Metadata_Sort (Options.Sort) then
            Process_File (Context, Name, Label, Outcome);
         elsif Name'Length > Max_Pending_Bytes
           or else Label'Length > Max_Pending_Bytes - Name'Length
           or else Name'Length + Label'Length > Max_Pending_Bytes - Pending_Bytes
         then
            Posix_Tools.Commands.Rg.Diagnostics.Report_Error
              (Context, Posix_Tools.Commands.Rg.Diagnostics.Resource_Error,
               "sorted path set exceeds the 64 MiB limit",
               (others => True));
            Outcome.Input_Error := True;
            Collection_Failed := True;
         else
            Required := Name'Length + Label'Length;
            Pending.Append
              (Pending_File'
                 (Name  => Ada.Strings.Unbounded.To_Unbounded_String (Name),
                  Label => Ada.Strings.Unbounded.To_Unbounded_String (Label)));
            Pending_Bytes := Pending_Bytes + Required;
         end if;
      end Select_File;

      function Key_For
        (Path    : String;
         Label   : String;
         Is_Link : Boolean) return Directory_Key;

      function Same_Directory (Left, Right : Directory_Key) return Boolean;

      function Key_For
        (Path    : String;
         Label   : String;
         Is_Link : Boolean) return Directory_Key
      is
         use Ada.Strings.Unbounded;
         Canonical : constant String := File_System.Real_Path (Path);
         Identity  : constant File_System.Entry_Identity :=
           (if Canonical /= ""
            then File_System.Entry_Identity_Of (Canonical)
            elsif not Is_Link
            then File_System.Entry_Identity_Of (Path)
            else (others => <>));
      begin
         return
           (Identity  => Identity,
            Canonical => To_Unbounded_String (Canonical),
            Label     => To_Unbounded_String (Label));
      end Key_For;

      function Same_Directory (Left, Right : Directory_Key) return Boolean is
         use Ada.Strings.Unbounded;
      begin
         if Left.Identity.Available and then Right.Identity.Available then
            return Left.Identity = Right.Identity;
         else
            return
              Length (Left.Canonical) > 0
              and then Left.Canonical = Right.Canonical;
         end if;
      end Same_Directory;

      procedure Walk
        (Directory          : String;
         Relative_Directory : String;
         Depth              : Natural;
         Parent_Ignored     : Boolean);

      procedure Walk
        (Directory          : String;
         Relative_Directory : String;
         Depth              : Natural;
         Parent_Ignored     : Boolean)
      is
         Loaded : Ignore.Load_Outcome;
         Listed : Boolean;
         Sources : Ignore.Source_Presence;
         Current_Key : constant Directory_Key :=
           (if Options.Follow_Links
            then Key_For
              (Directory,
               (if Relative_Directory = ""
                then Root
                else File_System.Child_Path (Root, Relative_Directory)),
               File_System.Is_Link (Directory))
            else (others => <>));

         procedure Inspect_Entry (Name : String; Kind : File_System.Listed_Kind);
         procedure Entries_Prepared (Entries_Known : Boolean);

         procedure Inspect_Entry (Name : String; Kind : File_System.Listed_Kind) is
            pragma Unreferenced (Kind);
         begin
            if Name = ".gitignore" then
               Sources.Gitignore := True;
            elsif Name = ".ignore" then
               Sources.Ignore := True;
            elsif Name = ".rgignore" then
               Sources.Rgignore := True;
            end if;
         end Inspect_Entry;

         procedure Entries_Prepared (Entries_Known : Boolean) is
         begin
            Sources.Known := Entries_Known;
            if Options.Use_Ignore then
               Ignore.Enter_Directory
                 (Policy,
                  Directory,
                  Relative_Directory,
                  Loaded,
                  Sources);
            else
               Loaded := (others => <>);
            end if;
            if Loaded.Sources_Loaded > 0 then
               Posix_Tools.Commands.Rg.Diagnostics.Debug
                 (Context,
                  Options.Diagnostics,
                  "rg::ignore",
                  "loaded" & Natural'Image (Loaded.Sources_Loaded)
                  & " ignore source(s) with" & Natural'Image (Loaded.Rules_Added)
                  & " rule(s) in " & Directory);
            end if;
            if Loaded.Had_Error then
               Posix_Tools.Commands.Rg.Diagnostics.Report_Error
                 (Context, Posix_Tools.Commands.Rg.Diagnostics.Ignore_Error,
                  "could not load an ignore file in "
                  & Posix_Tools.Commands.Helpers.Escape_Untrusted (Directory),
                  (Input_Messages => Options.Messages, Ignore_Messages => Options.Ignore_Messages));
               Outcome.Input_Error := True;
            end if;
         end Entries_Prepared;

         procedure Visit
           (Name : String;
            Kind : File_System.Listed_Kind;
            Stop : in out Boolean);

         procedure Visit
           (Name : String;
            Kind : File_System.Listed_Kind;
            Stop : in out Boolean)
         is
            function Entry_Path return String is
              (File_System.Child_Path (Directory, Name));

            Relative  : constant String :=
              (if Relative_Directory = ""
               then Name
               else File_System.Child_Path (Relative_Directory, Name));
            Label     : constant String :=
              (if Root = "." and then not Options.Prefix_Dot
               then Relative
               else File_System.Child_Path (Root, Relative));
            Actual    : File_System.Entry_Kind;
            Is_Link   : Boolean;
            Is_Dir    : Boolean;
            Is_File   : Boolean;
            Within_Size : Boolean := True;
         begin
            if (not Options.Include_Hidden
                and then Name'Length > 0
                and then Name (Name'First) = '.')
              or else
                (Name = ".git"
                 and then Options.Use_Ignore
                 and then Options.Use_Vcs_Ignore)
            then
               Posix_Tools.Commands.Rg.Diagnostics.Debug
                 (Context,
                  Options.Diagnostics,
                  "rg::walk",
                  "ignoring " & Label
                  & (if Name = ".git" then ": repository metadata" else ": hidden path"));
               return;
            end if;

            if Kind = File_System.Listed_Unknown then
               Actual := File_System.Entry_Kind_Of (Entry_Path);
               Is_Link := Actual = File_System.Entry_Link;
            else
               Is_Link := Kind = File_System.Listed_Link;
            end if;

            if Is_Link and then Options.Follow_Links then
               case File_System.Kind (Entry_Path) is
                  when File_System.Directory =>
                     Is_Dir := True;
                     Is_File := False;
                  when File_System.Ordinary_File =>
                     Is_Dir := False;
                     Is_File := True;
                  when File_System.Missing_File | File_System.Uninspectable_File =>
                     Posix_Tools.Commands.Rg.Diagnostics.Report_Error
                       (Context, Posix_Tools.Commands.Rg.Diagnostics.Input_Error,
                        "cannot follow "
                        & Posix_Tools.Commands.Helpers.Escape_Untrusted (Label),
                        (Input_Messages => Options.Messages, Ignore_Messages => Options.Ignore_Messages));
                     Outcome.Input_Error := True;
                     return;
                  when File_System.Special_File =>
                     Is_Dir := False;
                     Is_File := False;
               end case;
            elsif Is_Link then
               Is_Dir := False;
               Is_File := False;
            elsif Kind = File_System.Listed_Unknown then
               Is_Dir := Actual = File_System.Entry_Directory;
               Is_File := Actual = File_System.Entry_Regular;
            else
               Is_Dir := Kind = File_System.Listed_Directory;
               Is_File := Kind = File_System.Listed_Regular;
            end if;

            if Is_File and then Options.Max_File_Size < Long_Long_Integer'Last then
               declare
                  Status : constant File_System.Entry_Status :=
                    (if Is_Link
                     then File_System.File_Status_Of (Entry_Path)
                     else File_System.Entry_Status_Of (Entry_Path));
               begin
                  Within_Size :=
                    not Status.Available or else Status.Size <= Options.Max_File_Size;
               end;
            end if;

            declare
               Glob_Result : constant Posix_Tools.Commands.Rg.Globs.Decision :=
                 (if Posix_Tools.Commands.Rg.Globs.Is_Empty (Options.Glob_Policy)
                  then (others => <>)
                  else Posix_Tools.Commands.Rg.Globs.Evaluate
                    (Options.Glob_Policy, Relative, Is_Dir));
               Ignore_Result : constant Ignore.Decision :=
                 (if Options.Use_Ignore
                  then Ignore.Evaluate
                    (Policy,
                     Relative,
                     Is_Dir,
                     Parent_Ignored,
                     Posix_Tools.Commands.Rg.Diagnostics.Debug_Enabled
                       (Options.Diagnostics))
                  else (others => <>));
               Is_Selected : constant Boolean :=
                 (if Glob_Result.Has_Match
                  then Glob_Result.Is_Included
                  elsif Is_Dir
                  then not Ignore_Result.Is_Ignored
                  else
                    Posix_Tools.Commands.Rg.Globs.Selects_Unmatched_File
                      (Options.Glob_Policy)
                    and then not Ignore_Result.Is_Ignored);
               Type_Selected : constant Boolean :=
                 Posix_Tools.Commands.Rg.Types.Is_Empty (Options.Type_Policy)
                 or else not Is_File
                 or else Posix_Tools.Commands.Rg.Types.Selects
                   (Options.Type_Policy, Relative);
            begin
               if Is_Dir then
                  if Options.Max_Depth > 0
                    and then Depth < Options.Max_Depth - 1
                    and then Is_Selected
                  then
                     declare
                        use Ada.Strings.Unbounded;
                        Full_Name : constant String := Entry_Path;
                        Candidate : constant Directory_Key :=
                          (if Options.Follow_Links
                           then Key_For (Full_Name, Label, Is_Link)
                           else (others => <>));
                        Loop_At   : Natural := 0;
                        Child_Device : Long_Long_Integer := 0;
                        Child_Device_Available : Boolean := False;
                        May_Descend : Boolean := True;
                     begin
                        if Options.One_File_System then
                           Child_Device := File_System.Device_Id (Full_Name, Child_Device_Available);
                           if not Child_Device_Available then
                              Posix_Tools.Commands.Rg.Diagnostics.Report_Error
                                (Context, Posix_Tools.Commands.Rg.Diagnostics.Input_Error,
                                 "cannot determine file system for "
                                 & Posix_Tools.Commands.Helpers.Escape_Untrusted (Label),
                                 (Input_Messages => Options.Messages, Ignore_Messages => Options.Ignore_Messages));
                              Outcome.Input_Error := True;
                              May_Descend := False;
                           elsif Child_Device /= Root_Device then
                              May_Descend := False;
                              Posix_Tools.Commands.Rg.Diagnostics.Debug
                                (Context,
                                 Options.Diagnostics,
                                 "rg::walk",
                                 "ignoring " & Label & ": different file system");
                           end if;
                        end if;

                        if Options.Follow_Links then
                           for Index in Ancestors.First_Index .. Ancestors.Last_Index loop
                              if Same_Directory (Candidate, Ancestors.Element (Index)) then
                                 Loop_At := Index;
                                 exit;
                              end if;
                           end loop;
                        end if;

                        if not May_Descend then
                           null;
                        elsif Loop_At /= 0 then
                           Posix_Tools.Commands.Rg.Diagnostics.Report_Error
                             (Context, Posix_Tools.Commands.Rg.Diagnostics.Input_Error,
                              "File system loop found: "
                              & Posix_Tools.Commands.Helpers.Escape_Untrusted (Label)
                              & " points to an ancestor "
                              & Posix_Tools.Commands.Helpers.Escape_Untrusted
                                (To_String (Ancestors.Element (Loop_At).Label)),
                              (Input_Messages => Options.Messages, Ignore_Messages => Options.Ignore_Messages));
                           Outcome.Input_Error := True;
                        elsif Is_Link
                          and then not Candidate.Identity.Available
                          and then Length (Candidate.Canonical) = 0
                        then
                           Posix_Tools.Commands.Rg.Diagnostics.Report_Error
                             (Context, Posix_Tools.Commands.Rg.Diagnostics.Input_Error,
                              "cannot safely follow "
                              & Posix_Tools.Commands.Helpers.Escape_Untrusted (Label),
                              (Input_Messages => Options.Messages, Ignore_Messages => Options.Ignore_Messages));
                           Outcome.Input_Error := True;
                        elsif Defer_Directory
                          (Full_Name,
                           Relative,
                           Depth + 1,
                           Ignore_Result.Is_Ignored)
                        then
                           null;
                        else
                           if Posix_Tools.Commands.Rg.Diagnostics.Trace_Enabled (Options.Diagnostics) then
                              Posix_Tools.Commands.Rg.Diagnostics.Trace
                                (Context, Options.Diagnostics, "rg::walk", "descending into " & Label);
                           end if;
                           Walk
                             (Full_Name,
                              Relative,
                              Depth + 1,
                              Ignore_Result.Is_Ignored);
                        end if;
                     end;
                  elsif not Is_Selected then
                     if Glob_Result.Has_Match then
                        Posix_Tools.Commands.Rg.Diagnostics.Debug
                          (Context, Options.Diagnostics, "rg::walk", "ignoring " & Label & ": glob override");
                     elsif Ignore_Result.Is_Ignored then
                        Posix_Tools.Commands.Rg.Diagnostics.Debug
                          (Context,
                           Options.Diagnostics,
                           "rg::ignore",
                           "ignoring " & Label & ": matched "
                           & Ada.Strings.Unbounded.To_String (Ignore_Result.Match.Pattern)
                           & " in "
                           & Ada.Strings.Unbounded.To_String (Ignore_Result.Match.Source_Path)
                           & ":" & Natural'Image (Ignore_Result.Match.Source_Line));
                     end if;
                  elsif Options.Max_Depth = 0 or else Depth >= Options.Max_Depth - 1 then
                     Posix_Tools.Commands.Rg.Diagnostics.Debug
                       (Context, Options.Diagnostics, "rg::walk", "ignoring " & Label & ": maximum depth reached");
                  end if;
               elsif Is_File
                 and then Is_Selected
                 and then Within_Size
                 and then Type_Selected
               then
                  Select_File
                    ((if Need_File_Name then Entry_Path else ""), Label);
               elsif Is_File and then not Is_Selected then
                  if Glob_Result.Has_Match then
                     Posix_Tools.Commands.Rg.Diagnostics.Debug
                       (Context, Options.Diagnostics, "rg::walk", "ignoring " & Label & ": glob override");
                  elsif Ignore_Result.Is_Ignored then
                     Posix_Tools.Commands.Rg.Diagnostics.Debug
                       (Context,
                        Options.Diagnostics,
                        "rg::ignore",
                        "ignoring " & Label & ": matched "
                        & Ada.Strings.Unbounded.To_String (Ignore_Result.Match.Pattern)
                        & " in " & Ada.Strings.Unbounded.To_String (Ignore_Result.Match.Source_Path)
                        & ":" & Natural'Image (Ignore_Result.Match.Source_Line));
                  end if;
               elsif Is_File and then not Within_Size then
                  Posix_Tools.Commands.Rg.Diagnostics.Debug
                    (Context, Options.Diagnostics, "rg::walk", "ignoring " & Label & ": file is too large");
               elsif Is_File and then not Type_Selected then
                  Posix_Tools.Commands.Rg.Diagnostics.Debug
                    (Context, Options.Diagnostics, "rg::walk", "ignoring " & Label & ": file type filter");
               else
                  Posix_Tools.Commands.Rg.Diagnostics.Debug
                    (Context, Options.Diagnostics, "rg::walk", "ignoring " & Label & ": unsupported file type");
               end if;
            end;

            Stop := Collection_Failed
              or else Context.Output_Failed
              or else Outcome.Match_Error
              or else Outcome.Stop_All;
         end Visit;

         procedure List is new File_System.For_Each_Prepared_Listed_Entry
           (Prepare  => Inspect_Entry,
            Prepared => Entries_Prepared,
            Action   => Visit);
      begin
         if Posix_Tools.Commands.Rg.Diagnostics.Trace_Enabled (Options.Diagnostics) then
            Posix_Tools.Commands.Rg.Diagnostics.Trace
              (Context,
               Options.Diagnostics,
               "rg::walk",
               "reading directory "
               & (if Relative_Directory = "" then Root else File_System.Child_Path (Root, Relative_Directory)));
         end if;
         if Options.Follow_Links then
            Ancestors.Append (Current_Key);
         end if;
         if Depth < Options.Max_Depth and then not Context.Output_Failed then
            List (Directory, Listed);
            if not Listed then
               Posix_Tools.Commands.Rg.Diagnostics.Report_Error
                 (Context, Posix_Tools.Commands.Rg.Diagnostics.Input_Error,
                  "cannot read directory "
                  & Posix_Tools.Commands.Helpers.Escape_Untrusted (Directory),
                  (Input_Messages => Options.Messages, Ignore_Messages => Options.Ignore_Messages));
               Outcome.Input_Error := True;
            end if;
         end if;
         if Options.Follow_Links then
            Ancestors.Delete_Last;
         end if;
      end Walk;
   begin
      Outcome := (others => <>);
      Posix_Tools.Commands.Rg.Diagnostics.Debug
        (Context, Options.Diagnostics, "rg::walk", "search root " & Root);
      if Options.One_File_System then
         Root_Device := File_System.Device_Id (Root, Root_Device_Available);
         if not Root_Device_Available then
            Posix_Tools.Commands.Rg.Diagnostics.Report_Error
              (Context, Posix_Tools.Commands.Rg.Diagnostics.Input_Error,
               "cannot determine file system for "
               & Posix_Tools.Commands.Helpers.Escape_Untrusted (Root),
               (Input_Messages => Options.Messages, Ignore_Messages => Options.Ignore_Messages));
            Outcome.Input_Error := True;
            return;
         end if;
      end if;
      if Options.Use_Ignore then
         Ignore.Initialize
           (Policy,
            Root,
            Case_Insensitive => Options.Ignore_Case_Insensitive,
            Use_Gitignore => Options.Use_Vcs_Ignore,
            Use_Ignore    => Options.Use_Dot_Ignore,
            Use_Rgignore  => Options.Use_Dot_Ignore,
            Use_Parent    => Options.Use_Parent_Ignore,
            Use_Global    => Options.Use_Global_Ignore,
            Use_Repo_Exclude => Options.Use_Repository_Exclude,
            Require_Git   => Options.Require_Git,
            Repository_Anchor => Context.Physical_Current_Directory);
         for Path of Options.Ignore_Files loop
            declare
               Loaded : Ignore.Load_Outcome;
            begin
               Ignore.Add_Explicit_File (Policy, Path, Loaded);
               if Loaded.Had_Error then
                  Posix_Tools.Commands.Rg.Diagnostics.Report_Error
                    (Context, Posix_Tools.Commands.Rg.Diagnostics.Ignore_Error,
                     "cannot read ignore file "
                     & Posix_Tools.Commands.Helpers.Escape_Untrusted (Path),
                     (Input_Messages => Options.Messages, Ignore_Messages => Options.Ignore_Messages));
                  Outcome.Input_Error := True;
               end if;
            end;
         end loop;
      end if;
      if Start_Directory'Length = 0 then
         Walk (Root, "", 0, False);
      else
         --  A partitioned subtree needs the root's rules in its worker-local
         --  policy before it enters the deferred child directory.  The root
         --  walk already reported its load outcome, so this preload is quiet.
         if Options.Use_Ignore then
            declare
               Preload : Ignore.Load_Outcome;
            begin
               Ignore.Enter_Directory (Policy, Root, "", Preload);
            end;
         end if;
         Walk
           (Start_Directory,
            Start_Relative,
            Start_Depth,
            Start_Parent_Ignored);
      end if;

      if Options.Sort in Path_Ascending | Path_Descending
        and then not Collection_Failed
        and then not Pending.Is_Empty
      then
         Pending_File_Sorting.Sort (Pending);
         if Options.Sort = Path_Ascending then
            for Item of Pending loop
               Process_File
                 (Context,
                  Ada.Strings.Unbounded.To_String (Item.Name),
                  Ada.Strings.Unbounded.To_String (Item.Label),
                  Outcome);
               exit when Context.Output_Failed or else Outcome.Match_Error or else Outcome.Stop_All;
            end loop;
         else
            for Index in reverse Pending.First_Index .. Pending.Last_Index loop
               declare
                  Item : constant Pending_File := Pending.Element (Index);
               begin
                  Process_File
                    (Context,
                     Ada.Strings.Unbounded.To_String (Item.Name),
                     Ada.Strings.Unbounded.To_String (Item.Label),
                     Outcome);
               end;
               exit when Context.Output_Failed or else Outcome.Match_Error or else Outcome.Stop_All;
            end loop;
         end if;
      end if;
      Outcome.Output_Error := Outcome.Output_Error or else Context.Output_Failed;
   end Walk_Tree;

   procedure Collect_Tree
     (Context : in out Posix_Tools.Commands.Contexts.Context'Class;
      Root    : String;
      Options : Discovery_Options;
      Files   : in out File_Set;
      Outcome : out Traversal_Outcome)
   is
      procedure Collect
        (Collect_Context : in out Posix_Tools.Commands.Contexts.Context'Class;
         Name            : String;
         Label           : String;
         Tree_Outcome    : in out Traversal_Outcome);

      procedure Collect
        (Collect_Context : in out Posix_Tools.Commands.Contexts.Context'Class;
         Name            : String;
         Label           : String;
         Tree_Outcome    : in out Traversal_Outcome) is
      begin
         Add_File
           (Collect_Context,
            Files,
            Name,
            Label,
            Standard_Input => False,
            Outcome        => Tree_Outcome,
            Recursive      => True);
      end Collect;

      procedure Walk is new Walk_Tree (Collect, Never_Defer);
      Effective : Discovery_Options := Options;
   begin
      Effective.Sort := Unsorted;
      Walk (Context, Root, Effective, Outcome);
   end Collect_Tree;

   procedure Collect_Tree_Parallel
     (Context      : in out Posix_Tools.Commands.Contexts.Context'Class;
      Root         : String;
      Options      : Discovery_Options;
      Worker_Count : Positive;
      Files        : in out File_Set;
      Outcome      : out Traversal_Outcome)
   is
      use Ada.Strings.Unbounded;

      type Directory_Job is record
         Directory      : Unbounded_String;
         Relative       : Unbounded_String;
         Depth          : Natural := 0;
         Parent_Ignored : Boolean := False;
      end record;

      package Directory_Job_Vectors is new Ada.Containers.Vectors
        (Index_Type   => Positive,
         Element_Type => Directory_Job);

      Jobs      : Directory_Job_Vectors.Vector;
      Job_Bytes : Natural := 0;

      procedure Collect_Root_File
        (Collect_Context : in out Posix_Tools.Commands.Contexts.Context'Class;
         Name            : String;
         Label           : String;
         Tree_Outcome    : in out Traversal_Outcome);

      function Defer_Top_Level
        (Directory      : String;
         Relative       : String;
         Depth          : Natural;
         Parent_Ignored : Boolean) return Boolean;

      procedure Collect_Root_File
        (Collect_Context : in out Posix_Tools.Commands.Contexts.Context'Class;
         Name            : String;
         Label           : String;
         Tree_Outcome    : in out Traversal_Outcome) is
      begin
         Add_File
           (Collect_Context,
            Files,
            Name,
            Label,
            Standard_Input => False,
            Outcome        => Tree_Outcome,
            Recursive      => True);
      end Collect_Root_File;

      function Defer_Top_Level
        (Directory      : String;
         Relative       : String;
         Depth          : Natural;
         Parent_Ignored : Boolean) return Boolean
      is
         Required : constant Natural := Directory'Length + Relative'Length;
      begin
         if Depth /= 1
           or else Required > Max_Pending_Bytes
           or else Required > Max_Pending_Bytes - Job_Bytes
         then
            return False;
         end if;

         Jobs.Append
           (Directory_Job'
              (Directory      => To_Unbounded_String (Directory),
               Relative       => To_Unbounded_String (Relative),
               Depth          => Depth,
               Parent_Ignored => Parent_Ignored));
         Job_Bytes := Job_Bytes + Required;
         return True;
      end Defer_Top_Level;

      procedure Partition_Walk is new Walk_Tree
        (Collect_Root_File, Defer_Top_Level);

      Effective        : Discovery_Options := Options;
      Partition_Result : Traversal_Outcome;
   begin
      Effective.Sort := Unsorted;
      Partition_Walk (Context, Root, Effective, Partition_Result);
      Outcome := Partition_Result;

      if Jobs.Is_Empty or else Files.Failed or else Context.Output_Failed then
         return;
      end if;

      declare
         Job_Count       : constant Positive := Positive (Jobs.Length);
         Effective_Count : constant Positive := Positive'Min (Worker_Count, Job_Count);

         type Outcome_Array is array (Positive range <>) of Traversal_Outcome;
         type Text_Array is array (Positive range <>) of Unbounded_String;
         type Boolean_Array is array (Positive range <>) of Boolean;
         type Worker_Context_Array is array (Positive range <>) of Worker_Context;

         Job_Results : Outcome_Array (1 .. Job_Count) := [others => (others => <>)];
         Job_Output  : Text_Array (1 .. Job_Count);
         Job_Error   : Text_Array (1 .. Job_Count);
         Job_Failed  : Boolean_Array (1 .. Job_Count) := [others => False];
         Contexts    : Worker_Context_Array (1 .. Effective_Count);

         protected File_Sink is
            procedure Add
              (Name     : String;
               Label    : String;
               Accepted : out Boolean);
         end File_Sink;

         protected body File_Sink is
            procedure Add
              (Name     : String;
               Label    : String;
               Accepted : out Boolean)
            is
               Required : constant Natural := Name'Length + Label'Length;
            begin
               Accepted := False;
               if Files.Failed
                 or else Name'Length > Max_Pending_Bytes
                 or else Label'Length > Max_Pending_Bytes - Name'Length
                 or else Required > Max_Pending_Bytes - Files.Bytes
               then
                  Files.Failed := True;
                  return;
               end if;

               Files.Items.Append
                 (File_Record'
                    (Name           => To_Unbounded_String (Name),
                     Label          => To_Unbounded_String (Label),
                     Standard_Input => False,
                     Recursive      => True,
                     Sequence       => Natural (Files.Items.Length) + 1,
                     others         => <>));
               Files.Bytes := Files.Bytes + Required;
               Accepted := True;
            end Add;
         end File_Sink;

         protected Work_Queue is
            procedure Take (Index : out Natural);
         private
            State : Posix_Tools.Rg_Parallel.Queue_State :=
              Posix_Tools.Rg_Parallel.Create (Job_Count);
         end Work_Queue;

         protected body Work_Queue is
            procedure Take (Index : out Natural) is
               Available : Boolean;
            begin
               Posix_Tools.Rg_Parallel.Take (State, Index, Available);
               if not Available then
                  Index := 0;
               end if;
            end Take;
         end Work_Queue;

         procedure Collect_Subtree_File
           (Collect_Context : in out Posix_Tools.Commands.Contexts.Context'Class;
            Name            : String;
            Label           : String;
            Tree_Outcome    : in out Traversal_Outcome)
         is
            pragma Unreferenced (Collect_Context);
            Accepted : Boolean;
         begin
            File_Sink.Add (Name, Label, Accepted);
            if not Accepted then
               Tree_Outcome.Input_Error := True;
            end if;
         end Collect_Subtree_File;

         procedure Subtree_Walk is new Walk_Tree
           (Collect_Subtree_File, Never_Defer);

         task type Worker is
            entry Start (Identity : Positive);
         end Worker;

         task body Worker is
            Worker_Id : Positive := 1;
            Index     : Natural;
         begin
            accept Start (Identity : Positive) do
               Worker_Id := Identity;
            end Start;

            loop
               Work_Queue.Take (Index);
               exit when Index = 0;
               declare
                  Local_Context : Worker_Context renames Contexts (Worker_Id);
                  Job           : constant Directory_Job := Jobs.Element (Index);
               begin
                  Reset (Local_Context);
                  Subtree_Walk
                    (Context              => Local_Context,
                     Root                 => Root,
                     Options              => Effective,
                     Outcome              => Job_Results (Index),
                     Start_Directory      => To_String (Job.Directory),
                     Start_Relative       => To_String (Job.Relative),
                     Start_Depth          => Job.Depth,
                     Start_Parent_Ignored => Job.Parent_Ignored);
                  Job_Output (Index) := Local_Context.Output_Buffer;
                  Job_Error (Index) := Local_Context.Error_Buffer;
                  Job_Failed (Index) := Local_Context.Failed;
               exception
                  when Occurrence : others =>
                     --  Intentional terminal exception barrier
                     --  An exception must not escape an Ada task: preserve it as the
                     --  subtree's diagnostic and aggregate input-error state.
                     Job_Results (Index).Input_Error := True;
                     Job_Error (Index) := To_Unbounded_String
                       ("rg: worker failed while discovering "
                        & To_String (Jobs.Element (Index).Relative)
                        & ": " & Ada.Exceptions.Exception_Message (Occurrence)
                        & ASCII.LF);
               end;
            end loop;
         end Worker;

         procedure Merge (Source : Traversal_Outcome) is
         begin
            Outcome.Had_Match := Outcome.Had_Match or else Source.Had_Match;
            Outcome.Had_Result := Outcome.Had_Result or else Source.Had_Result;
            Outcome.Stop_All := Outcome.Stop_All or else Source.Stop_All;
            Outcome.Input_Error := Outcome.Input_Error or else Source.Input_Error;
            Outcome.Match_Error := Outcome.Match_Error or else Source.Match_Error;
            Outcome.Output_Error := Outcome.Output_Error or else Source.Output_Error;
            Outcome.Match_Count := Added (Outcome.Match_Count, Source.Match_Count);
            Outcome.Matched_Lines := Added (Outcome.Matched_Lines, Source.Matched_Lines);
            Outcome.Files_With_Matches := Added
              (Outcome.Files_With_Matches, Source.Files_With_Matches);
            Outcome.Files_Searched := Added (Outcome.Files_Searched, Source.Files_Searched);
            Outcome.Bytes_Searched := Added (Outcome.Bytes_Searched, Source.Bytes_Searched);
            Outcome.Bytes_Printed := Added (Outcome.Bytes_Printed, Source.Bytes_Printed);
            Outcome.Search_Time := Outcome.Search_Time + Source.Search_Time;
         end Merge;
      begin
         declare
            Workers : array (1 .. Effective_Count) of Worker;
         begin
            for Index in Workers'Range loop
               Workers (Index).Start (Index);
            end loop;
         end;

         for Job_Index in 1 .. Job_Count loop
            if Length (Job_Output (Job_Index)) > 0 then
               Context.Put (To_String (Job_Output (Job_Index)));
            end if;
            if Length (Job_Error (Job_Index)) > 0 then
               Context.Put_Error (To_String (Job_Error (Job_Index)));
            end if;
            if Job_Failed (Job_Index) then
               Outcome.Output_Error := True;
            end if;
            Merge (Job_Results (Job_Index));

            exit when Files.Failed or else Context.Output_Failed;
         end loop;

         if Files.Failed then
            Posix_Tools.Commands.Rg.Diagnostics.Report_Error
              (Context, Posix_Tools.Commands.Rg.Diagnostics.Resource_Error,
               "sorted path set exceeds the 64 MiB limit",
               (others => True));
            Outcome.Input_Error := True;
         end if;
      end;
   end Collect_Tree_Parallel;

   procedure Sort_Files
     (Context : in out Posix_Tools.Commands.Contexts.Context'Class;
      Files   : in out File_Set;
      Order   : Sort_Order;
      Outcome : in out Traversal_Outcome;
      Messages : Boolean := True)
   is
      function Key_Name return String;

      function Key_Name return String is
      begin
         case Order is
            when Modified_Ascending | Modified_Descending =>
               return "modification";
            when Accessed_Ascending | Accessed_Descending =>
               return "access";
            when Created_Ascending | Created_Descending =>
               return "creation";
            when others =>
               return "metadata";
         end case;
      end Key_Name;
   begin
      if Files.Failed or else not Is_Metadata_Sort (Order) then
         return;
      end if;

      for Index in Files.Items.First_Index .. Files.Items.Last_Index loop
         declare
            Item      : File_Record := Files.Items.Element (Index);
            Available : Boolean := False;
         begin
            if Item.Standard_Input then
               null;
            else
               case Order is
                  when Modified_Ascending | Modified_Descending =>
                     Available := File_System.Modification_Time
                       (Ada.Strings.Unbounded.To_String (Item.Name), Item.Key);
                  when Accessed_Ascending | Accessed_Descending =>
                     Available := File_System.Access_Time
                       (Ada.Strings.Unbounded.To_String (Item.Name), Item.Key);
                  when Created_Ascending | Created_Descending =>
                     declare
                        Name : constant String := Ada.Strings.Unbounded.To_String (Item.Name);
                        Resolved : constant String :=
                          (if File_System.Is_Link (Name)
                           then File_System.Real_Path (Name)
                           else Name);
                     begin
                        Available := Resolved /= ""
                          and then File_System.Creation_Time (Resolved, Item.Key);
                     end;
                  when others =>
                     null;
               end case;

               if not Available then
                  Posix_Tools.Commands.Rg.Diagnostics.Report_Error
                    (Context, Posix_Tools.Commands.Rg.Diagnostics.Input_Error,
                     "cannot read " & Key_Name & " time for "
                     & Posix_Tools.Commands.Helpers.Escape_Untrusted
                       (Ada.Strings.Unbounded.To_String (Item.Label)),
                     (Input_Messages => Messages, Ignore_Messages => True));
                  Files.Failed := True;
                  Outcome.Input_Error := True;
               end if;
            end if;
            Item.Key_Available := Available;
            Files.Items.Replace_Element (Index, Item);
         end;
      end loop;

      if not Files.Failed then
         case Order is
            when Modified_Ascending | Accessed_Ascending | Created_Ascending =>
               Ascending_Sorting.Sort (Files.Items);
            when Modified_Descending | Accessed_Descending | Created_Descending =>
               Descending_Sorting.Sort (Files.Items);
            when others =>
               null;
         end case;
      end if;
   end Sort_Files;

   procedure Search_Core
     (Context  : in out Posix_Tools.Commands.Contexts.Context'Class;
      Root     : String;
      Provided_Files : File_Set;
      Files_Provided : Boolean;
      Patterns : Posix_Tools.Commands.Rg.Patterns.Compiled_Pattern_Array;
      Options  : Traversal_Options;
      Outcome  : out Traversal_Outcome)
   is
      function Uses_Cheap_File_Probe return Boolean;

      function Uses_Cheap_File_Probe return Boolean is
         Terminator : constant Character :=
           (if Options.Search.Null_Data then ASCII.NUL else ASCII.LF);
      begin
         if Options.Threads /= 0
           or else Options.Search.Mode /= Posix_Tools.Commands.Rg.Rendering.Files_With_Matches
           or else Options.Search.Collect_Statistics
           or else Patterns'Length = 0
         then
            return False;
         end if;
         for Pattern of Patterns loop
            if not Posix_Tools.Commands.Rg.Patterns.Literal_Occurrence_Is_Match
              (Pattern, Terminator)
            then
               return False;
            end if;
         end loop;
         return True;
      end Uses_Cheap_File_Probe;

      procedure Search_File
        (Search_Context : in out Posix_Tools.Commands.Contexts.Context'Class;
         Name           : String;
         Label          : String;
         Tree_Outcome   : in out Traversal_Outcome);

      procedure Search_File
        (Search_Context : in out Posix_Tools.Commands.Contexts.Context'Class;
         Name           : String;
         Label          : String;
         Tree_Outcome   : in out Traversal_Outcome)
      is
         Result : Posix_Tools.Commands.Rg.Search.Search_Outcome;
         Search_Options : Posix_Tools.Commands.Rg.Search.Execution_Options := Options.Search;
         Started : constant Ada.Real_Time.Time := Ada.Real_Time.Clock;
      begin
         Search_Options.Separate_First_Group :=
           Search_Options.Separate_First_Group or else Tree_Outcome.Had_Result;
         Posix_Tools.Commands.Rg.Search.Search_Source
           (Context     => Search_Context,
            Name        => Name,
            Label       => Label,
            Options     => Search_Options,
            Patterns    => Patterns,
            Outcome     => Result);
         Tree_Outcome.Had_Match := Tree_Outcome.Had_Match or else Result.Had_Match;
         Tree_Outcome.Had_Result := Tree_Outcome.Had_Result or else Result.Had_Result;
         Tree_Outcome.Stop_All := Tree_Outcome.Stop_All or else Result.Stop_All;
         Tree_Outcome.Input_Error := Tree_Outcome.Input_Error or else Result.Input_Error;
         Tree_Outcome.Match_Error := Tree_Outcome.Match_Error or else Result.Match_Error;
         Tree_Outcome.Output_Error := Tree_Outcome.Output_Error or else Result.Output_Error;
         Tree_Outcome.Match_Count := Added (Tree_Outcome.Match_Count, Result.Match_Count);
         Tree_Outcome.Matched_Lines := Added (Tree_Outcome.Matched_Lines, Result.Matched_Lines);
         if Result.Had_Match then
            Tree_Outcome.Files_With_Matches := Added (Tree_Outcome.Files_With_Matches, 1);
         end if;
         if Result.Was_Searched then
            Tree_Outcome.Files_Searched := Added (Tree_Outcome.Files_Searched, 1);
         end if;
         Tree_Outcome.Bytes_Searched := Added (Tree_Outcome.Bytes_Searched, Result.Bytes_Searched);
         Tree_Outcome.Bytes_Printed := Added (Tree_Outcome.Bytes_Printed, Result.Bytes_Printed);
         Tree_Outcome.Search_Time := Tree_Outcome.Search_Time
           + Ada.Real_Time.To_Duration (Ada.Real_Time.Clock - Started);
      end Search_File;

      procedure Walk is new Walk_Tree (Search_File, Never_Defer);

      procedure Search_Parallel
        (Files          : File_Set;
         Worker_Count   : Positive;
         Search_Outcome : out Traversal_Outcome);

      procedure Search_Parallel
        (Files          : File_Set;
         Worker_Count   : Positive;
         Search_Outcome : out Traversal_Outcome)
      is
         use Ada.Strings.Unbounded;
         use type Posix_Tools.Commands.Rg.Search.Binary_Policy;

         type Completion_Array is array (Positive range <>) of Boolean;
         type Text_Array is array (Positive range <>) of Unbounded_String;
         type Search_Result_Array is array (Positive range <>) of
           Posix_Tools.Commands.Rg.Search.Search_Outcome;
         type Duration_Array is array (Positive range <>) of Duration;
         Job_Count : constant Positive := File_Count (Files);
         Work_Batch_Size : constant Positive := 8;
         Completion_Window : constant Positive := Positive'Min (1_024, Job_Count);
         Cancelled_Flag : Boolean := False with Atomic;

         procedure Merge_Search_Result
           (Target  : in out Traversal_Outcome;
            Source  : Posix_Tools.Commands.Rg.Search.Search_Outcome;
            Elapsed : Duration);
         procedure Merge_Traversal_Result
           (Target : in out Traversal_Outcome;
            Source : Traversal_Outcome);

         procedure Merge_Search_Result
           (Target  : in out Traversal_Outcome;
            Source  : Posix_Tools.Commands.Rg.Search.Search_Outcome;
            Elapsed : Duration)
         is
         begin
            Target.Had_Match := Target.Had_Match or else Source.Had_Match;
            Target.Had_Result := Target.Had_Result or else Source.Had_Result;
            Target.Stop_All := Target.Stop_All or else Source.Stop_All;
            Target.Input_Error := Target.Input_Error or else Source.Input_Error;
            Target.Match_Error := Target.Match_Error or else Source.Match_Error;
            Target.Output_Error := Target.Output_Error or else Source.Output_Error;
            Target.Match_Count := Added (Target.Match_Count, Source.Match_Count);
            Target.Matched_Lines := Added (Target.Matched_Lines, Source.Matched_Lines);
            if Source.Had_Match then
               Target.Files_With_Matches := Added (Target.Files_With_Matches, 1);
            end if;
            if Source.Was_Searched then
               Target.Files_Searched := Added (Target.Files_Searched, 1);
            end if;
            Target.Bytes_Searched := Added (Target.Bytes_Searched, Source.Bytes_Searched);
            Target.Bytes_Printed := Added (Target.Bytes_Printed, Source.Bytes_Printed);
            Target.Search_Time := Target.Search_Time + Elapsed;
         end Merge_Search_Result;

         procedure Merge_Traversal_Result
           (Target : in out Traversal_Outcome;
            Source : Traversal_Outcome)
         is
         begin
            Target.Had_Match := Target.Had_Match or else Source.Had_Match;
            Target.Had_Result := Target.Had_Result or else Source.Had_Result;
            Target.Stop_All := Target.Stop_All or else Source.Stop_All;
            Target.Input_Error := Target.Input_Error or else Source.Input_Error;
            Target.Match_Error := Target.Match_Error or else Source.Match_Error;
            Target.Output_Error := Target.Output_Error or else Source.Output_Error;
            Target.Match_Count := Added (Target.Match_Count, Source.Match_Count);
            Target.Matched_Lines := Added (Target.Matched_Lines, Source.Matched_Lines);
            Target.Files_With_Matches := Added
              (Target.Files_With_Matches, Source.Files_With_Matches);
            Target.Files_Searched := Added (Target.Files_Searched, Source.Files_Searched);
            Target.Bytes_Searched := Added (Target.Bytes_Searched, Source.Bytes_Searched);
            Target.Bytes_Printed := Added (Target.Bytes_Printed, Source.Bytes_Printed);
            Target.Search_Time := Target.Search_Time + Source.Search_Time;
         end Merge_Traversal_Result;

         protected Work_Queue is
            entry Take
              (First_Index : out Natural;
               Last_Index  : out Natural;
               Available   : out Boolean);
            procedure Release (Count : Natural);
            procedure Cancel;
         private
            State : Posix_Tools.Rg_Parallel.Queue_State :=
              Posix_Tools.Rg_Parallel.Create (Job_Count);
            Outstanding : Natural := 0;
            Stopped     : Boolean := False;
         end Work_Queue;

         protected body Work_Queue is
            entry Take
              (First_Index : out Natural;
               Last_Index  : out Natural;
               Available   : out Boolean)
              when Stopped or else Outstanding < Completion_Window
            is
               Index : Natural;
               Limit : constant Natural :=
                 Natural'Min (Work_Batch_Size, Completion_Window - Outstanding);
            begin
               First_Index := 0;
               Last_Index := 0;
               Available := False;
               if not Stopped then
                  for Count in 1 .. Limit loop
                     pragma Unreferenced (Count);
                     Posix_Tools.Rg_Parallel.Take (State, Index, Available);
                     exit when not Available;
                     if First_Index = 0 then
                        First_Index := Index;
                     end if;
                     Last_Index := Index;
                  end loop;
                  Available := First_Index /= 0;
                  if Available then
                     Outstanding := Outstanding + Last_Index - First_Index + 1;
                  end if;
               end if;
            end Take;

            procedure Release (Count : Natural) is
            begin
               Outstanding := Outstanding - Natural'Min (Outstanding, Count);
            end Release;

            procedure Cancel is
            begin
               Stopped := True;
            end Cancel;
         end Work_Queue;

         protected Output_Sink is
            procedure Submit
              (Index        : Positive;
               Output_Text  : String;
               Error_Text   : String;
               Result       : Posix_Tools.Commands.Rg.Search.Search_Outcome;
               Elapsed      : Duration;
               Buffer_Failed : Boolean;
               Released      : out Natural);
            procedure Submit_Empty
              (First_Index : Positive;
               Last_Index  : Positive;
               Stride      : Positive;
               Result      : Traversal_Outcome;
               Released    : out Natural);
            procedure Get (Result : out Traversal_Outcome);
         private
            Aggregate  : Traversal_Outcome;
            Seen_Output : Boolean := Options.Search.Separate_First_Group;
            Empty_Done  : Completion_Array (1 .. Completion_Window) := [others => False];
            Ready       : Completion_Array (1 .. Completion_Window) := [others => False];
            Pending_Output : Text_Array (1 .. Completion_Window);
            Pending_Error  : Text_Array (1 .. Completion_Window);
            Pending_Result : Search_Result_Array (1 .. Completion_Window) := [others => (others => <>)];
            Pending_Elapsed : Duration_Array (1 .. Completion_Window) := [others => 0.0];
            Pending_Failed : Completion_Array (1 .. Completion_Window) := [others => False];
            Pending_Bytes : Natural := 0;
            Next_Output : Natural := 1;
            procedure Flush (Released : out Natural);
         end Output_Sink;

         protected body Output_Sink is
            function Slot (Index : Positive) return Positive is
              (Positive (((Index - 1) mod Completion_Window) + 1));

            procedure Flush (Released : out Natural) is
            begin
               Released := 0;
               while Next_Output <= Job_Count
                 and then
                   (Empty_Done (Slot (Next_Output))
                    or else Ready (Slot (Next_Output)))
               loop
                  if Ready (Slot (Next_Output)) then
                     declare
                        Index : constant Positive := Next_Output;
                        Position : constant Positive := Slot (Index);
                        Output_Text : constant String := To_String (Pending_Output (Position));
                        Error_Text : constant String := To_String (Pending_Error (Position));
                        Label : constant String := File_Label (Files, Index);
                        Result : constant Posix_Tools.Commands.Rg.Search.Search_Outcome :=
                          Pending_Result (Position);
                        Buffer_Failed : constant Boolean := Pending_Failed (Position);
                        Add_Separator : constant Boolean :=
                          Output_Text'Length > 0
                          and then Seen_Output
                          and then not Options.Search.Json_Output
                          and then
                            ((Options.Search.Style.Heading
                              and then Options.Search.Mode in
                                Posix_Tools.Commands.Rg.Rendering.Matching_Lines
                                | Posix_Tools.Commands.Rg.Rendering.Only_Matching)
                             or else
                               (Options.Search.Mode =
                                  Posix_Tools.Commands.Rg.Rendering.Matching_Lines
                                and then
                                  (Options.Search.Before_Context > 0
                                   or else Options.Search.After_Context > 0)));
                        Separator : constant String :=
                          (if Options.Search.Style.Heading
                           then String'(1 => Options.Search.Style.Record_Terminator)
                           else To_String (Options.Search.Context_Separator)
                             & String'(1 => Options.Search.Style.Record_Terminator));
                     begin
                        if Error_Text'Length > 0 then
                           Context.Put_Error (Error_Text);
                        end if;

                        if Buffer_Failed then
                           Posix_Tools.Commands.Rg.Diagnostics.Report_Error
                             (Context, Posix_Tools.Commands.Rg.Diagnostics.Resource_Error,
                              "parallel pending output exceeds the 64 MiB limit: "
                              & Posix_Tools.Commands.Helpers.Escape_Untrusted (Label),
                              (others => True));
                           Aggregate.Output_Error := True;
                        elsif Output_Text'Length > 0 then
                           if Add_Separator then
                              Context.Put (Separator);
                              Aggregate.Bytes_Printed := Added
                                (Aggregate.Bytes_Printed, Separator'Length);
                           end if;
                           Context.Put (Output_Text);
                           Seen_Output := True;
                        end if;

                        Merge_Search_Result (Aggregate, Result, Pending_Elapsed (Position));
                        Aggregate.Output_Error :=
                          Aggregate.Output_Error or else Context.Output_Failed;
                        if Result.Stop_All
                          or else Context.Output_Failed
                          or else Buffer_Failed
                        then
                           Cancelled_Flag := True;
                        end if;

                        if not Buffer_Failed then
                           Pending_Bytes := Pending_Bytes
                             - Length (Pending_Output (Position))
                             - Length (Pending_Error (Position));
                        end if;
                        Pending_Output (Position) := Null_Unbounded_String;
                        Pending_Error (Position) := Null_Unbounded_String;
                        Pending_Failed (Position) := False;
                        Ready (Position) := False;
                     end;
                  end if;
                  Empty_Done (Slot (Next_Output)) := False;
                  Next_Output := Next_Output + 1;
                  Released := Released + 1;
               end loop;
            end Flush;

            procedure Submit
              (Index        : Positive;
               Output_Text  : String;
               Error_Text   : String;
               Result       : Posix_Tools.Commands.Rg.Search.Search_Outcome;
               Elapsed      : Duration;
               Buffer_Failed : Boolean;
               Released      : out Natural)
            is
               Required : constant Natural :=
                 Output_Text'Length + Error_Text'Length;
               Position : constant Positive := Slot (Index);
            begin
               Pending_Result (Position) := Result;
               Pending_Elapsed (Position) := Elapsed;
               if Buffer_Failed
                 or else Required > Max_Pending_Bytes
                 or else Required > Max_Pending_Bytes - Pending_Bytes
               then
                  Pending_Failed (Position) := True;
                  Cancelled_Flag := True;
               else
                  Pending_Output (Position) := To_Unbounded_String (Output_Text);
                  Pending_Error (Position) := To_Unbounded_String (Error_Text);
                  Pending_Failed (Position) := False;
                  Pending_Bytes := Pending_Bytes + Required;
               end if;
               Ready (Position) := True;
               Flush (Released);
            end Submit;

            procedure Submit_Empty
              (First_Index : Positive;
               Last_Index  : Positive;
               Stride      : Positive;
               Result      : Traversal_Outcome;
               Released    : out Natural)
            is
               Index : Positive := First_Index;
            begin
               Merge_Traversal_Result (Aggregate, Result);
               loop
                  Empty_Done (Slot (Index)) := True;
                  exit when Index = Last_Index;
                  Index := Index + Stride;
               end loop;
               if Result.Stop_All then
                  Cancelled_Flag := True;
               end if;
               Flush (Released);
            end Submit_Empty;

            procedure Get (Result : out Traversal_Outcome) is
            begin
               Result := Aggregate;
            end Get;
         end Output_Sink;

         type Worker_Context_Array is array (Positive range <>) of Worker_Context;
         Worker_Contexts : Worker_Context_Array (1 .. Worker_Count);

         task type Worker is
            entry Start (Identity : Positive);
         end Worker;

         task body Worker is
            function Cancelled return Boolean is
              (Cancelled_Flag);

            Worker_Id    : Positive := 1;
            First_Index  : Natural;
            Last_Index   : Natural;
            Index        : Natural;
            Available    : Boolean;
            Empty_First  : Natural := 0;
            Empty_Last   : Natural := 0;
            Empty_Result : Traversal_Outcome;
            Released     : Natural;

            procedure Flush_Empty is
            begin
               if Empty_First /= 0 then
                  Output_Sink.Submit_Empty
                    (Positive (Empty_First),
                     Positive (Empty_Last),
                     1,
                     Empty_Result,
                     Released);
                  Work_Queue.Release (Released);
                  if Cancelled then
                     Work_Queue.Cancel;
                  end if;
                  Empty_First := 0;
                  Empty_Last := 0;
                  Empty_Result := (others => <>);
               end if;
            end Flush_Empty;
         begin
            accept Start (Identity : Positive) do
               Worker_Id := Identity;
            end Start;
            declare
               Local_Context : Worker_Context renames Worker_Contexts (Worker_Id);
            begin
               loop
                  Work_Queue.Take (First_Index, Last_Index, Available);
                  exit when not Available;
                  for Job_Index in First_Index .. Last_Index loop
                     Index := Job_Index;
                     Reset (Local_Context);
                     declare
                        Item : constant File_Vectors.Constant_Reference_Type :=
                          Files.Items.Constant_Reference (Index);
                        Result : Posix_Tools.Commands.Rg.Search.Search_Outcome;
                        Search_Options : Posix_Tools.Commands.Rg.Search.Execution_Options := Options.Search;
                        Started : constant Ada.Real_Time.Time := Ada.Real_Time.Clock;
                     begin
                        Search_Options.Separate_First_Group := False;
                        Search_Options.Abort_Callback := Cancelled'Unrestricted_Access;
                        if not Item.Recursive
                          and then Search_Options.Binary =
                            Posix_Tools.Commands.Rg.Search.Detect_Binary
                        then
                           Search_Options.Binary := Posix_Tools.Commands.Rg.Search.Search_Binary;
                        end if;
                        if Cancelled then
                           Result := (Stop_All => True, others => <>);
                        else
                           Posix_Tools.Commands.Rg.Search.Search_Source
                             (Context  => Local_Context,
                              Name     => To_String (Item.Name),
                              Label    => To_String (Item.Label),
                              Options  => Search_Options,
                              Patterns => Patterns,
                              Outcome  => Result);
                           if Result.Stop_All then
                              Cancelled_Flag := True;
                           end if;
                        end if;
                        if Length (Local_Context.Output_Buffer) = 0
                          and then Length (Local_Context.Error_Buffer) = 0
                          and then not Local_Context.Failed
                        then
                           if Empty_First = 0 then
                              Empty_First := Index;
                           end if;
                           Empty_Last := Index;
                           Merge_Search_Result
                             (Empty_Result,
                              Result,
                              Ada.Real_Time.To_Duration (Ada.Real_Time.Clock - Started));
                        else
                           Flush_Empty;
                           Output_Sink.Submit
                             (Index         => Index,
                              Output_Text   => To_String (Local_Context.Output_Buffer),
                              Error_Text    => To_String (Local_Context.Error_Buffer),
                              Result        => Result,
                              Elapsed       => Ada.Real_Time.To_Duration (Ada.Real_Time.Clock - Started),
                              Buffer_Failed => Local_Context.Failed,
                              Released      => Released);
                           Work_Queue.Release (Released);
                           if Cancelled then
                              Work_Queue.Cancel;
                           end if;
                        end if;
                     exception
                        when Occurrence : others =>
                           Flush_Empty;
                           Output_Sink.Submit
                             (Index         => Index,
                              Output_Text   => To_String (Local_Context.Output_Buffer),
                              Error_Text    =>
                                To_String (Local_Context.Error_Buffer)
                                & "rg: "
                                & Posix_Tools.Commands.Rg.Diagnostics.Localized
                                    (Local_Context,
                                     "worker failed for "
                                     & Posix_Tools.Commands.Helpers.Escape_Untrusted
                                         (File_Label (Files, Index))
                                     & ": " & Ada.Exceptions.Exception_Message (Occurrence))
                                & ASCII.LF,
                              Result        => (Input_Error => True, others => <>),
                              Elapsed       => 0.0,
                              Buffer_Failed => Local_Context.Failed,
                              Released      => Released);
                           Work_Queue.Release (Released);
                           if Cancelled then
                              Work_Queue.Cancel;
                           end if;
                     end;
                  end loop;
                  Flush_Empty;
               end loop;
            end;
         end Worker;

      begin
         Search_Outcome := (others => <>);
         declare
            Workers : array (1 .. Worker_Count) of Worker;
         begin
            for Index in Workers'Range loop
               Workers (Index).Start (Index);
            end loop;
         end;
         Output_Sink.Get (Search_Outcome);
      end Search_Parallel;

      procedure Search_Tree_Pipelined
        (Discovery      : Discovery_Options;
         Worker_Count   : Positive;
         Used           : out Boolean;
         Search_Outcome : out Traversal_Outcome)
      is
         use Ada.Strings.Unbounded;

         type Directory_Job is record
            Directory      : Unbounded_String;
            Relative       : Unbounded_String;
            Depth          : Natural := 0;
            Parent_Ignored : Boolean := False;
         end record;

         package Directory_Job_Vectors is new Ada.Containers.Vectors
           (Index_Type   => Positive,
            Element_Type => Directory_Job);

         Jobs              : Directory_Job_Vectors.Vector;
         Root_Files        : File_Set;
         Job_Bytes         : Natural := 0;
         Partition_Context : Worker_Context;
         Partition_Result  : Traversal_Outcome;
         Cancelled_Flag    : Boolean := False with Atomic;
         Batch_Path_Output : constant Boolean :=
           Options.Search.Mode in
             Posix_Tools.Commands.Rg.Rendering.Files_With_Matches
             | Posix_Tools.Commands.Rg.Rendering.Files_Without_Match;
         Batch_Output_Bytes : constant := 64 * 1_024;

         procedure Collect_Root_File
           (Collect_Context : in out Posix_Tools.Commands.Contexts.Context'Class;
            Name            : String;
            Label           : String;
            Tree_Outcome    : in out Traversal_Outcome);

         function Defer_Top_Level
           (Directory      : String;
            Relative       : String;
            Depth          : Natural;
            Parent_Ignored : Boolean) return Boolean;

         procedure Collect_Root_File
           (Collect_Context : in out Posix_Tools.Commands.Contexts.Context'Class;
            Name            : String;
            Label           : String;
            Tree_Outcome    : in out Traversal_Outcome) is
         begin
            Add_File
              (Collect_Context,
               Root_Files,
               Name,
               Label,
               Standard_Input => False,
               Outcome        => Tree_Outcome,
               Recursive      => True);
         end Collect_Root_File;

         function Defer_Top_Level
           (Directory      : String;
            Relative       : String;
            Depth          : Natural;
            Parent_Ignored : Boolean) return Boolean
         is
            Required : constant Natural := Directory'Length + Relative'Length;
         begin
            if Depth /= 1
              or else Required > Max_Pending_Bytes
              or else Required > Max_Pending_Bytes - Job_Bytes
            then
               return False;
            end if;

            Jobs.Append
              (Directory_Job'
                 (Directory      => To_Unbounded_String (Directory),
                  Relative       => To_Unbounded_String (Relative),
                  Depth          => Depth,
                  Parent_Ignored => Parent_Ignored));
            Job_Bytes := Job_Bytes + Required;
            return True;
         end Defer_Top_Level;

         procedure Partition_Walk is new Walk_Tree
           (Collect_Root_File, Defer_Top_Level);

         function Cancelled return Boolean is (Cancelled_Flag);

         protected Pipeline_Sink is
            procedure Flush_Diagnostics
              (Output_Text   : String;
               Error_Text    : String;
               Buffer_Failed : Boolean;
               Label         : String;
               Failed        : out Boolean);
            procedure Submit
              (Output_Text    : String;
               Error_Text     : String;
               Buffer_Failed  : Boolean;
               Label          : String;
               Result         : Posix_Tools.Commands.Rg.Search.Search_Outcome;
               Separator_Size : out Natural;
               Failed         : out Boolean);
            function Output_Failure return Boolean;
         private
            Seen_Output : Boolean := Options.Search.Separate_First_Group;
            Failed_Output : Boolean := False;
         end Pipeline_Sink;

         protected body Pipeline_Sink is
            procedure Flush_Diagnostics
              (Output_Text   : String;
               Error_Text    : String;
               Buffer_Failed : Boolean;
               Label         : String;
               Failed        : out Boolean) is
            begin
               if Error_Text'Length > 0 then
                  Context.Put_Error (Error_Text);
               end if;
               if Output_Text'Length > 0 then
                  Context.Put (Output_Text);
               end if;
               if Buffer_Failed then
                  Posix_Tools.Commands.Rg.Diagnostics.Report_Error
                    (Context, Posix_Tools.Commands.Rg.Diagnostics.Resource_Error,
                     "parallel worker output exceeds the 64 MiB limit: "
                     & Posix_Tools.Commands.Helpers.Escape_Untrusted (Label),
                     (others => True));
               end if;
               Failed_Output :=
                 Failed_Output or else Buffer_Failed or else Context.Output_Failed;
               if Failed_Output then
                  Cancelled_Flag := True;
               end if;
               Failed := Failed_Output;
            end Flush_Diagnostics;

            procedure Submit
              (Output_Text    : String;
               Error_Text     : String;
               Buffer_Failed  : Boolean;
               Label          : String;
               Result         : Posix_Tools.Commands.Rg.Search.Search_Outcome;
               Separator_Size : out Natural;
               Failed         : out Boolean)
            is
               Add_Separator : constant Boolean :=
                 Output_Text'Length > 0
                 and then Seen_Output
                 and then not Options.Search.Json_Output
                 and then
                   ((Options.Search.Style.Heading
                     and then Options.Search.Mode in
                       Posix_Tools.Commands.Rg.Rendering.Matching_Lines
                       | Posix_Tools.Commands.Rg.Rendering.Only_Matching)
                    or else
                      (Options.Search.Mode =
                         Posix_Tools.Commands.Rg.Rendering.Matching_Lines
                       and then
                         (Options.Search.Before_Context > 0
                          or else Options.Search.After_Context > 0)));
               Separator : constant String :=
                 (if Options.Search.Style.Heading
                  then String'(1 => Options.Search.Style.Record_Terminator)
                  else To_String (Options.Search.Context_Separator)
                    & String'(1 => Options.Search.Style.Record_Terminator));
            begin
               Separator_Size := 0;
               if Error_Text'Length > 0 then
                  Context.Put_Error (Error_Text);
               end if;
               if Buffer_Failed then
                  Posix_Tools.Commands.Rg.Diagnostics.Report_Error
                    (Context, Posix_Tools.Commands.Rg.Diagnostics.Resource_Error,
                     "parallel worker output exceeds the 64 MiB limit: "
                     & Posix_Tools.Commands.Helpers.Escape_Untrusted (Label),
                     (others => True));
               elsif Output_Text'Length > 0 then
                  if Add_Separator then
                     Context.Put (Separator);
                     Separator_Size := Separator'Length;
                  end if;
                  Context.Put (Output_Text);
                  Seen_Output := True;
               end if;

               Failed_Output :=
                 Failed_Output or else Buffer_Failed or else Context.Output_Failed;
               if Result.Stop_All or else Failed_Output then
                  Cancelled_Flag := True;
               end if;
               Failed := Failed_Output;
            end Submit;

            function Output_Failure return Boolean is (Failed_Output);
         end Pipeline_Sink;

         procedure Flush_Worker_Diagnostics
           (Local_Context : in out Worker_Context;
            Label         : String;
            Tree_Outcome  : in out Traversal_Outcome)
         is
            Failed : Boolean;
         begin
            Pipeline_Sink.Flush_Diagnostics
              (To_String (Local_Context.Output_Buffer),
               To_String (Local_Context.Error_Buffer),
               Local_Context.Failed,
               Label,
               Failed);
            Tree_Outcome.Output_Error := Tree_Outcome.Output_Error or else Failed;
            Reset (Local_Context);
         end Flush_Worker_Diagnostics;

         procedure Search_Discovered_File
           (Search_Context : in out Posix_Tools.Commands.Contexts.Context'Class;
            Name           : String;
            Label          : String;
            Tree_Outcome   : in out Traversal_Outcome)
         is
            Local_Context : Worker_Context renames Worker_Context (Search_Context);
            Result         : Posix_Tools.Commands.Rg.Search.Search_Outcome;
            Search_Options : Posix_Tools.Commands.Rg.Search.Execution_Options := Options.Search;
            Started        : Ada.Real_Time.Time;
            Separator_Size : Natural;
            Failed         : Boolean;
         begin
            if Length (Local_Context.Error_Buffer) > 0
              or else Local_Context.Failed
              or else
                (not Batch_Path_Output
                 and then Length (Local_Context.Output_Buffer) > 0)
            then
               Flush_Worker_Diagnostics (Local_Context, Label, Tree_Outcome);
            end if;
            if Cancelled then
               Tree_Outcome.Stop_All := True;
               return;
            end if;

            Started := Ada.Real_Time.Clock;
            Search_Options.Separate_First_Group := False;
            Search_Options.Abort_Callback := Cancelled'Unrestricted_Access;
            Posix_Tools.Commands.Rg.Search.Search_Source
              (Context  => Local_Context,
               Name     => Name,
               Label    => Label,
               Options  => Search_Options,
               Patterns => Patterns,
               Outcome  => Result);
            if Batch_Path_Output
              and then Length (Local_Context.Error_Buffer) = 0
              and then not Local_Context.Failed
              and then not Result.Stop_All
            then
               Separator_Size := 0;
               Failed := False;
               if Length (Local_Context.Output_Buffer) >= Batch_Output_Bytes then
                  Flush_Worker_Diagnostics (Local_Context, Label, Tree_Outcome);
                  Failed := Tree_Outcome.Output_Error;
               end if;
            else
               if Length (Local_Context.Output_Buffer) > 0
                 or else Length (Local_Context.Error_Buffer) > 0
                 or else Local_Context.Failed
                 or else Result.Stop_All
               then
                  Pipeline_Sink.Submit
                    (To_String (Local_Context.Output_Buffer),
                     To_String (Local_Context.Error_Buffer),
                     Local_Context.Failed,
                     Label,
                     Result,
                     Separator_Size,
                     Failed);
               else
                  Separator_Size := 0;
                  Failed := False;
               end if;
               Reset (Local_Context);
            end if;

            Tree_Outcome.Had_Match := Tree_Outcome.Had_Match or else Result.Had_Match;
            Tree_Outcome.Had_Result := Tree_Outcome.Had_Result or else Result.Had_Result;
            Tree_Outcome.Stop_All := Tree_Outcome.Stop_All or else Result.Stop_All;
            Tree_Outcome.Input_Error := Tree_Outcome.Input_Error or else Result.Input_Error;
            Tree_Outcome.Match_Error := Tree_Outcome.Match_Error or else Result.Match_Error;
            Tree_Outcome.Output_Error :=
              Tree_Outcome.Output_Error or else Result.Output_Error or else Failed;
            Tree_Outcome.Match_Count := Added (Tree_Outcome.Match_Count, Result.Match_Count);
            Tree_Outcome.Matched_Lines := Added (Tree_Outcome.Matched_Lines, Result.Matched_Lines);
            if Result.Had_Match then
               Tree_Outcome.Files_With_Matches := Added (Tree_Outcome.Files_With_Matches, 1);
            end if;
            if Result.Was_Searched then
               Tree_Outcome.Files_Searched := Added (Tree_Outcome.Files_Searched, 1);
            end if;
            Tree_Outcome.Bytes_Searched := Added
              (Tree_Outcome.Bytes_Searched, Result.Bytes_Searched);
            Tree_Outcome.Bytes_Printed := Added
              (Tree_Outcome.Bytes_Printed, Added (Result.Bytes_Printed, Separator_Size));
            Tree_Outcome.Search_Time := Tree_Outcome.Search_Time
              + Ada.Real_Time.To_Duration (Ada.Real_Time.Clock - Started);
         exception
            when Occurrence : others =>
               --  Intentional terminal exception barrier
               --  Convert a per-file worker failure into a normal rg input error.
               Pipeline_Sink.Flush_Diagnostics
                 (To_String (Local_Context.Output_Buffer),
                  To_String (Local_Context.Error_Buffer)
                  & "rg: "
                  & Posix_Tools.Commands.Rg.Diagnostics.Localized
                      (Local_Context,
                       "worker failed for "
                       & Posix_Tools.Commands.Helpers.Escape_Untrusted (Label)
                       & ": " & Ada.Exceptions.Exception_Message (Occurrence))
                  & ASCII.LF,
                  Local_Context.Failed,
                  Label,
                  Failed);
               Tree_Outcome.Input_Error := True;
               Tree_Outcome.Output_Error := Tree_Outcome.Output_Error or else Failed;
               Reset (Local_Context);
         end Search_Discovered_File;

         procedure Merge
           (Target : in out Traversal_Outcome;
            Source : Traversal_Outcome) is
         begin
            Target.Had_Match := Target.Had_Match or else Source.Had_Match;
            Target.Had_Result := Target.Had_Result or else Source.Had_Result;
            Target.Stop_All := Target.Stop_All or else Source.Stop_All;
            Target.Input_Error := Target.Input_Error or else Source.Input_Error;
            Target.Match_Error := Target.Match_Error or else Source.Match_Error;
            Target.Output_Error := Target.Output_Error or else Source.Output_Error;
            Target.Match_Count := Added (Target.Match_Count, Source.Match_Count);
            Target.Matched_Lines := Added (Target.Matched_Lines, Source.Matched_Lines);
            Target.Files_With_Matches := Added
              (Target.Files_With_Matches, Source.Files_With_Matches);
            Target.Files_Searched := Added (Target.Files_Searched, Source.Files_Searched);
            Target.Bytes_Searched := Added (Target.Bytes_Searched, Source.Bytes_Searched);
            Target.Bytes_Printed := Added (Target.Bytes_Printed, Source.Bytes_Printed);
            Target.Search_Time := Target.Search_Time + Source.Search_Time;
         end Merge;

         procedure Run_Single_Producer
           (Result : out Traversal_Outcome)
         is
            Queue_Capacity : constant Positive := 1_024;
            type File_Record_Array is array (Positive range <>) of File_Record;
            type Outcome_Array is array (Positive range <>) of Traversal_Outcome;
            type Worker_Context_Array is array (Positive range <>) of Worker_Context;

            protected Work_Queue is
               entry Add
                 (Name     : String;
                  Label    : String;
                  Accepted : out Boolean);
               entry Take
                 (Item      : out File_Record;
                  Available : out Boolean);
               procedure Finish;
               procedure Cancel;
            private
               Items   : File_Record_Array (1 .. Queue_Capacity);
               Head    : Positive := 1;
               Tail    : Positive := 1;
               Count   : Natural := 0;
               Done    : Boolean := False;
               Stopped : Boolean := False;
            end Work_Queue;

            protected body Work_Queue is
               entry Add
                 (Name     : String;
                  Label    : String;
                  Accepted : out Boolean)
                 when Stopped or else Count < Queue_Capacity
               is
               begin
                  Accepted := not Stopped;
                  if Accepted then
                     Items (Tail) :=
                       (Name           => To_Unbounded_String (Name),
                        Label          => To_Unbounded_String (Label),
                        Standard_Input => False,
                        Recursive      => True,
                        others         => <>);
                     Tail := (if Tail = Queue_Capacity then 1 else Tail + 1);
                     Count := Count + 1;
                  end if;
               end Add;

               entry Take
                 (Item      : out File_Record;
                  Available : out Boolean)
                 when Stopped or else Count > 0 or else Done
               is
               begin
                  Available := not Stopped and then Count > 0;
                  if Available then
                     Item := Items (Head);
                     Items (Head) := (others => <>);
                     Head := (if Head = Queue_Capacity then 1 else Head + 1);
                     Count := Count - 1;
                  else
                     Item := (others => <>);
                  end if;
               end Take;

               procedure Finish is
               begin
                  Done := True;
               end Finish;

               procedure Cancel is
               begin
                  Stopped := True;
                  Done := True;
               end Cancel;
            end Work_Queue;

            Producer_Context : Worker_Context;
            Producer_Result  : Traversal_Outcome;
            Worker_Results   : Outcome_Array (1 .. Worker_Count) := [others => (others => <>)];
            Contexts         : Worker_Context_Array (1 .. Worker_Count);

            procedure Enqueue_File
              (Walk_Context : in out Posix_Tools.Commands.Contexts.Context'Class;
               Name         : String;
               Label        : String;
               Walk_Result  : in out Traversal_Outcome)
            is
               Accepted : Boolean;
            begin
               Work_Queue.Add (Name, Label, Accepted);
               if not Accepted and then not Cancelled then
                  Search_Discovered_File (Walk_Context, Name, Label, Walk_Result);
               end if;
               if Cancelled then
                  Walk_Result.Stop_All := True;
                  Work_Queue.Cancel;
               end if;
            end Enqueue_File;

            procedure Produce is new Walk_Tree (Enqueue_File, Never_Defer);

            task type Worker is
               entry Start (Identity : Positive);
            end Worker;

            task body Worker is
               Worker_Id : Positive := 1;
               Item      : File_Record;
               Available : Boolean;
            begin
               accept Start (Identity : Positive) do
                  Worker_Id := Identity;
               end Start;
               loop
                  Work_Queue.Take (Item, Available);
                  exit when not Available;
                  Search_Discovered_File
                    (Contexts (Worker_Id),
                     To_String (Item.Name),
                     To_String (Item.Label),
                     Worker_Results (Worker_Id));
                  if Cancelled then
                     Work_Queue.Cancel;
                  end if;
               end loop;
               Flush_Worker_Diagnostics
                 (Contexts (Worker_Id), Root, Worker_Results (Worker_Id));
            end Worker;
         begin
            Result := (others => <>);
            Reset (Producer_Context);
            declare
               Workers : array (1 .. Worker_Count) of Worker;
            begin
               for Index in Workers'Range loop
                  Workers (Index).Start (Index);
               end loop;
               Produce (Producer_Context, Root, Discovery, Producer_Result);
               Work_Queue.Finish;
            end;
            Flush_Worker_Diagnostics (Producer_Context, Root, Producer_Result);
            Result := Producer_Result;
            for Index in Worker_Results'Range loop
               Merge (Result, Worker_Results (Index));
            end loop;
            Result.Output_Error := Result.Output_Error or else Pipeline_Sink.Output_Failure;
         end Run_Single_Producer;
      begin
         Used := False;
         Search_Outcome := (others => <>);
         if Options.Threads = 0 then
            Used := True;
            Run_Single_Producer (Search_Outcome);
            return;
         end if;
         Reset (Partition_Context);
         Partition_Walk (Partition_Context, Root, Discovery, Partition_Result);

         if Natural (Jobs.Length) < 2 or else Root_Files.Failed then
            return;
         end if;

         Used := True;
         Search_Outcome := Partition_Result;
         Posix_Tools.Commands.Rg.Diagnostics.Debug
           (Partition_Context,
            Options.Diagnostics,
            "rg::workers",
            "pipelining discovery and search across"
            & Natural'Image (Natural (Jobs.Length)) & " root subtree(s)");
         Flush_Worker_Diagnostics (Partition_Context, Root, Search_Outcome);

         declare
            Job_Count       : constant Positive := Positive (Jobs.Length);
            Queue_Capacity   : constant Positive := 1_024;

            type Outcome_Array is array (Positive range <>) of Traversal_Outcome;
            type Worker_Context_Array is array (Positive range <>) of Worker_Context;
            type File_Record_Array is array (Positive range <>) of File_Record;

            Job_Results : Outcome_Array (1 .. Job_Count) := [others => (others => <>)];
            Worker_Results : Outcome_Array (1 .. Worker_Count) := [others => (others => <>)];
            Contexts       : Worker_Context_Array (1 .. Worker_Count);
            Root_Context   : Worker_Context;
            Root_Result    : Traversal_Outcome;

            protected Scheduler is
               procedure Take_Directory (Index : out Natural);
               procedure Finish_Directory;
               procedure Enqueue_File
                 (Name     : String;
                  Label    : String;
                  Accepted : out Boolean);
               entry Take_File
                 (Item      : out File_Record;
                  Available : out Boolean);
               procedure Finish_Roots;
               procedure Cancel;
            private
               File_Items  : File_Record_Array (1 .. Queue_Capacity);
               File_Head   : Positive := 1;
               File_Tail   : Positive := 1;
               File_Count  : Natural := 0;
               File_Bytes  : Natural := 0;
               Next_Directory : Natural := 1;
               Active_Directories : Natural := 0;
               Roots_Done     : Boolean := False;
               Discovery_Done : Boolean := False;
               Stopped        : Boolean := False;
               procedure Check_Discovery_Done;
            end Scheduler;

            protected body Scheduler is
               procedure Check_Discovery_Done is
               begin
                  if Roots_Done
                    and then Next_Directory > Job_Count
                    and then Active_Directories = 0
                  then
                     Discovery_Done := True;
                  end if;
               end Check_Discovery_Done;

               procedure Take_Directory (Index : out Natural) is
               begin
                  if Stopped or else Next_Directory > Job_Count then
                     Index := 0;
                     Check_Discovery_Done;
                  else
                     Index := Next_Directory;
                     Next_Directory := Next_Directory + 1;
                     Active_Directories := Active_Directories + 1;
                  end if;
               end Take_Directory;

               procedure Finish_Directory is
               begin
                  if Active_Directories > 0 then
                     Active_Directories := Active_Directories - 1;
                  end if;
                  Check_Discovery_Done;
               end Finish_Directory;

               procedure Enqueue_File
                 (Name     : String;
                  Label    : String;
                  Accepted : out Boolean)
               is
                  Required : constant Natural := Name'Length + Label'Length;
               begin
                  Accepted := False;
                  if Stopped
                    or else File_Count = Queue_Capacity
                    or else Name'Length > Max_Pending_Bytes
                    or else Label'Length > Max_Pending_Bytes - Name'Length
                    or else Required > Max_Pending_Bytes - File_Bytes
                  then
                     return;
                  end if;

                  File_Items (File_Tail) :=
                    (Name           => To_Unbounded_String (Name),
                     Label          => To_Unbounded_String (Label),
                     Standard_Input => False,
                     Recursive      => True,
                     others         => <>);
                  File_Tail := (if File_Tail = Queue_Capacity then 1 else File_Tail + 1);
                  File_Count := File_Count + 1;
                  File_Bytes := File_Bytes + Required;
                  Accepted := True;
               end Enqueue_File;

               entry Take_File
                 (Item      : out File_Record;
                  Available : out Boolean)
                 when Stopped or else File_Count > 0 or else Discovery_Done
               is
               begin
                  Available := not Stopped and then File_Count > 0;
                  if Available then
                     Item := File_Items (File_Head);
                     File_Bytes := File_Bytes
                       - Length (File_Items (File_Head).Name)
                       - Length (File_Items (File_Head).Label);
                     File_Items (File_Head) := (others => <>);
                     File_Head := (if File_Head = Queue_Capacity then 1 else File_Head + 1);
                     File_Count := File_Count - 1;
                  else
                     Item := (others => <>);
                  end if;
               end Take_File;

               procedure Finish_Roots is
               begin
                  Roots_Done := True;
                  Check_Discovery_Done;
               end Finish_Roots;

               procedure Cancel is
               begin
                  Stopped := True;
                  Discovery_Done := True;
               end Cancel;
            end Scheduler;

            procedure Schedule_Discovered_File
              (Search_Context : in out Posix_Tools.Commands.Contexts.Context'Class;
               Name           : String;
               Label          : String;
               Tree_Outcome   : in out Traversal_Outcome)
            is
               Local_Context : Worker_Context renames Worker_Context (Search_Context);
               Accepted      : Boolean;
            begin
               Flush_Worker_Diagnostics (Local_Context, Label, Tree_Outcome);
               Scheduler.Enqueue_File (Name, Label, Accepted);
               if not Accepted then
                  Search_Discovered_File
                    (Search_Context, Name, Label, Tree_Outcome);
               end if;
               if Cancelled then
                  Tree_Outcome.Stop_All := True;
                  Scheduler.Cancel;
               end if;
            end Schedule_Discovered_File;

            procedure Subtree_Walk is new Walk_Tree
              (Schedule_Discovered_File, Never_Defer);

            task type Worker is
               entry Start (Identity : Positive);
            end Worker;

            task body Worker is
               Worker_Id : Positive := 1;
               Index     : Natural;
               Item      : File_Record;
               Available : Boolean;
            begin
               accept Start (Identity : Positive) do
                  Worker_Id := Identity;
               end Start;

               loop
                  Scheduler.Take_Directory (Index);
                  exit when Index = 0;
                  declare
                     Local_Context : Worker_Context renames Contexts (Worker_Id);
                     Job           : constant Directory_Job := Jobs.Element (Index);
                  begin
                     Reset (Local_Context);
                     Subtree_Walk
                       (Context              => Local_Context,
                        Root                 => Root,
                        Options              => Discovery,
                        Outcome              => Job_Results (Index),
                        Start_Directory      => To_String (Job.Directory),
                        Start_Relative       => To_String (Job.Relative),
                        Start_Depth          => Job.Depth,
                        Start_Parent_Ignored => Job.Parent_Ignored);
                     Flush_Worker_Diagnostics
                       (Local_Context, To_String (Job.Relative), Job_Results (Index));
                  exception
                     when Occurrence : others =>
                        --  Intentional terminal exception barrier
                        --  Preserve an unexpected subtree failure as a diagnostic.
                        Pipeline_Sink.Flush_Diagnostics
                          (To_String (Local_Context.Output_Buffer),
                           To_String (Local_Context.Error_Buffer)
                           & "rg: worker failed while searching "
                           & To_String (Job.Relative)
                           & ": " & Ada.Exceptions.Exception_Message (Occurrence)
                           & ASCII.LF,
                           Local_Context.Failed,
                           To_String (Job.Relative),
                           Job_Results (Index).Output_Error);
                        Job_Results (Index).Input_Error := True;
                  end;
                  Scheduler.Finish_Directory;
                  if Cancelled then
                     Scheduler.Cancel;
                  end if;
               end loop;

               loop
                  Scheduler.Take_File (Item, Available);
                  exit when not Available;
                  Search_Discovered_File
                    (Contexts (Worker_Id),
                     To_String (Item.Name),
                     To_String (Item.Label),
                     Worker_Results (Worker_Id));
                  if Cancelled then
                     Scheduler.Cancel;
                  end if;
               end loop;
               Flush_Worker_Diagnostics
                 (Contexts (Worker_Id), Root, Worker_Results (Worker_Id));
            end Worker;
         begin
            declare
               Workers : array (1 .. Worker_Count) of Worker;
               Accepted : Boolean;
            begin
               for Index in Workers'Range loop
                  Workers (Index).Start (Index);
               end loop;

               for Index in 1 .. File_Count (Root_Files) loop
                  Scheduler.Enqueue_File
                    (File_Name (Root_Files, Index),
                     File_Label (Root_Files, Index),
                     Accepted);
                  if not Accepted then
                     Search_Discovered_File
                       (Root_Context,
                        File_Name (Root_Files, Index),
                        File_Label (Root_Files, Index),
                        Root_Result);
                  end if;
                  exit when Cancelled;
               end loop;
               Scheduler.Finish_Roots;
               Flush_Worker_Diagnostics (Root_Context, Root, Root_Result);
            end;

            Merge (Search_Outcome, Root_Result);
            for Index in Job_Results'Range loop
               Merge (Search_Outcome, Job_Results (Index));
            end loop;
            for Index in Worker_Results'Range loop
               Merge (Search_Outcome, Worker_Results (Index));
            end loop;
         end;

         Search_Outcome.Output_Error :=
           Search_Outcome.Output_Error or else Pipeline_Sink.Output_Failure;
      end Search_Tree_Pipelined;
   begin
      declare
         Requested : constant Positive :=
           Effective_Worker_Count (Options.Threads, Options.Sort);
         Effective : constant Positive :=
           (if Uses_Cheap_File_Probe
            --  Cheap probes spend enough time opening files that two ready
            --  tasks beyond the CPU count hide I/O latency.  Keep the small
            --  fixed cap to avoid task-management overhead on large hosts.
            then Positive'Min (6, Requested + 2)
            else Requested);
         Discovery : constant Discovery_Options :=
           (Include_Hidden => Options.Include_Hidden,
            Use_Ignore     => Options.Use_Ignore,
            Use_Vcs_Ignore => Options.Use_Vcs_Ignore,
            Use_Global_Ignore => Options.Use_Global_Ignore,
            Use_Repository_Exclude => Options.Use_Repository_Exclude,
            Require_Git       => Options.Require_Git,
            Use_Dot_Ignore => Options.Use_Dot_Ignore,
            Use_Parent_Ignore => Options.Use_Parent_Ignore,
            Ignore_Files    => Options.Ignore_Files,
            Ignore_Case_Insensitive => Options.Ignore_Case_Insensitive,
            Follow_Links   => Options.Follow_Links,
            One_File_System => Options.One_File_System,
            Max_Depth      => Options.Max_Depth,
            Max_File_Size  => Options.Max_File_Size,
            Prefix_Dot     => Options.Prefix_Dot,
            Null_Pathnames => Options.Null_Pathnames,
            Sort           => Options.Sort,
            Glob_Policy    => Options.Glob_Policy,
            Type_Policy    => Options.Type_Policy,
            Style          => Options.Search.Style,
            Diagnostics    => Options.Diagnostics,
            Messages       => Options.Messages,
            Ignore_Messages => Options.Ignore_Messages);
      begin
         Posix_Tools.Commands.Rg.Diagnostics.Debug
           (Context,
            Options.Diagnostics,
            "rg::workers",
            "using" & Natural'Image (Effective) & " worker thread(s)");

         if Files_Provided then
            Outcome := (others => <>);
            if Files_Ready (Provided_Files) and then File_Count (Provided_Files) > 0
              and then not Context.Output_Failed
            then
               Search_Parallel
                 (Provided_Files,
                  Natural'Min (Effective, File_Count (Provided_Files)),
                  Outcome);
            end if;
         elsif Effective = 1 then
            Walk (Context, Root, Discovery, Outcome);
         else
            declare
               Files          : File_Set;
               Collect_Result : Traversal_Outcome;
               Parallel_Result : Traversal_Outcome;
               Pipeline_Used   : Boolean := False;
            begin
               if not Options.Follow_Links and then Options.Sort = Unsorted then
                  Search_Tree_Pipelined
                    (Discovery,
                     Effective,
                     Pipeline_Used,
                     Parallel_Result);
               end if;

               if Pipeline_Used then
                  Outcome := Parallel_Result;
               else
                  if not Options.Follow_Links and then Options.Sort = Unsorted then
                     Collect_Tree_Parallel
                       (Context,
                        Root,
                        Discovery,
                        Effective,
                        Files,
                        Collect_Result);
                  else
                     Collect_Tree (Context, Root, Discovery, Files, Collect_Result);
                  end if;
                  Outcome := Collect_Result;
                  if Files_Ready (Files) and then File_Count (Files) > 0
                    and then not Context.Output_Failed
                  then
                     Search_Parallel
                       (Files,
                        Natural'Min (Effective, File_Count (Files)),
                        Parallel_Result);
                     Outcome.Had_Match := Outcome.Had_Match or else Parallel_Result.Had_Match;
                     Outcome.Had_Result := Outcome.Had_Result or else Parallel_Result.Had_Result;
                     Outcome.Stop_All := Outcome.Stop_All or else Parallel_Result.Stop_All;
                     Outcome.Input_Error := Outcome.Input_Error or else Parallel_Result.Input_Error;
                     Outcome.Match_Error := Outcome.Match_Error or else Parallel_Result.Match_Error;
                     Outcome.Output_Error := Outcome.Output_Error or else Parallel_Result.Output_Error;
                     Outcome.Match_Count := Added (Outcome.Match_Count, Parallel_Result.Match_Count);
                     Outcome.Matched_Lines := Added (Outcome.Matched_Lines, Parallel_Result.Matched_Lines);
                     Outcome.Files_With_Matches := Added
                       (Outcome.Files_With_Matches, Parallel_Result.Files_With_Matches);
                     Outcome.Files_Searched := Added
                       (Outcome.Files_Searched, Parallel_Result.Files_Searched);
                     Outcome.Bytes_Searched := Added
                       (Outcome.Bytes_Searched, Parallel_Result.Bytes_Searched);
                     Outcome.Bytes_Printed := Added
                       (Outcome.Bytes_Printed, Parallel_Result.Bytes_Printed);
                     Outcome.Search_Time := Outcome.Search_Time + Parallel_Result.Search_Time;
                  end if;
               end if;
            end;
         end if;
      end;
   end Search_Core;

   procedure Search_Tree
     (Context  : in out Posix_Tools.Commands.Contexts.Context'Class;
      Root     : String;
      Patterns : Posix_Tools.Commands.Rg.Patterns.Compiled_Pattern_Array;
      Options  : Traversal_Options;
      Outcome  : out Traversal_Outcome) is
   begin
      Search_Core
        (Context,
         Root,
         Provided_Files => (others => <>),
         Files_Provided => False,
         Patterns       => Patterns,
         Options        => Options,
         Outcome        => Outcome);
   end Search_Tree;

   procedure Search_Files
     (Context  : in out Posix_Tools.Commands.Contexts.Context'Class;
      Files    : File_Set;
      Patterns : Posix_Tools.Commands.Rg.Patterns.Compiled_Pattern_Array;
      Options  : Traversal_Options;
      Outcome  : out Traversal_Outcome) is
   begin
      Search_Core
        (Context,
         Root           => "",
         Provided_Files => Files,
         Files_Provided => True,
         Patterns       => Patterns,
         Options        => Options,
         Outcome        => Outcome);
   end Search_Files;

   procedure List_Tree_Fast
     (Context      : in out Posix_Tools.Commands.Contexts.Context'Class;
      Root         : String;
      Options      : Discovery_Options;
      Worker_Count : Positive;
      Outcome      : out Traversal_Outcome)
   is
      use Ada.Strings.Unbounded;

      type Directory_Job is record
         Directory : Unbounded_String;
         Relative  : Unbounded_String;
         Depth     : Natural := 0;
      end record;

      package Directory_Jobs is new Ada.Containers.Vectors
        (Index_Type   => Positive,
         Element_Type => Directory_Job);

      Root_Device           : Long_Long_Integer := 0;
      Root_Device_Available : Boolean := False;

      protected Work_Queue is
         procedure Add
           (Directory : String;
            Relative  : String;
            Depth     : Natural;
            Accepted  : out Boolean);
         entry Take (Job : out Directory_Job; Available : out Boolean);
         procedure Complete;
         procedure Cancel;
      private
         Jobs        : Directory_Jobs.Vector;
         Bytes       : Natural := 0;
         Outstanding : Natural := 0;
         Stopped     : Boolean := False;
      end Work_Queue;

      protected body Work_Queue is
         procedure Add
           (Directory : String;
            Relative  : String;
            Depth     : Natural;
            Accepted  : out Boolean)
         is
            Required : constant Natural := Directory'Length + Relative'Length;
         begin
            Accepted := False;
            if Stopped
              or else Required > Max_Pending_Bytes
              or else Required > Max_Pending_Bytes - Bytes
            then
               return;
            end if;
            Jobs.Append
              (Directory_Job'
                 (Directory => To_Unbounded_String (Directory),
                  Relative  => To_Unbounded_String (Relative),
                  Depth     => Depth));
            Bytes := Bytes + Required;
            Outstanding := Outstanding + 1;
            Accepted := True;
         end Add;

         entry Take (Job : out Directory_Job; Available : out Boolean)
           when Stopped or else not Jobs.Is_Empty
         is
            Required : Natural;
         begin
            if Jobs.Is_Empty then
               Job := (others => <>);
               Available := False;
               return;
            end if;
            Job := Jobs.Last_Element;
            Required := Length (Job.Directory) + Length (Job.Relative);
            Jobs.Delete_Last;
            Bytes := Bytes - Required;
            Available := True;
         end Take;

         procedure Complete is
         begin
            Outstanding := Outstanding - 1;
            if Outstanding = 0 then
               Stopped := True;
            end if;
         end Complete;

         procedure Cancel is
         begin
            Jobs.Clear;
            Bytes := 0;
            Stopped := True;
         end Cancel;
      end Work_Queue;

      protected Output_Sink is
         procedure Emit
           (Output_Text : String;
            Error_Text  : String;
            Failed      : out Boolean);
         function Output_Failure return Boolean;
      private
         Failed_Output : Boolean := False;
      end Output_Sink;

      protected body Output_Sink is
         procedure Emit
           (Output_Text : String;
            Error_Text  : String;
            Failed      : out Boolean) is
         begin
            if Error_Text'Length > 0 then
               Context.Put_Error (Error_Text);
            end if;
            if Output_Text'Length > 0 then
               Context.Put (Output_Text);
            end if;
            Failed_Output := Failed_Output or else Context.Output_Failed;
            Failed := Failed_Output;
         end Emit;

         function Output_Failure return Boolean is (Failed_Output);
      end Output_Sink;

      type Outcome_Array is array (Positive range <>) of Traversal_Outcome;
      Results : Outcome_Array (1 .. Worker_Count) := [others => (others => <>)];

      task type Worker is
         entry Start (Identity : Positive);
      end Worker;

      task body Worker is
         Worker_Id        : Positive := 1;
         Local            : Worker_Context;
         Current_Directory : Unbounded_String;
         Current_Relative  : Unbounded_String;
         Current_Depth     : Natural := 0;

         procedure Flush;

         procedure Flush is
            Failed : Boolean;
         begin
            Output_Sink.Emit
              (To_String (Local.Output_Buffer),
               To_String (Local.Error_Buffer),
               Failed);
            Local.Output_Buffer := Null_Unbounded_String;
            Local.Error_Buffer := Null_Unbounded_String;
            if Failed then
               Local.Failed := True;
               Work_Queue.Cancel;
            end if;
         end Flush;

         procedure Visit
           (Name : String;
            Kind : File_System.Listed_Kind;
            Stop : in out Boolean)
         is
            Directory : constant String := To_String (Current_Directory);
            Relative_Directory : constant String := To_String (Current_Relative);
            function Entry_Path return String is
              (File_System.Child_Path (Directory, Name));
            Relative  : constant String :=
              (if Relative_Directory = ""
               then Name
               else File_System.Child_Path (Relative_Directory, Name));
            Label     : constant String :=
              (if Root = "." and then not Options.Prefix_Dot
               then Relative
               else File_System.Child_Path (Root, Relative));
            Actual      : File_System.Entry_Kind;
            Is_Dir      : Boolean;
            Is_File     : Boolean;
            Within_Size : Boolean := True;
         begin
            if not Options.Include_Hidden
              and then Name'Length > 0
              and then Name (Name'First) = '.'
            then
               return;
            end if;

            if Kind = File_System.Listed_Unknown then
               Actual := File_System.Entry_Kind_Of (Entry_Path);
               Is_Dir := Actual = File_System.Entry_Directory;
               Is_File := Actual = File_System.Entry_Regular;
            else
               Is_Dir := Kind = File_System.Listed_Directory;
               Is_File := Kind = File_System.Listed_Regular;
            end if;

            if Is_File and then Options.Max_File_Size < Long_Long_Integer'Last then
               declare
                  Status : constant File_System.Entry_Status :=
                    File_System.Entry_Status_Of (Entry_Path);
               begin
                  Within_Size :=
                    not Status.Available or else Status.Size <= Options.Max_File_Size;
               end;
            end if;

            declare
               Glob_Result : constant Posix_Tools.Commands.Rg.Globs.Decision :=
                 (if Posix_Tools.Commands.Rg.Globs.Is_Empty (Options.Glob_Policy)
                  then (others => <>)
                  else Posix_Tools.Commands.Rg.Globs.Evaluate
                    (Options.Glob_Policy, Relative, Is_Dir));
               Is_Selected : constant Boolean :=
                 (if Glob_Result.Has_Match
                  then Glob_Result.Is_Included
                  elsif Is_Dir
                  then True
                  else Posix_Tools.Commands.Rg.Globs.Selects_Unmatched_File
                    (Options.Glob_Policy));
               Type_Selected : constant Boolean :=
                 Posix_Tools.Commands.Rg.Types.Is_Empty (Options.Type_Policy)
                 or else not Is_File
                 or else Posix_Tools.Commands.Rg.Types.Selects
                   (Options.Type_Policy, Relative);
            begin
               if Is_Dir
                 and then Is_Selected
                 and then Options.Max_Depth > 0
                 and then Current_Depth < Options.Max_Depth - 1
               then
                  declare
                     Full_Name   : constant String := Entry_Path;
                     May_Descend : Boolean := True;
                     Accepted    : Boolean;
                  begin
                     if Options.One_File_System then
                        declare
                           Available : Boolean;
                           Device    : constant Long_Long_Integer :=
                             File_System.Device_Id (Full_Name, Available);
                        begin
                           if not Available then
                              Posix_Tools.Commands.Rg.Diagnostics.Report_Error
                                (Local, Posix_Tools.Commands.Rg.Diagnostics.Input_Error,
                                 "cannot determine file system for "
                                 & Posix_Tools.Commands.Helpers.Escape_Untrusted (Label),
                                 (Input_Messages => Options.Messages, Ignore_Messages => Options.Ignore_Messages));
                              Results (Worker_Id).Input_Error := True;
                              May_Descend := False;
                           elsif Device /= Root_Device then
                              May_Descend := False;
                           end if;
                        end;
                     end if;
                     if May_Descend then
                        Work_Queue.Add
                          (Full_Name, Relative, Current_Depth + 1, Accepted);
                        if not Accepted and then not Local.Failed then
                           Posix_Tools.Commands.Rg.Diagnostics.Report_Error
                             (Local, Posix_Tools.Commands.Rg.Diagnostics.Resource_Error,
                              "parallel directory queue exceeds the 64 MiB limit",
                              (others => True));
                           Results (Worker_Id).Input_Error := True;
                           Work_Queue.Cancel;
                        end if;
                     end if;
                  end;
               elsif Is_File and then Is_Selected and then Within_Size and then Type_Selected then
                  Posix_Tools.Commands.Rg.Rendering.Put_Path
                    (Local,
                     Label,
                     (if Options.Null_Pathnames then ASCII.NUL else ASCII.LF),
                     Options.Style);
                  Results (Worker_Id).Had_Result := True;
                  if Length (Local.Output_Buffer) >= List_Output_Chunk_Bytes then
                     Flush;
                  end if;
               end if;
            end;
            Stop := Local.Failed;
         end Visit;

         procedure List is new File_System.For_Each_Listed_Entry (Visit);

         procedure Process (Job : Directory_Job) is
            Listed : Boolean;
         begin
            Current_Directory := Job.Directory;
            Current_Relative := Job.Relative;
            Current_Depth := Job.Depth;
            if Current_Depth < Options.Max_Depth and then not Local.Failed then
               List (To_String (Current_Directory), Listed);
               if not Listed then
                  Posix_Tools.Commands.Rg.Diagnostics.Report_Error
                    (Local, Posix_Tools.Commands.Rg.Diagnostics.Input_Error,
                     "cannot read directory "
                     & Posix_Tools.Commands.Helpers.Escape_Untrusted
                       (To_String (Current_Directory)),
                     (Input_Messages => Options.Messages, Ignore_Messages => Options.Ignore_Messages));
                  Results (Worker_Id).Input_Error := True;
               end if;
            end if;
         end Process;

         Job       : Directory_Job;
         Available : Boolean;
      begin
         accept Start (Identity : Positive) do
            Worker_Id := Identity;
         end Start;
         loop
            Work_Queue.Take (Job, Available);
            exit when not Available;
            begin
               Process (Job);
            exception
               when Occurrence : others =>
                  --  Intentional terminal exception barrier
                  --  Convert an unexpected directory-worker failure into a diagnostic.
                  Results (Worker_Id).Input_Error := True;
                  Local.Put_Error
                    ("rg: worker failed while listing " & To_String (Job.Relative)
                     & ": " & Ada.Exceptions.Exception_Message (Occurrence) & ASCII.LF);
            end;
            Work_Queue.Complete;
         end loop;
         Flush;
         Results (Worker_Id).Output_Error := Local.Failed;
      end Worker;

      Accepted : Boolean;
   begin
      Outcome := (others => <>);
      if Options.One_File_System then
         Root_Device := File_System.Device_Id (Root, Root_Device_Available);
         if not Root_Device_Available then
            Posix_Tools.Commands.Rg.Diagnostics.Report_Error
              (Context, Posix_Tools.Commands.Rg.Diagnostics.Input_Error,
               "cannot determine file system for "
               & Posix_Tools.Commands.Helpers.Escape_Untrusted (Root),
               (Input_Messages => Options.Messages, Ignore_Messages => Options.Ignore_Messages));
            Outcome.Input_Error := True;
            return;
         end if;
      end if;
      Work_Queue.Add (Root, "", 0, Accepted);
      if not Accepted then
         Outcome.Input_Error := True;
         return;
      end if;
      declare
         Workers : array (1 .. Worker_Count) of Worker;
      begin
         for Index in Workers'Range loop
            Workers (Index).Start (Index);
         end loop;
      end;
      for Result of Results loop
         Outcome.Had_Result := Outcome.Had_Result or else Result.Had_Result;
         Outcome.Input_Error := Outcome.Input_Error or else Result.Input_Error;
         Outcome.Output_Error := Outcome.Output_Error or else Result.Output_Error;
      end loop;
      Outcome.Output_Error := Outcome.Output_Error or else Output_Sink.Output_Failure;
   end List_Tree_Fast;

   procedure List_Tree
     (Context : in out Posix_Tools.Commands.Contexts.Context'Class;
      Root    : String;
      Options : Discovery_Options;
      Outcome : out Traversal_Outcome)
   is
      Buffered_Output : Worker_Context;

      procedure Flush_Output (Tree_Outcome : in out Traversal_Outcome);

      procedure Flush_Output (Tree_Outcome : in out Traversal_Outcome) is
         use Ada.Strings.Unbounded;
         Buffer_Failed : constant Boolean := Buffered_Output.Failed;
      begin
         if Length (Buffered_Output.Output_Buffer) > 0 then
            Context.Put (To_String (Buffered_Output.Output_Buffer));
            Buffered_Output.Output_Buffer := Null_Unbounded_String;
         end if;
         if Buffer_Failed then
            Posix_Tools.Commands.Rg.Diagnostics.Report_Error
              (Context, Posix_Tools.Commands.Rg.Diagnostics.Input_Error,
               "file-list output exceeds the 64 MiB path limit",
               (Input_Messages => Options.Messages, Ignore_Messages => Options.Ignore_Messages));
            Buffered_Output.Failed := False;
         end if;
         Tree_Outcome.Output_Error :=
           Tree_Outcome.Output_Error or else Buffer_Failed or else Context.Output_Failed;
      end Flush_Output;

      procedure List_File
        (Output_Context : in out Posix_Tools.Commands.Contexts.Context'Class;
         Name           : String;
         Label          : String;
         Tree_Outcome   : in out Traversal_Outcome);

      procedure List_File
        (Output_Context : in out Posix_Tools.Commands.Contexts.Context'Class;
         Name           : String;
         Label          : String;
         Tree_Outcome   : in out Traversal_Outcome)
      is
         pragma Unreferenced (Output_Context, Name);
         use Ada.Strings.Unbounded;
      begin
         Posix_Tools.Commands.Rg.Rendering.Put_Path
           (Buffered_Output,
            Label,
            (if Options.Null_Pathnames then ASCII.NUL else ASCII.LF),
            Options.Style);
         if Length (Buffered_Output.Output_Buffer) >= List_Output_Chunk_Bytes
           or else Buffered_Output.Failed
         then
            Flush_Output (Tree_Outcome);
         end if;
         Tree_Outcome.Had_Result := True;
      end List_File;

      procedure Walk is new Walk_Tree
        (List_File, Never_Defer, Need_File_Name => False);
      Worker_Count : constant Positive := Effective_Worker_Count (4, Options.Sort);
   begin
      if Worker_Count > 1
        and then Options.Sort = Unsorted
        and then not Options.Use_Ignore
        and then not Options.Follow_Links
        and then Options.Diagnostics = Posix_Tools.Commands.Rg.Diagnostics.Logging_Off
      then
         List_Tree_Fast (Context, Root, Options, Worker_Count, Outcome);
      else
         Walk (Context, Root, Options, Outcome);
         Flush_Output (Outcome);
      end if;
   end List_Tree;
end Posix_Tools.Commands.Rg.Traversal;
